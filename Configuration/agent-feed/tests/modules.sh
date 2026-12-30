#!/bin/sh
# modules.sh: installs and removes every agent module in a temporary HOME and
# plays the events each agent sends. Never touches the real settings.
# SPDX-License-Identifier: GPL-3.0-only
set -u
FEED="$(cd "$(dirname "$0")/../../.." && pwd)/BoringNotchXPCHelper/AgentFeed"
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
FAILED=0
check() { # check <what> <expected> <actual>
	if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; FAILED=1; fi
}
# A clean environment: nothing here may lead back to the real home.
nf() {
	env -i PATH="$T/bin:/usr/bin:/bin:/usr/sbin:/sbin" HOME="$T/home" TMPDIR="$T" BORING_NOTCH_LANG=en ${EXTRA:-} \
		sh "$FEED/notch-feed" "$@"
}
state_of() { nf status --porcelain | awk -F'\t' -v m="$1" '$1 == m { print $2 }'; }
hook() { # hook <command line found in settings> <payload>
	printf '%s' "$2" | env -i PATH=/usr/bin:/bin HOME="$T/home" ${EXTRA:-} sh -c "$1"
}
RECORDS="$T/home/.local/state/boring-notch-feed"
record() { plutil -extract "$2" raw -o - "$RECORDS/$1.json" 2>/dev/null; }
H="$T/home"
mkdir -p "$H/.claude" "$H/.codex" "$H/.gemini/config" "$H/.cursor" "$H/.factory" "$H/.qwen" "$T/bin"

# Settings a person already has, one file per agent that shares its own.
OWN='{"type":"command","command":"/usr/local/bin/mine"}'
printf '{\n    "theme": "dark",\n    "hooks": {"Stop": [{"hooks": [%s]}]}\n}\n' "$OWN" >"$H/.claude/settings.json"
printf '{"hooks":{"PostToolUse":[{"matcher":"Bash","hooks":[%s]}]}}' "$OWN" >"$H/.codex/hooks.json"
printf 'notify = ["/usr/local/bin/mine", "x"]\nmodel = "m"\n' >"$H/.codex/config.toml"
printf '{"ui":{"a":1},"hooks":{"AfterAgent":[{"hooks":[%s]}]}}' "$OWN" >"$H/.gemini/settings.json"
printf '{"version":1,"hooks":{"stop":[{"command":"/usr/local/bin/mine"}]}}' >"$H/.cursor/hooks.json"
printf '{"other":{"Stop":[%s]}}' "$OWN" >"$H/.gemini/config/hooks.json"
printf '{"model":"m","hooks":{"Stop":[{"hooks":[%s]}]}}' "$OWN" >"$H/.factory/settings.json"
printf '{"PostToolUse":[{"hooks":[%s]}]}' "$OWN" >"$H/.factory/hooks.json"
printf '{"hooks":{"Stop":[{"hooks":[%s]}]}}' "$OWN" >"$H/.qwen/settings.json"
printf '#!/bin/sh\necho "$@" >>"%s/hermes.log"\n' "$T" >"$T/bin/hermes"; chmod +x "$T/bin/hermes"
chmod 600 "$H/.claude/settings.json"
snapshot() { # content of every settings file, formatting aside
	for f in .claude/settings.json .codex/hooks.json .gemini/settings.json .cursor/hooks.json .gemini/config/hooks.json \
		.factory/settings.json .factory/hooks.json .qwen/settings.json; do
		plutil -convert json -r -o - "$H/$f" 2>/dev/null || cat "$H/$f"; done; cat "$H/.codex/config.toml"
}
BEFORE=$(snapshot)

