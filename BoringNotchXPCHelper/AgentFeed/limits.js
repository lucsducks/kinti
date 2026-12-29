// limits.js — converts what CodexBar already knows about each provider into
// notch-feed "quota" and "balance" records. Run by `notch-feed limits`.
// SPDX-License-Identifier: GPL-3.0-only
//
//   osascript -l JavaScript limits.js <snapshot.json> <feed folder>
//
// Only provider id, window label, used percentage, reset time and, when the
// source has one, the remaining credits are written. Identity (email, plan,
// organization), cost and CodexBar's free-form descriptions are dropped.

ObjC.import('Foundation');

// CodexBar's own names for the first three windows of each provider, for the
// ones that are not simply "5 hours" or "a week". Unknown ids need no entry.
const WINDOW_NAMES = {
  codex: ["Session", "Weekly", ""], openai: ["Spend", "Requests", ""],
  azureopenai: ["Status", "Deployment", ""], claude: ["Session", "Weekly", "Sonnet"],
  clinepass: ["5-hour", "Weekly", "Monthly"], cursor: ["Total", "Cursor", "Third Party"],
  opencode: ["5-hour", "Weekly", ""], opencodego: ["5-hour", "Weekly", "Monthly"],
  alibaba: ["5-hour", "Weekly", "Monthly"], alibabatokenplan: ["Credits", "Usage", ""],
  qwencloud: ["5-hour", "Weekly", ""], factory: ["Standard", "Premium", ""], fireworks: ["Spend", "Spend", ""],
  gemini: ["Pro", "Flash", "Flash Lite"], antigravity: ["Gemini Models", "Claude and GPT", ""],
  copilot: ["Premium", "Chat", ""], devin: ["Daily", "Weekly", ""], zai: ["5-hour", "Weekly", ""],
  minimax: ["Prompts", "Window", ""], manus: ["Monthly credits", "Daily refresh", ""],
  kimi: ["7-day usage", "5-hour usage", ""], kilo: ["Credits", "Kilo Pass", ""],
  kiro: ["Credits", "Bonus", ""], vertexai: ["Requests", "Tokens", ""], augment: ["Credits", "Usage", ""],
  jetbrains: ["Current", "Refill", ""], moonshot: ["Balance", "Balance", ""], amp: ["Amp Free", "Balance", ""],
  t3chat: ["Base", "Overage", ""], langdock: ["Session", "Weekly", ""], ollama: ["Session", "Weekly", ""],
  synthetic: ["Five-hour quota", "Weekly quota", "Search hourly"], openrouter: ["Credits", "Usage", ""],
  elevenlabs: ["Credits", "Voices", ""], warp: ["Credits", "Add-on credits", ""],
  windsurf: ["Daily", "Weekly", ""], zed: ["Edit predictions", "Billing cycle", ""],
  perplexity: ["Credits", "Bonus credits", "Purchased"], mimo: ["Credits", "Window", ""],
  doubao: ["5-hour", "Weekly", "Monthly"], sakana: ["5-hour", "Weekly", ""], abacus: ["Credits", "Weekly", ""],
  mistral: ["Balance", "", ""], deepseek: ["Balance", "Balance", ""], deepinfra: ["Balance", "Balance", ""],
  codebuff: ["Credits", "Weekly", ""], venice: ["Balance", "Balance", ""],
  commandcode: ["5-hour", "Weekly", "Monthly"], qoder: ["Credits", "Balance", ""],
  stepfun: ["5h Window", "Weekly Window", ""], bedrock: ["Budget", "Cost", ""],
  grok: ["Credits", "On-demand", ""], groq: ["Requests", "Tokens", ""], llmproxy: ["Quota", "Requests", ""],
  litellm: ["Personal budget", "Team budget", ""], bifrost: ["Budget", "Secondary budget", ""],
  aixy: ["Budget", "Secondary budget", ""], deepgram: ["Requests", "Usage", ""],
  soniox: ["Monthly budget", "Usage", ""], poe: ["Points", "Points", ""],
  chutes: ["4-hour quota", "Monthly quota", ""], neuralwatt: ["Subscription", "Key allowance", ""],
  helmcode: ["Model quota", "Model quota", ""], clawrouter: ["Monthly budget", "Requests", ""],
  longcat: ["Quota", "Fuel Pack", ""], sub2api: ["Quota", "Weekly quota", "Monthly quota"],
  wayfinder: ["Savings", "Requests", ""], zenmux: ["5-hour quota", "Weekly quota", ""],
  aiand: ["Spend", "Spend", ""], zoommate: ["Credits", "Credits", ""], xai: ["Spend", "Spend", ""],
  xapi: ["Balance", "Balance", ""], notion: ["Rolling", "Monthly", ""],
  ibmbob: ["Monthly Bobcoins", "Monthly Bobcoins", ""], nous: ["Daily", "Weekly", "Monthly"],
  muse: ["5 hours", "Weekly", ""], coderabbit: ["Reviews", "Billing", ""], replicate: ["Spend", "Spend", ""],
  huggingface: ["Inference", "ZeroGPU", ""], raycast: ["Credits", "Plan", ""], pi: ["Session", "Weekly", ""],
  v0: ["Billing", "Rate limit", ""], typesafe: ["Spend", "Spend", ""], hyper: ["Balance", "Balance", ""],
  gitkraken: ["Personal", "Shared pool", ""], futureagi: ["AI credits", "Gateway requests", ""],
  devpass: ["Plan credits", "Premium weekly", ""], atlascloud: ["Balance", "Balance", ""],
  vercel: ["Personal budget", "Balance", ""], llmman: ["Memory", "Models", ""],
  xkiro: ["Daily free tokens", "Weekly", ""], museai: ["Weekly", "Plan", ""],
  lithosai: ["Balance", "Spend", ""], workbuddy: ["Credits", "Plan", ""],
  tavily: ["Plan credits", "API key", ""], linkup: ["Balance", "Balance", ""],
  tinyapi: ["Credits", "Credits", ""], exa: ["Spend", "Spend", ""],
  cosmic: ["Input tokens", "Output tokens", ""], aerostack: ["Monthly AI tokens", "Weekly", ""],
  sailresearch: ["Balance", "Spend", ""], sofya: ["Credits", "Credits", ""], fal: ["Balance", "Balance", ""],
  flora: ["Balance", "Balance", ""], parallel: ["Balance", "Balance", ""],
  claudeplatform: ["API credit", "Purchased credit", ""], munito: ["Today", "This month", ""],
  traecn: ["Usage", "Window", ""], chatbox: ["Plan", "Top-up credits", ""],
  abliteration: ["Credits", "Usage", ""], opendesign: ["Session", "Weekly", ""],
  siliconflow: ["Balance", "Balance", ""], tripo: ["Credits", "Credits", ""],
  googledeveloper: ["Cloud credits", "Balance", ""], trustedrouter: ["Limit", "Usage", ""],
  morse: ["Limit", "Usage", ""],
};
const SLOTS = ['primary', 'secondary', 'tertiary'];

