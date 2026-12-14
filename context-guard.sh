#!/bin/sh
# UserPromptSubmit hook: warn when this session's context has grown past a threshold.
#
# Why a warning and not additionalContext: injecting text into the model's context
# on every prompt would itself add tokens, which is the thing this guard exists to
# prevent. systemMessage is UI-only and costs nothing.
#
# Why session_id and not transcript_path: session_id is the documented field of the
# hook payload. The transcript is found from it, so the hook does not depend on an
# undocumented one.
#
# The threshold sits below autoCompactWindow on purpose. A /clear here is free; an
# auto-compaction costs a summary and loses detail. The point is to land the first.

# CONTEXT_GUARD_THRESHOLD comes from brain.env beside this script, read with sed, never
# sourced. Anything but digits takes the default: the arithmetic below needs a number.
# Every path exits 0: a UserPromptSubmit hook that exits 2 blocks and erases the prompt.
here=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
THRESHOLD=$(sed -n 's/^CONTEXT_GUARD_THRESHOLD=//p' "$here/brain.env" 2>/dev/null | head -1 | tr -d '\r')
case "$THRESHOLD" in
  ''|*[!0-9]*) THRESHOLD=150000 ;;
esac

sid=$(sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
[ -n "$sid" ] || exit 0

transcript=$(ls -t "$HOME"/.claude/projects/*/"$sid".jsonl 2>/dev/null | head -1)
[ -f "$transcript" ] || exit 0

# Last cache_read seen = the context the next turn will re-read and re-pay.
ctx=$(tail -c 400000 "$transcript" \
      | grep -o '"cache_read_input_tokens":[0-9]*' \
      | tail -1 | cut -d: -f2)
[ -n "$ctx" ] || exit 0

# Stale resume. The prompt cache lives one hour. A prompt sent after a longer pause
# re-writes the whole context instead of re-reading it: on one measured brain, 109 such
# resumes in a month rewrote 112k tokens each. Say so on that prompt; the next reply is
# fresh again. The age comes from the last assistant line, which carries both the usage
# and its time. GNU date parses the stamp; where it cannot (BSD date), this part stays
# silent.
STALE_MIN=60
STALE_CTX=100000
stale=""
ts=$(tail -c 400000 "$transcript" \
     | grep '"cache_read_input_tokens"' | tail -1 \
     | grep -o '"timestamp":"[^"]*"' | tail -1 | cut -d'"' -f4)
if [ -n "$ts" ] && [ "$ctx" -ge "$STALE_CTX" ]; then
  then_s=$(date -d "$ts" +%s 2>/dev/null)
  case "$then_s" in
    ''|*[!0-9]*) ;;
    *) age=$(( ($(date +%s) - then_s) / 60 ))
       if [ "$age" -ge "$STALE_MIN" ]; then
         stale="Cache expired: the last reply was $age min ago, so this prompt re-writes about $((ctx / 1000))k tokens instead of re-reading them. "
       fi ;;
  esac
fi

# Warn on every prompt above the threshold. The first version warned once per session and
# then stayed silent; on one measured brain, sessions kept going past it, which cost about
# 100 dollars in a month. The message is UI-only, so repeating it adds no tokens.
warn=""
if [ "$ctx" -ge "$THRESHOLD" ]; then
  warn="Context at $((ctx / 1000))k. Every turn re-reads this context. If the task at hand is done, /clear now costs nothing; waiting for the auto-compaction at 250k costs a summary and lost detail."
fi

[ -n "$stale$warn" ] || exit 0
printf '{"systemMessage":"%s%s"}\n' "$stale" "$warn"
