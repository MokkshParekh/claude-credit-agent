#!/usr/bin/env bash
# Status line combiner: your existing status line + the credit-agent API-mode segment.
#
# install.sh saves your previous statusLine command to ~/.claude/hooks/statusline-original.cmd
# and points Claude Code's statusLine at this script. Each part is optional: a missing,
# failing or slow part is skipped, never fatal.
IN=$(cat)
D="$(cd "$(dirname "$0")" && pwd)"
ORIG_FILE="$D/statusline-original.cmd"

# Portable timeout: GNU timeout, Homebrew gtimeout, or none.
if command -v timeout >/dev/null 2>&1; then T="timeout 2"
elif command -v gtimeout >/dev/null 2>&1; then T="gtimeout 2"
else T=""; fi

A=""
if [ -s "$ORIG_FILE" ]; then
  A=$(printf '%s' "$IN" | $T bash -c "$(cat "$ORIG_FILE")" 2>/dev/null)
fi
B=$(printf '%s' "$IN" | $T python3 "$D/credit-statusline.py" 2>/dev/null)

if [ -n "$A" ] && [ -n "$B" ]; then
  printf '%s %s' "$A" "$B"
else
  printf '%s%s' "$A" "$B"
fi
