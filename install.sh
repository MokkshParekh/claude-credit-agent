#!/usr/bin/env bash
# Installer for Claude Credit Agent. Safe to re-run (idempotent).
# What it does:
#   1. Creates .venv and installs Python dependencies.
#   2. Creates ~/.config/claude-credit-agent/.env from config/env.example if missing (chmod 600).
#   3. Installs the /usage-mode skill and the hooks into ~/.claude/.
#   4. Registers the credit_agent MCP server at user scope.
#   5. Merges the hook, the MCP timeout, the ask rules and the status line into ~/.claude/settings.json,
#      backing it up first. An existing statusLine is left alone; the script prints how to combine it.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$HOME/.config/claude-credit-agent"
CLAUDE_DIR="$HOME/.claude"
PY="${PYTHON:-python3}"

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }

say "Python environment"
[ -d "$REPO/.venv" ] || "$PY" -m venv "$REPO/.venv"
# The SDK wheel is ~180 MB; use an on-disk temp dir in case /tmp is a small tmpfs.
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
  echo "Created $CONFIG_DIR/.env. Put your Console API key in it: nano $CONFIG_DIR/.env"
else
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
"$PY" - "$SETTINGS" "$CLAUDE_DIR" <<'EOF'
import json, sys
path, claude_dir = sys.argv[1], sys.argv[2]
s = json.load(open(path))
hook_cmd = f'/usr/bin/python3 "{claude_dir}/hooks/credit-api-mode.py"'
ups = s.setdefault("hooks", {}).setdefault("UserPromptSubmit", [])
if not any(h.get("command") == hook_cmd for m in ups for h in m.get("hooks", [])):
    ups.append({"hooks": [{"type": "command", "command": hook_cmd, "timeout": 5}]})
s.setdefault("env", {}).setdefault("MCP_TOOL_TIMEOUT", "86400000")
ask = s.setdefault("permissions", {}).setdefault("ask", [])
for rule in ["Edit(~/.config/claude-credit-agent/**)", "Write(~/.config/claude-credit-agent/**)"]:
    if rule not in ask:
        ask.append(rule)
if "statusLine" not in s:
    s["statusLine"] = {"type": "command", "command": f'/usr/bin/python3 "{claude_dir}/hooks/credit-statusline.py"'}
    print("statusLine set to the credit-agent segment")
else:
    print("You already have a statusLine. Keeping it. To show both, see 'Status line' in README.md")
json.dump(s, open(path, "w"), indent=2)
print("settings.json updated (backup: settings.json.bak-credit-agent-install)")
EOF

say "Dry run"
"$REPO/.venv/bin/python" "$REPO/credit_worker.py" --check --project "$REPO" || \
  echo "Dry run failed. Check the API key in $CONFIG_DIR/.env"

say "Done. Restart Claude Code, then run /usage-mode api in any session."