SHARED="claude-code codex gemini cursor droid qwen antigravity approvals"
OWNED="grok copilot kiro opencode amp pi hermes"
check "nothing is installed at first" "" "$(nf status --porcelain | awk -F'\t' '$2 != "absent"')"
for m in $SHARED $OWNED; do nf install "$m" --yes >"$T/log" 2>&1 || { echo "FAIL install $m"; cat "$T/log"; FAILED=1; }; done
for m in $SHARED $OWNED; do check "$m is installed" installed "$(state_of "$m")"; done
AFTER=$(snapshot)
for m in $SHARED; do nf install "$m" --yes >/dev/null 2>&1; done
check "installing twice changes nothing" "$AFTER" "$(snapshot)"
check "the person's hooks are still there" 9 "$(snapshot | tr '{' '\n' | grep -c 'local/bin/mine\|local\\/bin\\/mine')"
check "permissions are kept" 600 "$(stat -f %Lp "$H/.claude/settings.json")"
check "indentation is kept" 1 "$(grep -c '^    "theme"' "$H/.claude/settings.json")"
check "hermes enables the plugin itself" "plugins enable kinti" "$(tail -1 "$T/hermes.log")"
check "no placeholder is left in the plugins" 0 "$(grep -l '@NOTCH_FEED@' "$H/.config/opencode/plugins/kinti.js" \
	"$H/.config/amp/plugins/kinti.ts" "$H/.pi/agent/extensions/kinti.ts" "$H/.hermes/plugins/kinti/__init__.py" | wc -l | tr -d ' ')"

check "gemini and qwen count milliseconds" 2 "$(grep -l '"timeout": *5000' "$H/.gemini/settings.json" "$H/.qwen/settings.json" | wc -l | tr -d ' ')"

# --- Events, through the very command lines the agents would run.
command_for() { # command_for <file> <event>
	osascript -l JavaScript -e 'function run(a) { ObjC.import("Foundation")
		const root = JSON.parse($.NSString.stringWithContentsOfFileEncodingError(a[0], 4, null).js)
		const found = []
		const walk = (value, inside) => { if (!value || typeof value !== "object") return
			const text = value.command || value.bash || (value.action && value.action.command)
			if (typeof text === "string" && (inside || value.trigger === a[1]) && /notch-feed/.test(text) && !/ approve /.test(text)) found.push(text)
			Object.keys(value).forEach((key) => walk(value[key], inside || key === a[1])) }
		walk(root, false); return found[0] || "" }' "$1" "$2"
}
play() { # play <name> <file> <record> <event> <payload> <expected state>
	hook "$(command_for "$2" "$4")" "$5" >"$T/hook.out" 2>&1
	check "$1: $4" "$6" "$(record "$3" state)"
}
C="$H/.claude/settings.json"; P='{"session_id":"s1","cwd":"/work/app"'
play claude "$C" claude-code-s1 UserPromptSubmit "$P,\"prompt\":\"secret words\"}" running
play claude "$C" claude-code-s1 Notification "$P,\"notification_type\":\"permission_prompt\"}" waiting
play "claude, subagent" "$C" claude-code-s1 PostToolUse "$P,\"agent_id\":\"a\"}" waiting
play claude "$C" claude-code-s1 PostToolUse "$P,\"tool_response\":\"secret words\"}" running
play claude "$C" claude-code-s1 Stop "$P}" "done"
play "claude, late subagent" "$C" claude-code-s1 PostToolUse "$P,\"agent_id\":\"a\"}" "done"
play claude "$C" claude-code-s1 StopFailure "$P,\"error\":\"rate_limit\"}" error
play claude "$C" claude-code-s1 SessionEnd "$P}" ""
check "claude hooks print nothing" "" "$(cat "$T/hook.out")"

