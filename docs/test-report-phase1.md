# Claude Credit Agent: Test Report

**Date:** 2026-11-27
**Machine:** Kali Linux (kernel 6.10.9), Python 3.14.6, Claude Code 2.1.332
**Plan under test:** `Claude Credit Agent Guide.md` in this folder

## 1. Verdict

**It works.** A Claude Code terminal session can hand work to a separate agent that is billed to the Anthropic API key, not to the Claude plan. Every test run used `apiKeySource: ANTHROPIC_API_KEY` and finished successfully.

**It cannot move the main interactive session onto credits.** Anthropic's docs list interactive Claude Code as not covered. That is the session you type into. This setup spends credits only on the work it hands off.

**"Full scale" with only promotional credits is realistic as a hand-off model.** Under that model the main session plans and reviews, and the credit agent does the heavy reading, review and analysis. The budget is enough for regular daily use (see section 5).

One check is still open: the Console still has to show that the spend came out of the **promotional** balance (section 6).

## 2. What the official docs say

These were checked against Anthropic's docs on 2026-11-27.

- **API credits for subscribers** (platform.claude.com/docs/en/about-claude/api-credits-for-subscribers):
  - Covered: Claude API, Managed Agents, the Agent SDK and the Playground.
  - Not covered: Claude Code and extra usage in the Claude apps.
- **Help Center article 17154008:**
  - Covered: *"API credits cover `claude -p` and the Claude Agent SDK when you run them yourself with an API key from your linked Claude Console organization, because that usage is billed as Agent SDK usage."*
  - Not covered: "Interactive Claude Code in the terminal, IDE, desktop, or web", and runs started by the GitHub Action, IDE extension or desktop app, even with `-p`.
- **When credits run out:** an organization that holds only these credits gets `Credit balance too low` for any request they don't cover. With no purchased credits, API requests stop until the next monthly grant. Nothing is ever charged to the Claude plan.

The design in the guide uses the Agent SDK route, which the docs cover.

## 3. Account state, as reported by the user from the Console

| Grant | Balance | Expires | Applies to |
|---|---|---|---|
| API credit (Max) | $100.00 of $100.00 (example) | <expiry-date> | Agent SDK, API, Batch API, Playground, Managed Agents |
| API credit (Ultra) | $<ultra-grant> (unchanged) | <expiry-date> | Agent SDK, API, Batch API, Playground, Managed Agents |

Total available: **$<total>**. The Max grant expires first, does not roll over, and should be used first.

## 4. What was built and tested

The files are in `~/claude-credit-agent/`:

| File | Purpose |
|---|---|
| `credit_worker.py` | The Agent SDK worker. It can also be run by itself from the command line. |
| `mcp_bridge.py` | The FastMCP stdio server, with the tools `delegate_to_credit_agent` and `reset_credit_agent_session`. |
| `requirements.txt` | `claude-agent-sdk>=0.2.160,<0.3`, `mcp>=1.28,<2`, `python-dotenv`. Installed: 0.2.189, 1.30.0, 1.2.4. |
| `.venv/` | The project virtual environment. |
| `~/.config/claude-credit-agent/.env` | The API key and limits. Permission 600, folder 700. |

Both Python files were written by a headless `claude -p` agent billed to the API key, not by the interactive session. The interactive session reviewed them afterwards.

### Fixes over the original guide

1. **Inherited variables.** A Claude Code session passes `CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT` and about 10 other `CLAUDE_CODE_*` variables to child processes. The worker removes them, because they could make usage count as Claude Code usage, which is not covered.
2. **Auth check.** The worker reads `apiKeySource` from the SDK's init message and refuses to run unless it is `ANTHROPIC_API_KEY`.
3. **Run results.** The final answer comes from `ResultMessage.result`. A run that stops on its turn or budget limit is flagged clearly. Every answer ends with a footer showing cost, turns and session ID.
4. **Path limit.** A `PreToolUse` hook blocks Read, Glob, Grep, Write and Edit outside the project. It resolves symlinks and also covers subagent calls. Bash cannot be limited this way, and a comment in the code says so.
5. **Lock and resume.** A per-project `flock` stops 2 runs on the same project at once. A failed session resume is retried once with a fresh session.
6. **SDK names checked against the installed 0.2.189 source:**
   - `permission_mode="dontAsk"` is valid.
   - The subagent tool is named `Agent`.
   - Hooks work with plain `query()`.
   - The SDK itself sets `CLAUDE_CODE_ENTRYPOINT=sdk-py`.

### Test results

