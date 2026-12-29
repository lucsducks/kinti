// agent-hooks.js — adds, removes or checks notch-feed's hooks in the settings
// of a coding agent. Run by `notch-feed install|uninstall|status`.
// SPDX-License-Identifier: GPL-3.0-only
//
//   osascript -l JavaScript agent-hooks.js <add|remove|check> <module> <file> <notch-feed path> [optional]
//
// Only entries whose command runs this notch-feed for this module are touched;
// every other hook and setting is kept as is. A file that is not plain JSON
// aborts without writing. `check` prints current, outdated or absent.

ObjC.import('Foundation');

const PERMISSION = 'permission_prompt|elicitation_dialog';

// What each agent calls the moments the notch cares about, from its official
// hook documentation. [event, state, matcher]. "working" is a sign of life: it
// writes at most once a minute and turns "waiting" back into "running".
const EVENTS = {
  'claude-code': [
    ['UserPromptSubmit', 'running'], ['PostToolUse', 'working'], ['Notification', 'waiting', 'permission_prompt'],
    ['Stop', 'done'], ['StopFailure', 'error'], ['SessionEnd', 'clear'],
  ],
  codex: [
    ['UserPromptSubmit', 'running'], ['PostToolUse', 'working'], ['PermissionRequest', 'waiting'],
    // `codex exec` ends its session with the turn: keep what it just finished.
    ['Interrupt', 'clear'], ['SessionEnd', 'end'],
  ],
  gemini: [
    ['BeforeAgent', 'running'], ['AfterTool', 'working'], ['Notification', 'waiting', 'ToolPermission'],
    ['AfterAgent', 'done'], ['SessionEnd', 'clear'],
  ],
  qwen: [
    ['UserPromptSubmit', 'running'], ['PostToolUse', 'working'], ['Notification', 'waiting', 'permission_prompt'],
    ['Stop', 'done'], ['StopFailure', 'error'], ['SessionEnd', 'clear'],
  ],
  droid: [
    ['UserPromptSubmit', 'running'], ['PostToolUse', 'working'], ['Notification', 'waiting', PERMISSION],
    ['Stop', 'done'], ['SessionEnd', 'clear'],
  ],
  grok: [
    ['UserPromptSubmit', 'running'], ['PostToolUse', 'working'], ['Notification', 'waiting'],
    ['Stop', 'done'], ['StopFailure', 'error'], ['SessionEnd', 'clear'],
  ],
  cursor: [
    ['beforeSubmitPrompt', 'running'], ['postToolUse', 'working'], ['stop', 'stop'], ['sessionEnd', 'clear'],
  ],
  copilot: [
    ['userPromptSubmitted', 'running'], ['postToolUse', 'working'], ['notification', 'waiting', PERMISSION],
    ['agentStop', 'done'], ['errorOccurred', 'error'], ['sessionEnd', 'clear'],
  ],
  kiro: [
    ['UserPromptSubmit', 'running'], ['PostToolUse', 'working'], ['PermissionRequest', 'waiting'],
    ['Stop', 'done'], ['SessionEnd', 'clear'],
  ],
  antigravity: [['PreInvocation', 'running'], ['PostToolUse', 'working'], ['Stop', 'stop']],
  approvals: [['PermissionRequest', 'approve']],
};

// Newer events, only written when notch-feed says the installed version knows
// them (older ones warn about unknown events). Fine to be there or not.
const OPTIONAL_EVENTS = { 'claude-code': [['Interrupt', 'clear']] };

// Agents that read every file of a folder get one of our own.
const OWN_FILE = ['grok', 'copilot', 'kiro'];

function quoted(command) {
  return '"' + command + '"';
}

function action(module, state, command) {
  if (module === 'approvals') return quoted(command) + ' approve claude-code';
  return quoted(command) + ' event ' + module + ' ' + state;
}

function timeout(module, event) {
  if (module === 'approvals') return 60; // must outlast notch-feed's own wait (45 s by default)
  // Milliseconds in Gemini CLI and in Qwen Code up to 0.21; later versions of
  // Qwen count seconds, but still read 1000 or more as milliseconds.
  if (module === 'gemini' || module === 'qwen') return 5000;
  if (module === 'codex' && (event === 'Interrupt' || event === 'SessionEnd')) return 3; // the most Codex accepts
  return 5;
}

