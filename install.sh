#!/usr/bin/env bash
# Installer for Claude Credit Agent. Safe to re-run (idempotent).
#
# What it does:
#   1. Checks for Python 3.11+ and the claude CLI.
#   2. Creates .venv in this folder and installs the Python dependencies.
#   3. Creates ~/.config/claude-credit-agent/.env from config/env.example if it is missing (chmod 600).
#   4. Installs the /usage-mode skill and the hooks into ~/.claude/.
#   5. Registers the credit_agent MCP server at user scope.
#   6. Merges the prompt hook, the MCP tool timeout, the ask rules and the status line into
#      ~/.claude/settings.json, after backing it up. An existing status line is kept and shown
#      next to the credit segment.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$HOME/.config/claude-credit-agent"
CLAUDE_DIR="$HOME/.claude"
PY="${PYTHON:-python3}"

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mError:\033[0m %s\n' "$*" >&2; exit 1; }

say "Checking requirements"
command -v "$PY" >/dev/null 2>&1 || fail "python3 not found (set PYTHON=/path/to/python3.11+)"
"$PY" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' \
  || fail "Python 3.11 or newer is required (found $("$PY" -V 2>&1))"
command -v claude >/dev/null 2>&1 || fail "Claude Code CLI ('claude') not found on PATH"
HOOK_PY="$(command -v python3)"   # interpreter for the stdlib-only hooks
echo "python: $("$PY" -V 2>&1) | claude: $(claude --version 2>/dev/null | head -1)"

say "Python environment"
[ -d "$REPO/.venv" ] || "$PY" -m venv "$REPO/.venv"
# The SDK wheel is ~180 MB. Use an on-disk temp dir in case /tmp is a small tmpfs.
mkdir -p "$REPO/.piptmp"
TMPDIR="$REPO/.piptmp" "$REPO/.venv/bin/pip" install -q --upgrade pip
TMPDIR="$REPO/.piptmp" "$REPO/.venv/bin/pip" install -q --resume-retries 30 -r "$REPO/requirements.txt"
rm -rf "$REPO/.piptmp"
"$REPO/.venv/bin/python" -c "import claude_agent_sdk; from mcp.server.fastmcp import FastMCP" && echo "imports OK"

say "Config file"
mkdir -p "$CONFIG_DIR" && chmod 700 "$CONFIG_DIR"
if [ ! -f "$CONFIG_DIR/.env" ]; then
  cp "$REPO/config/env.example" "$CONFIG_DIR/.env"
  chmod 600 "$CONFIG_DIR/.env"
  NEED_KEY=1
  echo "Created $CONFIG_DIR/.env"
else
  NEED_KEY=0
  echo "Keeping existing $CONFIG_DIR/.env"
fi

say "Skill and hooks"
mkdir -p "$CLAUDE_DIR/skills/usage-mode" "$CLAUDE_DIR/hooks"
cp "$REPO/claude/skills/usage-mode/SKILL.md" "$CLAUDE_DIR/skills/usage-mode/SKILL.md"
for f in credit-api-mode.py credit-statusline.py statusline-combined.sh; do
  cp "$REPO/claude/hooks/$f" "$CLAUDE_DIR/hooks/$f"
  chmod 755 "$CLAUDE_DIR/hooks/$f"
done

say "MCP server registration"
if claude mcp get credit_agent >/dev/null 2>&1; then
  echo "credit_agent already registered"
else
  claude mcp add --transport stdio --scope user credit_agent -- "$REPO/.venv/bin/python" "$REPO/mcp_bridge.py"
fi

say "Claude Code settings"
SETTINGS="$CLAUDE_DIR/settings.json"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.bak-credit-agent-install"
"$PY" - "$SETTINGS" "$CLAUDE_DIR" "$HOOK_PY" <<'EOF'
import json, sys
path, claude_dir, hook_py = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path) as f:
    s = json.load(f)

# 1. Prompt hook: repeats the hand-off rules while API mode is on.
hook_cmd = f'"{hook_py}" "{claude_dir}/hooks/credit-api-mode.py"'
ups = s.setdefault("hooks", {}).setdefault("UserPromptSubmit", [])
if not any("credit-api-mode.py" in h.get("command", "") for m in ups for h in m.get("hooks", [])):
    ups.append({"hooks": [{"type": "command", "command": hook_cmd, "timeout": 5}]})

# 2. How long Claude Code waits for one hand-off (ms). 24 h = effectively no limit.
s.setdefault("env", {}).setdefault("MCP_TOOL_TIMEOUT", "86400000")

# 3. Ask before the interactive session edits the credit agent's config.
ask = s.setdefault("permissions", {}).setdefault("ask", [])
for rule in ["Edit(~/.config/claude-credit-agent/**)", "Write(~/.config/claude-credit-agent/**)"]:
    if rule not in ask:
        ask.append(rule)

# 4. Status line: keep any existing one and show it next to the credit segment.
combiner = f'bash "{claude_dir}/hooks/statusline-combined.sh"'
current = (s.get("statusLine") or {}).get("command", "")
if current and "statusline-combined.sh" not in current:
    with open(f"{claude_dir}/hooks/statusline-original.cmd", "w") as f:
        f.write(current)
    print("Saved your existing status line to hooks/statusline-original.cmd")
if "statusline-combined.sh" not in current:
    s["statusLine"] = {"type": "command", "command": combiner}
print("statusLine -> statusline-combined.sh")

with open(path, "w") as f:
    json.dump(s, f, indent=2)
print("settings.json updated (backup: settings.json.bak-credit-agent-install)")
EOF

if [ "$NEED_KEY" = 1 ] || grep -q 'sk-ant-REPLACE-ME' "$CONFIG_DIR/.env"; then
  say "Next steps"
  echo "1. Put your Console API key in the config:  nano $CONFIG_DIR/.env"
  echo "2. Dry run (no API call):  $REPO/.venv/bin/python $REPO/credit_worker.py --check"
  echo "3. Restart Claude Code, then run  /usage-mode api  in a session."
else
  say "Dry run"
  "$REPO/.venv/bin/python" "$REPO/credit_worker.py" --check --project "$REPO" \
    || echo "Dry run failed. Check the API key in $CONFIG_DIR/.env"
  say "Done. Restart Claude Code, then run /usage-mode api in a session."
fi