| # | Test | Result | Cost (USD) |
|---|---|---|---|
| 1 | Direct API call with the key (curl, Haiku 5.5) | Passed: "credit test ok" | ~0.00004 |
| 2 | `claude -p` from the Claude Code Bash tool, inherited variables removed by hand | Passed: `apiKeySource=ANTHROPIC_API_KEY`, `success` | 0.0024 |
| 3 | Headless build agent writing both files (Sonnet 5.5, 13 turns) | Passed: `success`, both files compile | 0.3367 |
| 4 | Worker run by itself from the Claude Code environment, no manual cleanup (5 turns) | Passed: the worker removed the variables itself, used the API key, `success` | 0.0577 |
| 5 | Path-limit hook called directly with 6 cases | Passed: blocked `/etc/hostname`, `../../.ssh/id_rsa`, `../**`, `/home/USER`; allowed reads inside the project | 0 |
| 6 | `claude mcp add --scope user credit_agent` | Passed: `claude mcp list` shows `✔ Connected` | 0 |
| 7 | Hand-off from a new Claude Code session | **Pending:** needs a Claude Code restart | n/a |
| 8 | Console shows the spend came from promotional credits | **Pending:** see section 6 | n/a |

**Total spent so far: about $0.40.**

## 5. Can it run at full scale on promotional credits alone?

**Yes, as a hand-off model.** Measured costs:

| Kind of hand-off | Measured or expected cost |
|---|---|
| Small review or summary (≈5 turns, Sonnet) | about $0.06 (measured) |
| Medium build or analysis (≈13 turns, Sonnet) | about $0.34 (measured) |
| Large repo review with subagents (20–50 turns) | about $0.50–$2.00 (expected, not measured) |

With $200 a month from Ultra:
- about 3,000 small hand-offs, or
- about 600 medium ones, or
- about 100–400 large ones.

Even a heavy mix of hand-offs fits within one month's grant. This cycle you also have the extra $100 Max grant, which you lose on <expiry-date> if it's not used.

**What does not move to credits:**
- **The interactive session.** It still uses plan limits to plan the work, write the hand-off task and read the result. Plan usage drops, but it never reaches zero.
- **Context.** The worker does not see the main conversation, so every hand-off must be a complete task on its own. The worker does keep its own conversation for each project.

**Practical limits:**
- **Blocking.** The MCP call blocks the main session until the worker finishes. If long tasks hit Claude Code's MCP tool timeout, set `MCP_TOOL_TIMEOUT`.
- **One task per project.** Only one hand-off can run on a project at a time, because of the lock.
- **Read-only by default.** Edits (`CREDIT_AGENT_ALLOW_FILE_EDITS=1`) and Bash (`CREDIT_AGENT_ALLOW_BASH=1`) are opt-in. With Bash on, the path limit no longer holds.
- **When credits run out.** With only promotional credits, requests stop with `Credit balance too low`. Nothing is charged, **unless the organization has purchased credits or auto-reload is on**. Check that.

## 6. Open items

1. **Billing confirmed (2026-11-27, 07:49 UTC).** The Console's billing data was read directly, because the page itself never finished loading:
   - The "API credit (Max)" grant went from $100.00 to **$99.60** (example figures). That is the $0.40 the tests spent.
   - The "API credit (Ultra)" grant is unchanged at $<ultra-grant>.
   - There are no purchased credits (`tranches: []`), and auto-reload is **disabled**.
   - So every test was paid from promotional credits, and the earliest-expiring grant was used first.
2. **Rotate the API key.** It was pasted into the chat, so it is in the session transcript.
   1. Create a new key in the Console.
   2. Put it into `~/.config/claude-credit-agent/.env` yourself with `nano`.
   3. Revoke the old key.
3. **Set a workspace spend limit** and confirm **auto-reload is off**, so nothing can ever be charged to a card.
4. **Run the hand-off test.**
   1. Restart Claude Code.
   2. Run `/mcp` and check that `credit_agent` is listed.
   3. Ask: *"Use delegate_to_credit_agent with project_path /home/USER/claude-credit-agent to review mcp_bridge.py."*
5. **Small improvement.** Tell the worker to skip `.venv` and `node_modules` when listing files. In test 4, Glob filled up with `.venv` files and got cut off.

## 7. How to use it

- **Hand off:** in Claude Code, say *"Delegate to the credit agent: <complete task>, project_path <absolute path>"*.
- **Run it by itself:**
  ```bash
  ~/claude-credit-agent/.venv/bin/python ~/claude-credit-agent/credit_worker.py \
      --project "$PWD" --task "..." [--fresh]
  ```
- **Limits per run:** `MAX_BUDGET_USD` (now $0.50) and `MAX_TURNS` (now 8) in `.env`. For bigger tasks, raise them to about $2 and 20.
- **Reset a project's session:** the `reset_credit_agent_session` tool, or `--fresh`.
- **Uninstall:**
  ```bash
  claude mcp remove credit_agent
  rm -rf ~/claude-credit-agent ~/.config/claude-credit-agent ~/.local/state/claude-credit-agent
  ```