// The entry for one event, in the shape the agent expects.
function entryFor(module, row, command) {
  const event = row[0], matcher = row[2];
  const run = { type: 'command', command: action(module, row[1], command), timeout: timeout(module, event) };
  if (module === 'cursor') return { command: run.command, timeout: run.timeout };
  if (module === 'copilot') {
    const entry = { type: 'command', bash: run.command, timeoutSec: run.timeout };
    if (matcher) entry.matcher = matcher;
    return entry;
  }
  // Antigravity lists handlers directly, except around tools.
  if (module === 'antigravity' && event !== 'PostToolUse') return run;
  if (module === 'antigravity') return { matcher: '', hooks: [run] };
  return matcher ? { matcher: matcher, hooks: [run] } : { hooks: [run] };
}

function kiroFile(command) {
  return {
    version: 'v1',
    hooks: EVENTS.kiro.map(function (row) {
      return {
        name: 'kinti-' + row[0].toLowerCase(), trigger: row[0], timeout: timeout('kiro', row[0]),
        action: { type: 'command', command: action('kiro', row[1], command) },
      };
    }),
  };
}

// The object that maps event names to entries inside a settings file.
function eventsOf(root, module, create) {
  if (module === 'antigravity') {
    if (!root.kinti && create) root.kinti = {};
    return root.kinti;
  }
  if (!root.hooks && create) root.hooks = {};
  return root.hooks;
}

function isOurs(hook, module, command) {
  const text = hook && (hook.command || hook.bash);
  if (typeof text !== 'string' || text.indexOf(command) === -1) return false;
  return text.indexOf(module === 'approvals' ? ' approve claude-code' : ' event ' + module + ' ') !== -1;
}

function removeOurs(events, module, command) {
  let removed = 0;
  Object.keys(events || {}).forEach(function (event) {
    if (!Array.isArray(events[event])) return;
    const before = events[event].length;
    let changed = false;
    events[event] = events[event].map(function (entry) {
      if (!entry || !Array.isArray(entry.hooks)) return entry;
      const kept = entry.hooks.filter(function (hook) { return !isOurs(hook, module, command); });
      if (kept.length === entry.hooks.length) return entry;
      changed = true;
      removed += 1;
      return kept.length === 0 ? null : Object.assign({}, entry, { hooks: kept });
    }).filter(function (entry) {
      if (isOurs(entry, module, command)) { changed = true; removed += 1; return false; }
      return !(changed && entry === null);
    });
    if (changed && before > 0 && events[event].length === 0) delete events[event];
  });
  return removed;
}

// Our entries, one line each and without order or neighbours, to compare.
function oursIn(events, module, command) {
  const found = [];
  Object.keys(events || {}).forEach(function (event) {
    if (!Array.isArray(events[event])) return;
    events[event].forEach(function (entry) {
      if (isOurs(entry, module, command)) found.push(event + JSON.stringify(entry));
      if (!entry || !Array.isArray(entry.hooks)) return;
      const hooks = entry.hooks.filter(function (hook) { return isOurs(hook, module, command); });
      if (hooks.length > 0) found.push(event + JSON.stringify([entry.matcher || '', hooks]));
    });
  });
  return found;
}

function compare(found, module, command) {
  if (found.length === 0) return 'absent';
  const lines = function (rows) {
    const events = {};
    rows.forEach(function (row) { events[row[0]] = [entryFor(module, row, command)]; });
    return oursIn(events, module, command);
  };
  const expected = lines(EVENTS[module]), optional = lines(OPTIONAL_EVENTS[module] || []);
  const isComplete = expected.every(function (line) { return found.indexOf(line) !== -1; });
  const extra = found.filter(function (line) { return expected.indexOf(line) === -1 && optional.indexOf(line) === -1; });
  return isComplete && extra.length === 0 && new Set(found).size === found.length ? 'current' : 'outdated';
}

// ------------------------------------------------------------------- files

const manager = $.NSFileManager.defaultManager;

// Settings are often links into a dotfiles folder: write to the real file.
function resolved(path) {
  return $(path).stringByResolvingSymlinksInPath.js;
}

