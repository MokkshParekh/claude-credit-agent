---
name: usage-mode
description: "Switch this Claude Code session's work between the Claude plan and Anthropic API credits. '/usage-mode api' hands every task to the credit agent, which is billed to API promotional credits. '/usage-mode plan' goes back to normal in-session work. '/usage-mode' with no argument shows the current mode and today's credit spend."
argument-hint: "[api|plan|status]"
disable-model-invocation: true
---

# Usage mode switch

Requested mode: `$ARGUMENTS`. If it is empty, treat it as `status`.

The flag file for this session is `~/.local/state/claude-credit-agent/mode/$CLAUDE_CODE_SESSION_ID.on`. It exists only while API mode is on.

## `api`

1. Create the flag:

   ```bash
   mkdir -p ~/.local/state/claude-credit-agent/mode && touch ~/.local/state/claude-credit-agent/mode/"$CLAUDE_CODE_SESSION_ID".on && echo "usage mode: api ($CLAUDE_CODE_SESSION_ID)"
   ```

2. Call `mcp__credit_agent__get_credit_agent_status`.
   - If the tool is missing or errors, remove the flag (`rm -f ~/.local/state/claude-credit-agent/mode/"$CLAUDE_CODE_SESSION_ID".on`). Tell the user the `credit_agent` MCP server is not connected, and suggest `/mcp` or a Claude Code restart. Stop here.

3. Confirm in 2–3 lines:
   - Usage mode is **API credits**.
   - The model, today's spend, the daily cap and what remains.
   - `/usage-mode plan` switches back.

## `plan`

1. Remove the flag:

   ```bash
   rm -f ~/.local/state/claude-credit-agent/mode/"$CLAUDE_CODE_SESSION_ID".on && echo "usage mode: plan"
   ```

2. Confirm in 1–2 lines:
   - Usage mode is **Claude plan**, and work happens in-session again.
   - The credit agent's memory for this project is kept for the next switch to API mode.

From now on, ignore the API-mode rules below. Do tasks directly in this session.

## `status`

1. Check the flag:

   ```bash
   test -f ~/.local/state/claude-credit-agent/mode/"$CLAUDE_CODE_SESSION_ID".on && echo "usage mode: api" || echo "usage mode: plan"
   ```

2. Call `mcp__credit_agent__get_credit_agent_status`. If it fails, show only the mode.

3. Report in a short block:
   - the mode
   - the model and permission mode
   - spent today, the daily cap, what remains, and runs today

## Rules while usage mode is API

A hook repeats a short version of these rules on every prompt.

- **Delegate the work. Don't do it in-session.** For any request that needs tools, call `mcp__credit_agent__delegate_to_credit_agent`, then relay the result. This covers reading or editing files, running commands, browsing with Playwright, Burp, testing, reviews and research. Don't explore or verify with your own tools first, because that spends Claude plan tokens.
- **Write self-contained tasks.** The agent never sees this conversation. Each task must include:
  - the user's request, verbatim
  - the goal and the expected output format
  - scope and authorization for any security work, such as the program, in-scope targets and rules
  - URLs, accounts and file paths
  - relevant earlier findings or decisions from this conversation
  - constraints, such as what not to touch
- **Pick the right `project_path`.** Use the session's current working directory as an absolute path. The agent remembers its earlier tasks for the same `project_path`. Pass `fresh_session=true` only when the user starts unrelated work.
- **Relay the result concisely.** Keep the agent's final cost footer line. Don't redo the agent's work. If something looks wrong, delegate a follow-up task.
- **Answer directly only when no tools are needed.** That means pure conversation, questions about the mode, or summarizing what the agent already returned.
- **Daily budget:**
  - If the agent reports that the daily budget is reached, tell the user and stop.
  - Never change `DAILY_BUDGET_USD`, `MAX_BUDGET_USD` or anything in `~/.config/claude-credit-agent/` unless the user explicitly says so in their current message.
- **If delegation fails** (an error, a timeout, or the MCP server is down):
  - Report the error.
  - Ask whether to retry, or to do the work in-session on the Claude plan instead.
  - Never fall back silently.
