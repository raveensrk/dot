#!/bin/bash
# Claude Code PreToolUse hook for AskUserQuestion.
# Rule: one dialog per 60 s in a session. A dialog of 1 to 4 questions counts as one.
# An allowed dialog is logged as one line {ts, session_id} in the log file.
# A refused dialog is not logged; the reason tells Claude what to do next.
#
# stdin: the hook payload (JSON). Test: QUESTION_LOG=FILE question_guard.sh < payload.json

case "${1:-}" in -h|--help) sed -n '2s/^# \{0,1\}//p' "$0"; exit 0;; help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0;; esac

LOG="${QUESTION_LOG:-$HOME/.claude/question_log.jsonl}"
GAP=60
FORMAT="%Y-%m-%dT%H:%M:%S%z"

deny() {
    jq -cn --arg reason "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse",
        permissionDecision: "deny", permissionDecisionReason: $reason}}'
    exit 0
}

input=$(cat)
session=$(jq -r '.session_id // ""' <<<"$input")
now=$(date +%s)

last=""
if [ -f "$LOG" ]; then
    last=$(jq -r --arg s "$session" 'select(.session_id == $s) | .ts' "$LOG" 2>/dev/null | tail -1)
fi
if [ -n "$last" ]; then
    then_s=$(date -j -f "$FORMAT" "$last" +%s 2>/dev/null)
    if [ -n "$then_s" ] && [ $((now - then_s)) -lt "$GAP" ]; then
        wait_s=$((GAP - now + then_s))
        deny "Question rule: 1 dialog per $GAP s, the last was $((now - then_s)) s ago. Do work that does not need the answer, then batch your open questions (up to 4) and call AskUserQuestion again in $wait_s s. Do not ask it as plain text instead."
    fi
fi

jq -cn --arg ts "$(date -r "$now" +"$FORMAT")" --arg s "$session" \
    '{ts: $ts, session_id: $s}' >>"$LOG"
exit 0
