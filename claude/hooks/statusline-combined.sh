#!/bin/bash
# Combines the caveman status line badge with the credit-agent API-mode bar.
# Each part is optional; a failing or slow part is skipped, never fatal.
IN=$(cat)
D="$(dirname "$0")"
A=$(printf '%s' "$IN" | timeout 2 bash "$D/caveman-statusline.sh" 2>/dev/null)
B=$(printf '%s' "$IN" | timeout 2 /usr/bin/python3 "$D/credit-statusline.py" 2>/dev/null)
if [ -n "$A" ] && [ -n "$B" ]; then
  printf '%s %s' "$A" "$B"
else
  printf '%s%s' "$A" "$B"
fi