function read(path) {
  if (!manager.fileExistsAtPath(path)) return { root: {}, indent: 2 };
  const text = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
  if (text.isNil()) throw new Error('cannot read ' + path);
  if (text.js.trim() === '') return { root: {}, indent: 2 };
  let root;
  try {
    root = JSON.parse(text.js);
  } catch (error) {
    throw new Error(path + ' is not plain JSON (comments?); nothing was changed');
  }
  if (typeof root !== 'object' || root === null || Array.isArray(root)) throw new Error(path + ' is not an object');
  const indent = /^[{][^\S\n]*\n([ \t]+)/.exec(text.js);
  return { root: root, indent: indent ? indent[1] : 2 };
}

function write(path, root, indent) {
  const attributes = manager.attributesOfItemAtPathError(path, null);
  const mode = attributes.isNil() ? null : attributes.objectForKey($.NSFilePosixPermissions);
  const output = $(JSON.stringify(root, null, indent) + '\n');
  if (!output.writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null)) {
    throw new Error('could not write ' + path);
  }
  if (mode && !mode.isNil()) {
    manager.setAttributesOfItemAtPathError($.NSDictionary.dictionaryWithObjectForKey(mode, $.NSFilePosixPermissions), path, null);
  }
}

function ownFile(module, command) {
  if (module === 'kiro') return kiroFile(command);
  const root = module === 'copilot' ? { version: 1, hooks: {} } : { hooks: {} };
  EVENTS[module].forEach(function (row) { root.hooks[row[0]] = [entryFor(module, row, command)]; });
  return root;
}

// Droid: an event in hooks.json replaces the same event of settings.json, so
// each of ours goes where the person already has that event.
function droid(verb, folder, command) {
  const filePath = resolved(folder + '/hooks.json'), settingsPath = resolved(folder + '/settings.json');
  const file = read(filePath), settings = read(settingsPath);
  const inSettings = settings.root.hooks || {};
  if (verb === 'check') {
    return compare(oursIn(file.root, 'droid', command).concat(oursIn(inSettings, 'droid', command)), 'droid', command);
  }
  const before = [JSON.stringify(file.root), JSON.stringify(settings.root)];
  removeOurs(file.root, 'droid', command);
  removeOurs(inSettings, 'droid', command);
  if (verb === 'add') {
    EVENTS.droid.forEach(function (row) {
      const target = !file.root[row[0]] && inSettings[row[0]] ? inSettings : file.root;
      target[row[0]] = (target[row[0]] || []).concat([entryFor('droid', row, command)]);
    });
  }
  const changed = [JSON.stringify(file.root) !== before[0], JSON.stringify(settings.root) !== before[1]];
  if (settings.root.hooks && Object.keys(settings.root.hooks).length === 0) delete settings.root.hooks;
  if (changed[0]) write(filePath, file.root, file.indent);
  if (changed[1]) write(settingsPath, settings.root, settings.indent);
  return verb + ' droid';
}

function run(argv) {
  const verb = argv[0], module = argv[1], command = argv[3];
  if (['add', 'remove', 'check'].indexOf(verb) === -1 || !EVENTS[module] || !argv[2] || !command) {
    throw new Error('usage: <add|remove|check> <module> <file> <notch-feed>');
  }
  if (module === 'droid') return droid(verb, argv[2], command);
  const path = resolved(argv[2]);
  const exists = manager.fileExistsAtPath(path);
  const file = read(path);

  if (OWN_FILE.indexOf(module) !== -1) {
    const isMine = JSON.stringify(file.root).indexOf(' event ' + module + ' ') !== -1;
    if (verb === 'check') {
      if (!isMine) return 'absent';
      return JSON.stringify(file.root) === JSON.stringify(ownFile(module, command)) ? 'current' : 'outdated';
    }
    if (exists && !isMine && Object.keys(file.root).length > 0) throw new Error(path + ' belongs to something else; nothing was changed');
    if (verb === 'add') write(path, ownFile(module, command), 2);
    else if (exists) manager.removeItemAtPathError(path, null);
    return verb + ' ' + module;
  }

  if (verb === 'check') return compare(oursIn(eventsOf(file.root, module, false), module, command), module, command);

  const before = JSON.stringify(file.root);
  removeOurs(eventsOf(file.root, module, false), module, command);
  if (verb === 'add') {
    if (module === 'cursor' && file.root.version === undefined) file.root.version = 1;
    const events = eventsOf(file.root, module, true);
    const rows = EVENTS[module].concat(argv[4] === 'optional' ? OPTIONAL_EVENTS[module] || [] : []);
    rows.forEach(function (row) {
      events[row[0]] = (events[row[0]] || []).concat([entryFor(module, row, command)]);
    });
  }
  const changed = JSON.stringify(file.root) !== before;
  const events = eventsOf(file.root, module, false);
  if (events && Object.keys(events).length === 0) delete file.root[module === 'antigravity' ? 'kinti' : 'hooks'];
  if (changed) write(path, file.root, file.indent);
  return verb + ' ' + module;
}