# --- Where a session runs.
origin() { # origin <environment> <key>
	env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T/home" $1 sh "$FEED/notch-feed" event codex running '{"session_id":"o1","cwd":"/x/my app"}' </dev/null
	record codex-o1 "origin.$2"; rm -f "$RECORDS/codex-o1.json"
}
UUID=0F2C1A34-1111-2222-3333-444455556666
check "origin: the whole folder" "/x/my app" "$(origin A=1 folder)"
check "origin: the tab in iTerm2" "iterm:w0t1p0:$UUID" "$(origin ITERM_SESSION_ID=w0t1p0:$UUID tab)"
check "origin: the tab in Orca" "orca:term_1" "$(origin ORCA_TERMINAL_HANDLE=term_1 tab)"
check "origin: nothing that could end the text" "orca:ax" "$(origin 'ORCA_TERMINAL_HANDLE=a"\\x' tab)"
printf '#!/bin/sh\n' >"$T/bin/tmux"; chmod +x "$T/bin/tmux"
check "origin: a tmux nobody looks at has no app" 0 "$(origin 'TMUX=x __CFBundleIdentifier=com.example ITERM_SESSION_ID=w0t0p0:'$UUID apps)"
rm "$T/bin/tmux"
for a in "gemini $H/.gemini/settings.json BeforeAgent AfterTool Notification AfterAgent SessionEnd ToolPermission" \
	"qwen $H/.qwen/settings.json UserPromptSubmit PostToolUse Notification Stop SessionEnd permission_prompt" \
	"grok $H/.grok/hooks/kinti.json UserPromptSubmit PostToolUse Notification Stop SessionEnd permission_prompt" \
	"copilot $H/.copilot/hooks/kinti.json userPromptSubmitted postToolUse notification agentStop sessionEnd permission_prompt" \
	"kiro $H/.kiro/hooks/kinti.json UserPromptSubmit PostToolUse PermissionRequest Stop SessionEnd none"; do
	set -- $a
	play "$1" "$2" "$1-s1" "$3" "$P}" running
	play "$1" "$2" "$1-s1" "$5" "$P,\"notification_type\":\"$8\"}" waiting
	play "$1" "$2" "$1-s1" "$4" "$P}" running
	play "$1" "$2" "$1-s1" "$6" "$P}" "done"
	play "$1" "$2" "$1-s1" "$7" "$P}" ""
done
cat "$H/.factory/hooks.json" "$H/.factory/settings.json" >/dev/null
play droid "$H/.factory/hooks.json" droid-s1 UserPromptSubmit "$P}" running
play droid "$H/.factory/hooks.json" droid-s1 Notification "$P,\"notification_type\":\"permission_prompt\"}" waiting
play droid "$H/.factory/settings.json" droid-s1 Stop "$P}" "done"
check "droid: the person's Stop hook is not replaced" "" "$(command_for "$H/.factory/hooks.json" Stop)"
play codex "$H/.codex/hooks.json" codex-s1 UserPromptSubmit "$P,\"transcript_path\":null}" running
play codex "$H/.codex/hooks.json" codex-s1 PermissionRequest "$P}" waiting
play codex "$H/.codex/hooks.json" codex-s1 PostToolUse "$P}" running
check "codex hooks print nothing" "" "$(cat "$T/hook.out")"
play codex "$H/.codex/hooks.json" codex-s1 Interrupt "$P}" ""
play codex "$H/.codex/hooks.json" codex-s1 UserPromptSubmit "$P}" running
hook "$(command_for "$H/.codex/hooks.json" SessionEnd)" "$P}"; sleep 3
check "codex, closed while working" "" "$(record codex-s1 state)"
play codex "$H/.codex/hooks.json" codex-s1 UserPromptSubmit "$P}" running
hook "$(command_for "$H/.codex/hooks.json" SessionEnd)" "$P}"
nf event codex done '{"thread-id":"s1","cwd":"/work/app"}'
sleep 3; check "codex exec: the finished turn stays" "done" "$(record codex-s1 state)"
rm -f "$RECORDS/codex-s1.json"
K='{"conversation_id":"s1","workspace_roots":["/work/my app"]'
play cursor "$H/.cursor/hooks.json" cursor-s1 beforeSubmitPrompt "$K}" running
check "cursor gets JSON back" "{}" "$(cat "$T/hook.out")"
check "cursor: project from the workspace" "my app" "$(record cursor-s1 project)"
play cursor "$H/.cursor/hooks.json" cursor-s1 stop "$K,\"status\":\"error\"}" error
play cursor "$H/.cursor/hooks.json" cursor-s1 stop "$K,\"status\":\"completed\"}" "done"
play cursor "$H/.cursor/hooks.json" cursor-s1 stop "$K,\"status\":\"aborted\"}" ""
A='{"conversationId":"s1","workspacePaths":["/work/app"]'
play antigravity "$H/.gemini/config/hooks.json" antigravity-s1 PreInvocation "$A}" running
play antigravity "$H/.gemini/config/hooks.json" antigravity-s1 Stop "$A,\"terminationReason\":\"NO_TOOL_CALL\"}" "done"
play antigravity "$H/.gemini/config/hooks.json" antigravity-s1 Stop "$A,\"terminationReason\":\"ERROR\"}" error
play "copilot, recovered error" "$H/.copilot/hooks/kinti.json" copilot-s1 errorOccurred '{"sessionId":"s1","cwd":"/work/app","recoverable":true}' ""
EXTRA="GROK_HOOK_EVENT=x"; play "grok through Claude's hooks" "$C" grok-s1 UserPromptSubmit "$P}" running
EXTRA="CURSOR_VERSION=x"; play "Grok Build through Claude's hooks" "$C" cursor-s1 UserPromptSubmit "$P}" running; EXTRA=""

