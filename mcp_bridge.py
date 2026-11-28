#!/usr/bin/env python3
"""MCP stdio bridge exposing the credit worker. stdout is protocol-only."""
import logging
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mcp.server.fastmcp import FastMCP  # noqa: E402
from credit_worker import get_status, reset_session, run_agent  # noqa: E402

# Read at import: run_agent later scrubs CLAUDE_CODE_* from os.environ. The ID
# lets the ledger attribute spend to the Claude Code session that launched us.
CALLER_SESSION_ID = os.environ.get("CLAUDE_CODE_SESSION_ID") or None

logging.basicConfig(level=logging.WARNING, stream=sys.stderr)

mcp = FastMCP("credit_agent")


def _check(task: str | None, project_path: str) -> str | None:
    if not isinstance(project_path, str) or not os.path.isabs(project_path):
        return "project_path must be an absolute path"
    if not os.path.isdir(project_path):
        return f"project_path is not a directory: {project_path}"
    if task is not None and (not isinstance(task, str) or not task.strip()):
        return "task must be a non-empty string"
    return None


@mcp.tool()
async def delegate_to_credit_agent(task: str, project_path: str, fresh_session: bool = False) -> str:
    """Hand a task to an independent full-power agent billed to Anthropic API credits.

    The agent's tools and permissions come from the user's config (file tools,
    optionally shell, MCP servers such as Playwright, the user's skills). It remembers earlier tasks
    for the same project_path unless fresh_session=True. It does NOT see your
    conversation, so the task must include all needed context: goal,
    scope/authorization, URLs, credentials-handling notes, file paths, prior
    findings and the expected output format. project_path must be an absolute
    path to the project directory (the agent's working directory).
    Results end with a cost footer.
    """
    try:
        if (err := _check(task, project_path)):
            return f"Credit agent error: ValueError: {err}"
        return await run_agent(task, project_path, fresh_session, caller_session_id=CALLER_SESSION_ID)
    except Exception as e:
        return f"Credit agent error: {type(e).__name__}: {e}"


@mcp.tool()
async def reset_credit_agent_session(project_path: str) -> str:
    """Delete the saved agent session for a project so the next task starts fresh."""
    try:
        if (err := _check(None, project_path)):
            return f"Credit agent error: ValueError: {err}"
        return reset_session(project_path)
    except Exception as e:
        return f"Credit agent error: {type(e).__name__}: {e}"


@mcp.tool()
async def get_credit_agent_status() -> str:
    """Show the credit agent's model, permission mode, daily budget/spend and saved sessions (no API calls)."""
    try:
        st = get_status()
        sessions = st.pop("sessions")
        lines = [f"{k}: {', '.join(v) if isinstance(v, list) else v}" for k, v in st.items()]
        lines.append("saved sessions:" + ("" if sessions else " none"))
        lines += [f"  - {s['project']} | {s['session_id']} | updated {s['updated']}" for s in sessions]
        return "\n".join(lines)
    except Exception as e:
        return f"Credit agent error: {type(e).__name__}: {e}"


if __name__ == "__main__":
    mcp.run(transport="stdio")
