#!/bin/zsh
# run-ondemand.sh <dept-id> <recipe> [bot-name] — runs one recipe on Claude headless without the scheduled-run side effects
# (no Moon Shelter inbox copy, no Monday guard). Used by report-server.py for the "Generate report" buttons.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$HOME/.local/bin:$PATH"
HQ="/Users/kamel/elysian/hq"; DEPT="$1"; RECIPE="$2"; BOT="${3:-$DEPT-ondemand}"; TODAY=$(date +%Y-%m-%d); NOW=$(date +%H:%M)
read -r FOLDER TOOLS <<< "$(python3 - "$DEPT" <<'PY'
import json,sys
m=json.load(open('/Users/kamel/elysian/hq/departments.json'))
c=m.get('centre',{})
d=([x for x in m['departments'] if x['id']==sys.argv[1]] or [c])[0]
print(d['folder'], ",".join(d['tools']))
PY
)"
cd "/Users/kamel/elysian/$FOLDER" || { python3 $HQ/tools/heartbeat.py "$BOT" failed "folder missing"; exit 1; }
python3 $HQ/tools/heartbeat.py "$BOT" running "$RECIPE"
PROMPT="You are the $DEPT department bot for Elysian. Moon Shelter is Kamel; you report to him. Today is $TODAY, the time is $NOW Dubai. This is an ON-DEMAND run started by Kamel from the reports page. Read CLAUDE.md in this folder, then run the recipe $RECIPE exactly: load the files it names, follow its sequence, write the outputs it names, then commit as the recipe says. Read-only toward Salesforce and Gmail. Never send anything. Never write outside this folder. Do not overwrite live/report.md or live/handoffs/ unless the recipe says so. If a data source is unreachable, write what you could not get into the output and still commit. If a failure, missing data, urgent risk, approval or decision needs Kamel to act, finish with one plain line starting ACTION_REQUIRED: followed by the issue and next step. Otherwise finish with one line: DONE <files written>."
OUT=$(mktemp)
claude -p --no-session-persistence "$PROMPT" --output-format text --allowedTools "$TOOLS" --disallowedTools "mcp__claude_ai_Gmail__send_message" < /dev/null | tee "$OUT"
RC=${pipestatus[1]:-$?}
# a run that reports it could not reach Salesforce or Gmail is a failed run, whatever its exit code
if grep -qiE "SKIPPED|unreachable|needs (re-?auth|authentication|to sign in)|connector (is )?(missing|not in (the )?session)|no connector" "$OUT"; then NODATA=1; else NODATA=0; fi
# a run that never started because the Claude login on this Mac is gone: record that, it stops every department at once
if [ $RC -ne 0 ] && grep -qiE "Failed to authenticate|Not logged in|Please run /login|Invalid API key|OAuth token (has )?expired|authentication_error" "$OUT"; then AUTH=1; else AUTH=0; fi
# Only exceptions get a local notification. Never interpolate bot output into AppleScript.
NOTICE=""
if (( AUTH )); then
  NOTICE="Claude login expired. Sign in to restore scheduled reports."
elif (( RC != 0 || NODATA )) || [[ ! -s "$OUT" ]]; then
  NOTICE="Report failed or data unavailable. Check the reports dashboard."
elif grep -qiE '^[[:space:]*#-]*(ACTION_REQUIRED|ACTION REQUIRED|BLOCKED|FAILED|ERROR):' "$OUT"; then
  NOTICE="Your review is needed. Check the report for the requested action."
fi
if [[ -n "$NOTICE" ]]; then
  /usr/bin/osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title (item 2 of argv)' -e 'end run' "$NOTICE" "Elysian · $DEPT · ${RECIPE:t}" || true
fi
rm -f "$OUT"
if [ $AUTH -eq 1 ]; then python3 $HQ/tools/heartbeat.py "$BOT" failed "Claude login expired on this Mac: run claude auth login ($(basename $RECIPE .md) $TODAY $NOW)"; elif [ $RC -eq 0 ] && [ $NODATA -eq 0 ]; then python3 $HQ/tools/heartbeat.py "$BOT" ok "$(basename $RECIPE .md) $TODAY $NOW"; elif [ $NODATA -eq 1 ]; then python3 $HQ/tools/heartbeat.py "$BOT" failed "no data: a connector was unreachable ($(basename $RECIPE .md) $TODAY $NOW)"; else python3 $HQ/tools/heartbeat.py "$BOT" failed "exit $RC on $RECIPE"; fi
exit $RC
