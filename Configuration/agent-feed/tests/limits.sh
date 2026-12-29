#!/bin/sh
# limits.sh: checks limits.js against made-up CodexBar data. Touches nothing
# outside a temporary folder and never runs CodexBar.
# SPDX-License-Identifier: GPL-3.0-only
set -u
SCRIPT="$(cd "$(dirname "$0")/../../.." && pwd)/BoringNotchXPCHelper/AgentFeed/limits.js"
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
FAILED=0
convert() { rm -rf "$T/feed"; mkdir "$T/feed"; cat >"$T/in.json"; osascript -l JavaScript "$SCRIPT" "$T/in.json" "$T/feed" >"$T/out" 2>&1; }
field() { plutil -extract "$2" raw -o - "$T/feed/limits-$1.json" 2>/dev/null; }
check() { # check <what> <expected> <actual>
	if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; FAILED=1; fi
}
count() { find "$T/feed" -name '*.json' | wc -l | tr -d ' '; }

convert <<'EOF'
{"entries":[
 {"provider":"claude","usage":{"updatedAt":"2027-01-01T10:00:00Z","accountEmail":"someone@example.com",
  "primary":{"usedPercent":0,"windowMinutes":300},
  "secondary":{"usedPercent":61.4,"windowMinutes":10080,"resetsAt":"2027-01-03T00:00:00Z"},
  "tertiary":{"usedPercent":12,"windowMinutes":10080}}},
 {"provider":"copilot","usage":{"updatedAt":"2027-01-01T10:00:00Z",
  "primary":{"usedPercent":44,"windowMinutes":43200},"secondary":{"usedPercent":3}}},
 {"provider":"opencodego","usage":{"updatedAt":"2027-01-01T10:00:00Z",
  "primary":{"usedPercent":1,"resetsAt":"2027-01-01T12:00:00Z"},"secondary":{"usedPercent":2},"tertiary":{"usedPercent":3,"windowMinutes":43200}}},
 {"provider":"zed","usage":{"updatedAt":"2027-01-01T10:00:00Z",
  "primary":{"usedPercent":0,"resetDescription":"Unlimited"},
  "extraRateWindows":[{"id":"renewal","title":"Renews","window":{"usedPercent":0}},
   {"id":"a","title":"someone@example.com","window":{"usedPercent":5}},
   {"id":"b","title":"Unknown","usageKnown":false,"window":{"usedPercent":0}}]}},
 {"provider":"deepseek","usage":{"updatedAt":"2027-01-01T10:00:00Z","primary":{"usedPercent":0,"resetDescription":"$12.40 left"}}},
 {"provider":"groq","usage":{"updatedAt":"2027-01-01T10:00:00Z","primary":{"usedPercent":0,"resetDescription":"0/30 requests"},"secondary":{"usedPercent":9,"isSyntheticPlaceholder":true}}},
 {"provider":"brand-new","usage":{"updatedAt":"2027-01-01T10:00:00Z","primary":{"usedPercent":140},"secondary":{"usedPercent":7}}},
 {"provider":"../evil","usage":{"updatedAt":"2027-01-01T10:00:00Z","primary":{"usedPercent":1}}},
 {"provider":"broken","usage":{"updatedAt":"2027-01-01T10:00:00Z","primary":{"usedPercent":"many"}}},
 {"provider":"undated","usage":{"primary":{"usedPercent":1}}}, null]}
EOF
check "5 hours are the session" Session "$(field claude-session label)"
check "a week keeps its file name" 61.400000 "$(field claude-weekly usedPercent)"
check "a second weekly window does not replace it" Sonnet "$(field claude-tertiary label)"
check "a monthly allowance has its own name" Premium "$(field copilot-primary label)"
check "an unnamed month is Monthly" Monthly "$(field opencodego-monthly label)"
check "windows without a length keep apart" "Session Weekly" "$(field opencodego-session label) $(field opencodego-weekly label)"
check "no invented zero for 'Unlimited'" "" "$(field zed-primary usedPercent)"
check "no invented zero for a balance" "" "$(field deepseek-primary usedPercent)"
check "a renewal date is not a limit" "" "$(field zed-renewal label)"
check "unknown usage is not zero" "" "$(field zed-b label)"
check "a real zero stays" 0 "$(field groq-primary usedPercent)"
check "placeholders are skipped" "" "$(field groq-secondary usedPercent)"
check "unknown provider, capped" 100 "$(field brand-new-primary usedPercent)"
check "unknown windows are tellable apart" "Limit 2" "$(field brand-new-secondary label)"
check "no account ends up in a label" 0 "$(grep -rl "@" "$T/feed" | wc -l | tr -d ' ')"
check "an id cannot leave the folder" evil "$(field evil-primary source)"
check "records in total" 13 "$(count)"

# Second run: one provider was turned off, another module's file is not ours.
echo '{}' >"$T/feed/claude-code-x.json"
printf '%s' '{"entries":[{"provider":"claude","usage":{"updatedAt":"2027-01-01T11:00:00Z","secondary":{"usedPercent":62,"windowMinutes":10080}}}]}' >"$T/in.json"
osascript -l JavaScript "$SCRIPT" "$T/in.json" "$T/feed" >/dev/null 2>&1
check "what CodexBar dropped goes away, the rest stays" 2 "$(count)"
echo 'not json' >"$T/in.json"
osascript -l JavaScript "$SCRIPT" "$T/in.json" "$T/feed" >/dev/null 2>&1
check "unreadable data removes nothing" 2 "$(count)"

convert <<'EOF'
{"schemaVersion":1,"generatedAt":"2027-01-01T10:00:00Z","providers":[
 {"id":"openrouter","enabled":true,"windows":[],"credits":{"remaining":12.4,"unit":"USD"},"identity":{"accountEmail":"someone@example.com"}},
 {"id":"gemini","enabled":true,"updatedAt":"2027-01-01T09:00:00Z","windows":[
  {"kind":"primary","label":"Pro","usedPercent":null,"remainingPercent":25,"resetAt":"2027-01-02T00:00:00Z"},
  {"kind":"secondary","label":"Flash","usedPercent":0,"idle":true},{"kind":"tertiary","label":"Lite","usedPercent":null}]},
 {"id":"off","enabled":false,"windows":[{"kind":"weekly","label":"Weekly","usedPercent":5}]}]}
EOF
check "a balance is a balance" "balance 12.400000 USD" "$(field openrouter-balance kind) $(field openrouter-balance remaining) $(field openrouter-balance unit)"
check "remaining becomes used" 75 "$(field gemini-primary usedPercent)"
check "idle, unknown and disabled are skipped" 2 "$(count)"
exit $FAILED