# Signs of life: the start stays, at most one write per minute.
printf '%s' '{"v":1,"kind":"activity","source":"claude-code","project":"app","state":"running","updatedAt":"2027-01-01T00:00:00Z"}' >"$RECORDS/claude-code-s2.json"
B='{"session_id":"s2","cwd":"/work/app"}'
play "claude, fresh" "$C" claude-code-s2 PostToolUse "$B" running
check "no write within a minute" "" "$(record claude-code-s2 aliveAt)"
touch -t "$(date -v-3M +%Y%m%d%H%M)" "$RECORDS/claude-code-s2.json"
play "claude, minutes later" "$C" claude-code-s2 PostToolUse "$B" running
check "the start is kept" 2027-01-01T00:00:00Z "$(record claude-code-s2 updatedAt)"
[ -n "$(record claude-code-s2 aliveAt)" ]; check "the sign of life is written" 0 $?
BIG=$(head -c 600000 /dev/zero | tr '\0' x)
play "claude, a huge output" "$C" claude-code-s3 PostToolUse "{\"tool_response\":\"$BIG\",\"session_id\":\"s3\",\"cwd\":\"/work/app\"}" running
play "a cut payload" "$C" claude-code-app PostToolUse '{"session_id":"s4","cwd":"/wo' ""
check "no words of the person are stored" "" "$(grep -rl "secret words" "$RECORDS")"

# --- An older install is recognised, and nothing is changed until asked.
osascript -l JavaScript -e 'function run(a) { ObjC.import("Foundation")
	const s = JSON.parse($.NSString.stringWithContentsOfFileEncodingError(a[0], 4, null).js)
	delete s.hooks.PostToolUse; $(JSON.stringify(s)).writeToFileAtomicallyEncodingError(a[0], true, 4, null) }' "$C" >/dev/null
check "hooks of an older version" outdated "$(state_of claude-code)"
nf install claude-code --yes >/dev/null 2>&1
check "installing again updates them" installed "$(state_of claude-code)"

# --- Files that cannot be edited safely stay as they are.
printf '{ // mine\n "a": 1 }' >"$H/.qwen/settings.json.x"; cp "$H/.qwen/settings.json" "$T/q"; cp "$H/.qwen/settings.json.x" "$H/.qwen/settings.json"
nf install qwen --yes >/dev/null 2>&1; check "a file with comments is refused" 1 "$?"
check "and not touched" "$(cat "$H/.qwen/settings.json.x")" "$(cat "$H/.qwen/settings.json")"
cp "$T/q" "$H/.qwen/settings.json"; rm "$H/.qwen/settings.json.x"
nf uninstall amp --yes >/dev/null 2>&1; echo "export default 1" >"$H/.config/amp/plugins/kinti.ts"
nf install amp --yes >/dev/null 2>&1; check "someone else's file is refused" 1 "$?"
nf uninstall amp --yes >/dev/null 2>&1; check "and stays" "export default 1" "$(cat "$H/.config/amp/plugins/kinti.ts")"
mv "$H/.cursor/hooks.json" "$T/linked.json"; ln -s "$T/linked.json" "$H/.cursor/hooks.json"
nf install cursor --yes >/dev/null 2>&1; [ -L "$H/.cursor/hooks.json" ]; check "a linked file stays a link" 0 $?

# --- Removing brings back what was there.
for m in $SHARED $OWNED; do nf uninstall "$m" --yes >/dev/null 2>&1 || { echo "FAIL uninstall $m"; FAILED=1; }; done
check "nothing is installed at last" "" "$(nf status --porcelain | awk -F'\t' '$2 != "absent"')"
check "settings are as before" "$BEFORE" "$(snapshot)"
check "own files are gone" "" "$(find "$H/.grok" "$H/.copilot" "$H/.kiro" "$H/.hermes" "$H/.config/opencode" "$H/.pi" -type f | grep -v bak-)"
exit $FAILED
