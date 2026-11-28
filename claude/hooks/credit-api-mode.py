#!/usr/bin/env python3
"""UserPromptSubmit hook for the credit agent's API hand-off mode.

When /activate-api has created a flag file for this session, inject a short
reminder on every prompt so the session keeps delegating work to the credit
agent (billed to Anthropic API credits), even after context compaction.
"""
import json
import os
import sys

MODE_DIR = os.path.expanduser("~/.local/state/claude-credit-agent/mode")


def main() -> None:
    try:
        data = json.load(sys.stdin)
    except ValueError:
        data = {}
    session_id = data.get("session_id") or os.environ.get("CLAUDE_CODE_SESSION_ID", "")
    if not session_id or not os.path.exists(os.path.join(MODE_DIR, f"{session_id}.on")):
        return
    cwd = data.get("cwd") or os.getcwd()
    print(
        "API HAND-OFF MODE ACTIVE. Do not do this request's work yourself (no Read/Grep/Bash/Playwright/etc. "
        "for the task). Write ONE self-contained task: the user's request verbatim plus every piece of context "
        "the agent needs from this conversation (goal, scope and authorization, targets/URLs, file paths, prior "
        "findings, expected output format). Call mcp__credit_agent__delegate_to_credit_agent with "
        f"project_path=\"{cwd}\" (fresh_session=true only when the user starts unrelated work). Relay the result "
        "concisely and keep its cost footer line. Answer directly only for pure conversation or questions about "
        "this mode. Never change DAILY_BUDGET_USD or anything in ~/.config/claude-credit-agent without the "
        "user's explicit permission. Switch back with /usage-mode plan."
    )


if __name__ == "__main__":
    main()