function safeId(value) {
  return String(value).replace(/[^A-Za-z0-9._-]/g, '').replace(/^\.+/, '').slice(0, 100);
}

// A label never carries an account: anything with an "@" is not a label.
function clean(value, max) {
  const text = String(value).replace(/["\\\u0000-\u001f]/g, '').trim();
  return text.indexOf('@') === -1 ? text.slice(0, max) : '';
}

function writeAtomically(path, text) {
  return $(text).writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null);
}

function isNumber(value) {
  return typeof value === 'number' && isFinite(value);
}

// Kinti translates Session, Daily, Weekly, Monthly and Limit.
function nameFromMinutes(minutes) {
  if (!isNumber(minutes) || minutes <= 0) return null;
  if (minutes === 300) return { kind: 'session', label: 'Session' };
  if (minutes === 1440) return { kind: 'daily', label: 'Daily' };
  if (minutes === 10080) return { kind: 'weekly', label: 'Weekly' };
  if (minutes >= 28 * 1440 && minutes <= 31 * 1440) return { kind: 'monthly', label: 'Monthly' };
  if (minutes < 60) return { kind: Math.round(minutes) + 'm', label: Math.round(minutes) + 'm' };
  const hours = Math.round(minutes / 60);
  return { kind: hours + 'h', label: hours >= 48 ? Math.round(hours / 24) + 'd' : hours + 'h' };
}

// "Weekly", "5-hour quota", "Window"… say no more than the window length does.
function isTimeName(name) {
  return /^(session|usage|window|current|limit|rolling|daily|weekly|monthly|(5|five|7)[- ]?(h|hour|day).*|weekly (quota|window)|monthly quota)$/i.test(name);
}

function windowName(source, slot, window) {
  const byTime = nameFromMinutes(window.windowMinutes);
  const title = window.title ? clean(window.title, 24) : '';
  if (title) return { kind: slot, label: title };
  const known = (WINDOW_NAMES[source] || [])[SLOTS.indexOf(slot)] || '';
  if (known && !isTimeName(known)) return { kind: slot, label: known };
  if (byTime) return byTime;
  if (/^(session|5|five)/i.test(known)) return { kind: 'session', label: 'Session' };
  if (/^(weekly|7)/i.test(known)) return { kind: 'weekly', label: 'Weekly' };
  if (/^monthly/i.test(known)) return { kind: 'monthly', label: 'Monthly' };
  if (/^daily/i.test(known)) return { kind: 'daily', label: 'Daily' };
  return { kind: slot, label: known || 'Limit' };
}

// Some providers have no percentage: CodexBar then stores 0 % plus a sentence
// ("Unlimited", "$12.40 left"). That zero is not a measurement.
function isRealWindow(window) {
  if (!window || window.isSyntheticPlaceholder === true || !isNumber(window.usedPercent)) return false;
  if (window.usedPercent !== 0 || window.resetsAt || isNumber(window.quotaLimit)) return true;
  const text = String(window.resetDescription || '').trim();
  return text === '' || /%|\d\s*\/\s*\d/.test(text);
}

function quotaRecord(source, label, usedPercent, resetsAt, updatedAt) {
  const record = {
    v: 1, kind: 'quota', source: source, label: clean(label, 24) || 'Limit',
    usedPercent: Math.max(0, Math.min(100, usedPercent)), updatedAt: updatedAt,
  };
  if (resetsAt) record.resetsAt = resetsAt;
  return record;
}

// Collects records under unique ids: two windows never overwrite each other.
function collector() {
  const records = {};
  return {
    records: records,
    add: function (source, kind, slot, record) {
      let id = safeId('limits-' + source + '-' + kind);
      if (records[id]) id = safeId('limits-' + source + '-' + slot);
      for (let n = 2; records[id]; n += 1) id = safeId('limits-' + source + '-' + slot).slice(0, 96) + '-' + n;
      // Two unnamed windows of one provider stay tellable apart.
      const base = record.label;
      const taken = function () {
        return Object.keys(records).some(function (key) { return records[key].source === source && records[key].label === record.label; });
      };
      for (let n = 2; taken(); n += 1) record.label = base.slice(0, 21) + ' ' + n;
      records[id] = record;
    },
  };
}

// The CodexBar app's shared cache (shareUsageWithCLI): the numbers the app
// already fetched with its own sign-in. Reading it starts no fetch, so no
// browser cookies or Keychain items are ever touched for this.
function fromAppCache(cache) {
  const out = collector();
  cache.entries.forEach(function (entry) {
    const source = safeId((entry && entry.provider) || '');
    const usage = entry && entry.usage;
    if (!source || !usage || !usage.updatedAt) return;
    SLOTS.forEach(function (slot) {
      const window = usage[slot];
      if (!isRealWindow(window)) return;
      const name = windowName(source, slot, window);
      out.add(source, name.kind, slot, quotaRecord(source, name.label, window.usedPercent, window.resetsAt, usage.updatedAt));
    });
    (Array.isArray(usage.extraRateWindows) ? usage.extraRateWindows : []).forEach(function (extra, index) {
      // "renewal" only carries the date a plan renews, not a usage.
      if (!extra || extra.usageKnown === false || extra.id === 'renewal' || !isRealWindow(extra.window)) return;
      const byTime = nameFromMinutes(extra.window.windowMinutes);
      const label = extra.title || extra.window.title || (byTime && byTime.label) || 'Limit';
      out.add(source, safeId(extra.id || 'extra'), 'extra' + (index + 1),
        quotaRecord(source, label, extra.window.usedPercent, extra.window.resetsAt, usage.updatedAt));
    });
  });
  return out.records;
}

// `codexbar dashboard` (only when asked for): also has remaining credits.
function fromDashboard(snapshot) {
  const out = collector();
  snapshot.providers.forEach(function (provider) {
    if (!provider || provider.enabled === false) return;
    const source = safeId(provider.id || '');
    const updatedAt = provider.updatedAt || snapshot.generatedAt;
    if (!source || !updatedAt) return;
    (Array.isArray(provider.windows) ? provider.windows : []).forEach(function (window, index) {
      if (!window || window.idle === true) return;
      let used = window.usedPercent;
      if (!isNumber(used) && isNumber(window.remainingPercent)) used = 100 - window.remainingPercent;
      if (!isNumber(used)) return;
      const kind = safeId(window.kind || window.label || 'limit');
      out.add(source, kind, kind + '-' + (index + 1),
        quotaRecord(source, window.label || window.kind || 'Limit', used, window.resetAt, updatedAt));
    });
    if (provider.credits && isNumber(provider.credits.remaining)) {
      out.add(source, 'balance', 'balance', {
        v: 1, kind: 'balance', source: source, label: 'Credits',
        remaining: provider.credits.remaining, unit: clean(provider.credits.unit || '', 12), updatedAt: updatedAt,
      });
    }
  });
  return out.records;
}

// A provider turned off in CodexBar, or a window it no longer has, must not
// linger: records of ours that this run did not produce are removed.
function removeStale(feedDir, records) {
  const manager = $.NSFileManager.defaultManager;
  const names = ObjC.deepUnwrap(manager.contentsOfDirectoryAtPathError(feedDir, null)) || [];
  names.forEach(function (name) {
    if (/^limits-.+\.json$/.test(name) && !records[name.slice(0, -5)]) {
      manager.removeItemAtPathError(feedDir + '/' + name, null);
    }
  });
}

function run(argv) {
  const snapshotPath = argv[0], feedDir = argv[1];
  const text = $.NSString.stringWithContentsOfFileEncodingError(snapshotPath, $.NSUTF8StringEncoding, null);
  if (text.isNil()) throw new Error('cannot read snapshot');
  const snapshot = JSON.parse(text.js);
  let records;
  if (Array.isArray(snapshot.entries)) records = fromAppCache(snapshot);
  else if (snapshot.schemaVersion === 1 && Array.isArray(snapshot.providers)) records = fromDashboard(snapshot);
  else throw new Error('unsupported snapshot');

  let written = 0;
  Object.keys(records).forEach(function (id) {
    if (writeAtomically(feedDir + '/' + id + '.json', JSON.stringify(records[id]) + '\n')) written += 1;
  });
  removeStale(feedDir, records);
  return 'wrote ' + written + ' record(s)';
}
