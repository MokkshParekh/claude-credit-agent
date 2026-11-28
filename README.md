# Claude Credit Agent: use your Claude Max, Ultra and Team API credits in Claude Code

![Claude Credit Agent: use your Claude Max / Ultra / Team monthly API credits from Claude Code](assets/social-preview.png)

**Vibecoded by Mokksh Parekh**

**The compliant way to spend your Claude Max / Ultra / Team monthly API credits from inside Claude Code.** It's an MCP hand-off to a Claude Agent SDK worker, with a `/usage-mode` switch, a daily spending cap and a live status bar.

Claude Max, Ultra and Team plans include monthly Claude API credits ($100, $200 and up to $500), also called promotional credits. Anthropic's terms say those credits do **not** cover interactive Claude Code sessions, which is why people see `Credit balance is too low` when they try. They **do** cover the Claude Agent SDK, and `claude -p` when you run them yourself with an API key from the linked Console organization.

This project connects the two **without relabeling or proxying any traffic**. A local MCP server gives any Claude Code session a `delegate_to_credit_agent` tool. That tool runs the task in a separate **Claude Agent SDK worker** billed to your API credits. A `/usage-mode` command switches a session between:

- **`plan`**: normal Claude Code, which spends your Claude plan.
- **`api`**: the session hands every real task to the credit worker. Tool use, file reads, Playwright and long context all run on API credits. The session itself only writes the task and relays the result.

A status line segment shows the live split between API and plan for the session, and today's credit spend against a daily cap.

```
API ▓▓▓▓▓░░░ 62% | Plan 38% · credits today $3.92/$100 · plan 5h 41%
```

### Quick answers

- **Can I use my Claude Max / Ultra API credits in Claude Code?** Not in the interactive session directly. Anthropic excludes it. You can hand Claude Code's work to an Agent SDK worker, which *is* covered. That is what this project does.
- **Why does Claude Code say "Credit balance is too low" with my Max API key?** Interactive Claude Code requests count as Claude Code usage, which the plan's API credits don't cover. An organization that only has those credits rejects them.
- **Does this break Anthropic's terms?** It uses only the documented, covered route: the Agent SDK, run by you with your own Console API key. It doesn't spoof entrypoints or headers, and it doesn't proxy interactive traffic.
- **How much of my usage moves to credits?** The heavy part: tool calls, file and web reads, and long context. The interactive session's short relay turns stay on your plan.

> Built and tested on Linux with Claude Code 2.1.332, claude-agent-sdk 0.2.189, mcp 1.30.0 and Python 3.14, in November 2026.
> Billing rules last checked against Anthropic's docs on 2026-11-28. Anthropic can change them, so check the [official page](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers) before relying on this.
>
> Not affiliated with or endorsed by Anthropic.

---

## Table of contents

1. [Billing rules: what is and isn't covered](#1-billing-rules-what-is-and-isnt-covered)
2. [How it works](#2-how-it-works)
3. [Repository layout](#3-repository-layout)
4. [Requirements](#4-requirements)
5. [Installation](#5-installation)
6. [Configuration reference](#6-configuration-reference)
7. [Using it](#7-using-it)
8. [The status line](#8-the-status-line)
9. [Budget and safety controls](#9-budget-and-safety-controls)
10. [Security considerations](#10-security-considerations)
11. [Costs: what to expect](#11-costs-what-to-expect)
12. [What was tested](#12-what-was-tested)
13. [Troubleshooting](#13-troubleshooting)
14. [Limitations](#14-limitations)
15. [Updating and uninstalling](#15-updating-and-uninstalling)
16. [Design decisions and FAQ](#16-design-decisions-and-faq)
17. [References](#17-references)

---

## 1. Billing rules: what is and isn't covered

From Anthropic's docs ([API credits for subscribers](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers) and [Help Center 17154008](https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans)), as of November 2026:

| Product | Covered by plan API credits? |
|---|---|
| Claude API (Messages, Batch) | Yes |
| Claude Agent SDK, run by you with an API key from the linked organization | **Yes** |
| `claude -p`, run by you with an API key from the linked organization | **Yes** ("billed as Agent SDK usage") |
| Console Playground, Managed Agents | Yes |
| Interactive Claude Code (terminal, IDE, desktop, web) | **No** |
| Runs started by the GitHub Action, IDE extension or desktop app, even with `-p` | No |
| Extra usage in the Claude apps | No |

Other rules:
- Credits refresh each billing cycle and expire at its end, with no rollover.
- All API keys in the linked organization share one balance.
- When the credits run out and the organization has no purchased credits, requests stop with `Credit balance too low`. Nothing is charged to your plan.

**This project does not disguise interactive Claude Code traffic as SDK traffic.** No proxy is involved, and no request headers or entrypoints are rewritten. The interactive session keeps using your plan for its own turns. Only the work it explicitly hands off runs on credits, through a genuine Agent SDK program that you run with your own API key. That is the use the docs describe as covered.

---

## 2. How it works

```
 You
  │  /usage-mode api        (sets a per-session flag file)
  ▼
 Claude Code session ──────────────── runs on your Claude PLAN
  │   UserPromptSubmit hook adds "hand off this task" rules on every prompt
  │   status line shows: API ▓▓▓▓▓░░░ 62% | Plan 38% · credits today $3.92/$100
  │
  │  MCP tool call: delegate_to_credit_agent(task, project_path)
  ▼
 mcp_bridge.py  (FastMCP stdio server; one process per Claude Code session)
  │   validates input, passes the caller's session ID through
  ▼
 credit_worker.py ─────────────────── runs on API CREDITS
  │   1. loads ~/.config/claude-credit-agent/.env
  │   2. removes inherited Claude Code env vars (CLAUDECODE, CLAUDE_CODE_*, OAuth tokens)
  │   3. checks the daily budget in the ledger (refuses if the cap or reserve is reached)
  │   4. starts the Claude Agent SDK (bundled Claude Code CLI) with:
  │        model, permission mode, your skills and settings, chosen MCP servers (Playwright…),
  │        guard hooks, per-run budget = what is left today, resumed per-project session
  │   5. refuses to run unless the SDK reports apiKeySource == "ANTHROPIC_API_KEY"
  │   6. records the cost in the ledger (daily total + per calling session)
  ▼
 Anthropic API  →  promotional credits of the linked Console organization
```

### Components

| File | Installed to | Role |
|---|---|---|
| `credit_worker.py` | stays in the repo | The Agent SDK worker. Config, environment cleanup, auth check, budget ledger, guard hooks, session resume, MCP server selection, result formatting. Also a CLI (`--task`, `--check`). |
| `mcp_bridge.py` | stays in the repo | FastMCP stdio server with 3 tools: `delegate_to_credit_agent`, `reset_credit_agent_session`, `get_credit_agent_status`. Registered in Claude Code as `credit_agent`. |
| `claude/skills/usage-mode/SKILL.md` | `~/.claude/skills/usage-mode/` | The `/usage-mode [api\|plan\|status]` command and the hand-off rules. |
| `claude/hooks/credit-api-mode.py` | `~/.claude/hooks/` | UserPromptSubmit hook. While API mode is on for a session, it adds a short "hand this off" reminder to every prompt, so the behaviour survives context compaction. |
| `claude/hooks/credit-statusline.py` | `~/.claude/hooks/` | Status line segment, shown only in API mode. |
| `claude/hooks/statusline-combined.sh` | `~/.claude/hooks/` | Combiner that shows your existing status line, saved by the installer in `statusline-original.cmd`, next to the credit segment. |
| `config/env.example` | `~/.config/claude-credit-agent/.env` | All settings and the API key (chmod 600). |
| `install.sh` | — | Sets everything up. Safe to re-run. |
| `docs/original-guide.md` | — | The original research and implementation plan this project started from. |
| `docs/test-report-phase1.md` | — | First test report: billing confirmation and initial tests. |

### Runtime state (not in the repo)

| Path | Contents |
|---|---|
| `~/.config/claude-credit-agent/.env` | API key and settings |
| `~/.local/state/claude-credit-agent/ledger.json` | `{"YYYY-MM-DD": {"spent_usd", "runs", "sessions": {session_id: usd}}}`, the last 60 days |
| `~/.local/state/claude-credit-agent/sessions/<hash>.json` | The worker's saved SDK session ID per project folder, which gives it memory |
| `~/.local/state/claude-credit-agent/sessions/<hash>.lock` | Per-project lock, one task at a time |
| `~/.local/state/claude-credit-agent/mode/<session_id>.on` | Flag file: API mode is on for that Claude Code session |

### Why "hand-off" and not "switch the session"

A running Claude Code process can't change its own authentication, and interactive Claude Code isn't covered by the credits anyway. So `/usage-mode api` doesn't move the session onto credits. It changes what the session does: instead of working itself, it hands each task to the worker and relays the answer. Most tokens in agentic work are tool results and context re-reads, and those all happen inside the worker, so most of the spend moves to credits.

---

## 3. Repository layout

```
claude-credit-agent/
├── README.md                    ← this file
├── credit_worker.py             ← Agent SDK worker + CLI
├── mcp_bridge.py                ← MCP server exposed to Claude Code
├── requirements.txt
├── install.sh
├── config/
│   └── env.example              ← template for ~/.config/claude-credit-agent/.env
├── claude/
│   ├── skills/usage-mode/SKILL.md
│   └── hooks/
│       ├── credit-api-mode.py
│       ├── credit-statusline.py
│       └── statusline-combined.sh
└── docs/
    ├── original-guide.md
    └── test-report-phase1.md
```

---

## 4. Requirements

- Linux, or probably macOS. The code uses `fcntl`, so it does not run on Windows.
- Python 3.11 or newer (tested on 3.14).
- Claude Code CLI installed, with your plan login.
- A Claude **Max, Ultra or Team** plan with API credits claimed. In claude.ai, go to **Settings → Billing → API credits** and link a Console organization.
- An API key created in **that** Console organization (https://platform.claude.com/settings/keys).
- About 400 MB of disk for the venv. The SDK wheel bundles its own Claude Code binary of about 180 MB.
- Optional: the MCP servers you want the worker to use (Playwright and so on), already configured in `~/.claude.json` at user scope (`claude mcp add --scope user …`).

**Recommended in the Console before you start:**
- Make sure **auto-reload is off** and you have no purchased credits you don't want spent.
- Optionally create a dedicated workspace with a spend limit, and create the key there.

---

## 5. Installation

```bash
git clone https://github.com/MokkshParekh/claude-credit-agent.git ~/claude-credit-agent
cd ~/claude-credit-agent
./install.sh
nano ~/.config/claude-credit-agent/.env      # put your Console API key here, review the other settings
.venv/bin/python credit_worker.py --check    # dry run: auth source, model, tools, MCP servers
```

Expected `--check` output (no API call is made):

```
apiKeySource: ANTHROPIC_API_KEY
model: claude-sonnet-5-5
permissionMode: dontAsk
tools: 6
mcp_servers:
  (none)
```

With `CREDIT_AGENT_MCP_SERVERS=playwright` you would also see `- playwright: connected`.

**Choosing a permission mode:**

| You want | Settings in `.env` |
|---|---|
| Read-only reviews and analysis | `CREDIT_AGENT_PERMISSION_MODE=dontAsk`, `CREDIT_AGENT_ALLOW_FILE_EDITS=0`, `CREDIT_AGENT_ALLOW_BASH=0` |
| Edits but no shell (**template default**) | `dontAsk`, `ALLOW_FILE_EDITS=1`, `ALLOW_BASH=0` |
| Edits and shell, still allowlisted | `dontAsk`, `ALLOW_FILE_EDITS=1`, `ALLOW_BASH=1` |
| Everything, no prompts (trusted machines only) | `CREDIT_AGENT_PERMISSION_MODE=bypassPermissions` |

In `dontAsk` mode, every tool of each server in `CREDIT_AGENT_MCP_SERVERS` is allowed automatically.

Then **restart Claude Code**. Running sessions only load MCP servers, skills and hooks at start. To keep a conversation, exit and run `claude --resume <session-id>`.

### Manual installation (what `install.sh` does)

1. `python3 -m venv .venv && .venv/bin/pip install -r requirements.txt`
2. Copy `config/env.example` to `~/.config/claude-credit-agent/.env`, then `chmod 600` it and `chmod 700` the folder.
3. Copy the skill to `~/.claude/skills/usage-mode/` and the hooks to `~/.claude/hooks/`.
4. Register the MCP server:
   ```bash
   claude mcp add --transport stdio --scope user credit_agent -- \
       ~/claude-credit-agent/.venv/bin/python ~/claude-credit-agent/mcp_bridge.py
   ```
5. Add to `~/.claude/settings.json`:
   ```json
   {
     "hooks": {
       "UserPromptSubmit": [
         { "hooks": [ { "type": "command", "command": "/usr/bin/python3 \"/home/YOU/.claude/hooks/credit-api-mode.py\"", "timeout": 5 } ] }
       ]
     },
     "env": { "MCP_TOOL_TIMEOUT": "86400000" },
     "permissions": {
       "ask": [ "Edit(~/.config/claude-credit-agent/**)", "Write(~/.config/claude-credit-agent/**)" ]
     },
     "statusLine": { "type": "command", "command": "bash \"/home/YOU/.claude/hooks/statusline-combined.sh\"" }
   }
   ```
   If you already had a status line, put its command into `~/.claude/hooks/statusline-original.cmd`, and the combiner will show it next to the credit segment.
   - `MCP_TOOL_TIMEOUT` (in ms) is how long Claude Code waits for one hand-off. It is 24 hours here, which is effectively no limit.
   - The `ask` rules make the interactive session ask you before it edits the credit agent's config.

---

## 6. Configuration reference

All settings live in `~/.config/claude-credit-agent/.env`. The worker re-reads the file on every task, so most changes apply immediately without a restart.

| Key | Default | Meaning |
|---|---|---|
| `ANTHROPIC_API_KEY` | required | Console API key from the organization linked to your plan. |
| `CLAUDE_MODEL` | `claude-sonnet-5-5` | Model the worker uses. |
| `CREDIT_AGENT_PERMISSION_MODE` | `dontAsk` | `dontAsk` (safe default) allows only Read/Glob/Grep/Agent, the configured MCP servers and the two optional flags below; everything else is denied. `bypassPermissions` allows all tools with no prompts. Other SDK modes are accepted too. |
| `CREDIT_AGENT_SETTING_SOURCES` | `user,project` | Which Claude Code settings the worker loads (skills, CLAUDE.md, hooks, plugins). An empty value loads nothing. |
| `CREDIT_AGENT_MCP_SERVERS` | empty (none) | Names from `~/.claude.json` user-scope `mcpServers` that the worker may start, comma separated, for example `playwright`. Strict mode is on, so no other servers load, and `credit_agent` is always excluded. Playwright servers automatically get `--isolated`. |
| `CREDIT_AGENT_CONFINE_PATHS` | `0` | `1` blocks Read/Glob/Grep/Write/Edit outside the project folder. Bash is not covered. |
| `DAILY_BUDGET_USD` | `30` | Daily credit cap in USD (local date), from 0 to 1000. |
| `MIN_REMAINING_USD` | `0.50` | New runs are refused once less than this is left today (see [§9](#9-budget-and-safety-controls)). |
| `MAX_TURNS` | unlimited | Turn limit per task. `0`, `none`, `unlimited` or an empty value means no limit. Otherwise 1 to 1000. |
| `MAX_BUDGET_USD` | unset | Optional per-run cap, up to 1000. The effective per-run budget is the smaller of this and what is left today. |
| `CREDIT_AGENT_ALLOW_FILE_EDITS` | `0` (template: `1`) | Used only in `dontAsk` mode: allows Write/Edit. |
| `CREDIT_AGENT_ALLOW_BASH` | `0` | Used only in `dontAsk` mode: allows Bash. |

Invalid values produce a clear `Configuration error: …` and no API call is made.

**Test overrides:** the environment variables `CREDIT_AGENT_CONFIG_FILE` and `CREDIT_AGENT_STATE_DIR` point the worker and the status line at other files.

---

## 7. Using it

### In Claude Code

| Command | Effect |
|---|---|
| `/usage-mode api` | Turns API mode on for this session. It checks that `credit_agent` is connected and shows today's spend. |
| `/usage-mode plan` | Turns it off. The session does work itself again. |
| `/usage-mode` or `/usage-mode status` | Shows the mode, model, permission mode, spend, cap and runs today. |

While API mode is on, ask for things normally. The session writes a self-contained task and calls `delegate_to_credit_agent`. That call includes your request word for word, plus the goal, scope and authorization, URLs, paths, earlier findings and the output format. The session then relays the result. Every result ends with a footer:

```
---
subtype: success | turns: 7 | cost_usd: 0.111248 | session_id: 3a433c7b-…
```

**How sessions behave:**
- **Memory:** the worker keeps one memory per project folder (`project_path`). Follow-ups such as "continue the review" work. `fresh_session=true`, or the `reset_credit_agent_session` tool, starts over.
- **Long tasks:** a hand-off that runs longer than about 2 minutes moves to the background in Claude Code. You get a notification when it finishes, and you can keep working meanwhile. Background hand-offs are cancelled if you exit the session.
- **One task per project:** a second task on the same project folder while one is running is refused immediately. This holds across sessions too.

### From a plain terminal (no Claude Code involved, 100% credits)

```bash
~/claude-credit-agent/.venv/bin/python ~/claude-credit-agent/credit_worker.py \
    --project /path/to/repo --task "Review auth.py for security issues" [--fresh]

~/claude-credit-agent/.venv/bin/python ~/claude-credit-agent/credit_worker.py --check   # dry run
```

---

## 8. The status line

When API mode is on for a session, the status line shows:

```
API ▓▓▓▓▓░░░ 62% | Plan 38% · credits today $3.92/$100 · plan 5h 41%
```

| Part | Source |
|---|---|
| `API x% \| Plan y%` | This session's credit spend (`ledger[today].sessions[session_id]`) against its plan-equivalent cost (`cost.total_cost_usd` from Claude Code's status line JSON) |
| `credits today $a/$b` | Today's total credit spend from the ledger, against `DAILY_BUDGET_USD`. Yellow from 60% of the cap, red from 85% |
| `plan 5h n%` | Your plan's 5-hour usage, when Claude Code includes `rate_limits` in the status line JSON |

In plan mode the segment prints nothing.

**Combining with an existing status line:** if you already had a status line, `install.sh` saves its command to `~/.claude/hooks/statusline-original.cmd` and points Claude Code at `statusline-combined.sh`. The combiner runs your original command and the credit segment, each with a 2-second timeout where `timeout` or `gtimeout` is available, and joins their outputs. To change your original status line later, edit `statusline-original.cmd`.

**Notes:**
- A long-running session shows a high Plan share, because its plan-equivalent cost includes all earlier turns. A fresh session in API mode shows the real split.
- Spend is attributed to sessions only after the bridge has started, because the bridge reads `CLAUDE_CODE_SESSION_ID` at startup. After `/clear` the session ID changes, so reconnect `credit_agent` in `/mcp`.

---

## 9. Budget and safety controls

| Control | How it works |
|---|---|
| **Daily cap** | Before every run, the worker reads today's ledger total. Once it is at or over `DAILY_BUDGET_USD - MIN_REMAINING_USD`, it returns `BUDGET_REACHED: … No API call was made. Ask the user whether to EXTEND … or HOLD …`. In API mode the session then asks you whether to extend or hold. |
| **Reserve** | The SDK only checks `max_budget_usd` **between turns**. One turn on a large resumed context can cost about $1, so a run that starts with $0.35 left can finish at about $1 over. The `MIN_REMAINING_USD` reserve (default $0.50) keeps that overshoot small. |
| **Per-run budget** | Each run gets `max_budget_usd` = what is left today, or `MAX_BUDGET_USD` if that is lower. **Hand-offs running at the same time on different projects** each start with the full remaining amount, so together they can overshoot the cap. Set `MAX_BUDGET_USD` if you run hand-offs in parallel. |
| **Auth check** | The worker refuses to run unless the SDK's init message reports `apiKeySource: ANTHROPIC_API_KEY`. That way a stray OAuth or plan login is never used by mistake. |
| **Environment cleanup** | `CLAUDECODE`, `AI_AGENT`, `CLAUDE_PID`, `CLAUDE_EFFORT`, all `CLAUDE_CODE_*` variables, `ANTHROPIC_AUTH_TOKEN` and `ANTHROPIC_BASE_URL` inherited from the interactive session are removed. The SDK then sets its own `CLAUDE_CODE_ENTRYPOINT=sdk-py`, so usage is attributed correctly. |
| **Config and ledger guard** | A PreToolUse hook, always on, denies Write/Edit/MultiEdit/NotebookEdit into `~/.config/claude-credit-agent` or `~/.local/state/claude-credit-agent`, and any Bash command mentioning those paths. Tested: the CLI honours this deny even in `bypassPermissions`. The agent therefore can't raise its own budget. |
| **Recursion guard** | The worker never loads the `credit_agent` server, because it runs in strict MCP mode with an allowlist, and `mcp__credit_agent__*` is also in `disallowed_tools`. |
| **Per-project lock** | `fcntl.flock` on a lock file per project. A concurrent task is refused at once instead of corrupting the session mapping. |
| **Resume fallback** | If resuming a saved session fails, the mapping is deleted and the task retries once with a fresh session. |
| **Config validation** | Missing key, out-of-range numbers, unknown modes and a missing file each produce a clear error before any API call. |
| **Interactive session** | The `ask` rules in `settings.json` make Claude Code ask before editing the credit agent's config. The skill tells the session never to change the cap unless you say so in your current message. |

---

## 10. Security considerations

- **The default is `dontAsk`**, an allowlist: file tools, the subagent tool and the MCP servers you list. Bash and edits are controlled by the two flags.
- **`bypassPermissions` means no prompts.** The worker can run any command, edit any file your user can, and browse anywhere. Opt in only on machines and projects you trust, never as root.
- **Prompt injection.** Web pages, repositories and tool output are untrusted. A malicious page could try to steer the agent. The system prompt tells it to treat such content as data, but that is not a guarantee. For untrusted targets, consider `CREDIT_AGENT_PERMISSION_MODE=dontAsk` with Bash off, or `CREDIT_AGENT_CONFINE_PATHS=1`.
- **Bash can't be confined by path.** The path guard covers only the file tools.
- **API key handling.**
  - The key lives only in `~/.config/claude-credit-agent/.env`, with permissions 600 and the folder at 700.
  - It is never logged or returned.
  - Never paste it into a chat. If you do, rotate it in the Console.
  - **Do not** put `ANTHROPIC_API_KEY` in your shell profile. Interactive Claude Code would then try to use it instead of your plan login, and those requests aren't covered by credits.
- **Security testing.** If you use the Burp or Playwright tools for security work, put the program scope and authorization in the task. The worker's prompt tells it to stay inside the stated scope.
- **Shared balance.** Every key in the linked organization draws from the same credits.

---

## 11. Costs: what to expect

Prices per million tokens, from the [pricing page](https://platform.claude.com/docs/en/about-claude/pricing) in November 2026:

| Model | Input | 5m cache write | 1h cache write | Cache read | Output |
|---|---|---|---|---|---|
| Opus 5.5 | $4 | $5 | $8 | $0.20 | $20 |
| Sonnet 5.5 | $2 | $2.50 | $4 | $0.10 | $10 |
| Haiku 5.5 (prompts up to 100K tokens) | $0.10 | $0.125 | $0.20 | $0.01 | $0.50 |

Measured hand-off costs with Sonnet 5.5, the worker's default:

| Task | Turns | Cost |
|---|---|---|
| Short review of one file | 2 | $0.06 |
| Edit, add a test and run the tests | 4 | $0.13 |
| Playwright: open 2 browsers and report | 6–8 | $0.07–0.11 |
| Build a feature: status line, 4 files | 21 | $0.46 |
| Read a whole package and summarize it | 29 | $0.86 |
| 2 turns on a resumed **very large** session | 2 | $0.97–1.04 |

**Rule of thumb:** an agentic review that processes about 2.7M tokens, mostly cache reads, costs about **$1.70 on Opus 5.5** and **$0.85 on Sonnet 5.5**. Cache writes and output are the expensive parts. Cache reads are about 95% of the tokens but only about 30% of the cost.

Ways to keep costs down:
- Use `fresh_session=true` for unrelated work, so the worker doesn't re-read a huge old context.
- Keep tasks focused.
- Watch the status line.

**The SDK's `total_cost_usd` is an estimate made on your machine.** The Console's billing page is the authoritative figure. In testing, the Console lagged our ledger by 20 minutes or more.

---

## 12. What was tested

Everything ran on the target machine with real credits. The daily cap was set to $3 for the test.

| # | Test | Result |
|---|---|---|
| 1 | Direct API call with the key, and `claude -p` with the key | ✅ `apiKeySource: ANTHROPIC_API_KEY` |
| 2 | Billing lands on promotional credits | ✅ Read from the Console: the Max grant went down, the Ultra grant was untouched, purchased credits stayed at $0, auto-reload off |
| 3 | Dry run `--check` | ✅ 12 s startup, 3 MCP servers connected, 101 tools |
| 4 | MCP bridge: tool list and status | ✅ 3 tools |
| 5 | Bad input (relative path, missing folder, empty task) | ✅ Clear errors, $0 |
| 6 | Basic review handed off through MCP | ✅ Found both planted bugs, $0.059 |
| 7 | Session memory: resume remembers, `fresh_session` forgets | ✅ Both |
| 8 | Edits and Bash with all permissions | ✅ Fixed a bug, added a test, ran it, reported the real output |
| 9 | Config and ledger guard | ✅ Unit check: 4 of 4 blocked. Live in `bypassPermissions`: the hook blocked a Write and no file was created |
| 10 | Recursion guard | ✅ 0 `credit_agent` tools visible to the worker |
| 11 | Playwright through the worker | ✅ after a fix: 2 Playwright servers shared one browser profile, now `--isolated`. A proxied Playwright server correctly reports `ERR_PROXY_CONNECTION_FAILED` when its proxy is down |
| 11b | Safe default (`dontAsk`, edits on, Bash off, Playwright listed) | ✅ Playwright allowed, file created, Bash denied with a clear message, $0.06 |
| 12 | Two tasks at once on the same project | ✅ The second was refused in 2 s |
| 13 | Daily cap | ✅ Refused with no API call after the cap. ⚠️ The overshoot between turns led to the `MIN_REMAINING_USD` reserve fix |
| 14 | Invalid config | ✅ 6 of 6 clear errors, $0 |
| 15 | In-session flow: `/usage-mode api`, then `BUDGET_REACHED`, then "extend or hold?", then extend, then success | ✅ |
| 16 | Status line segment: with and without the flag, corrupt ledger, missing fields | ✅ |

Details of the first test round are in `docs/test-report-phase1.md`.

---

## 13. Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `/usage-mode api` says `credit_agent` is not connected, or `/mcp` doesn't list it | The session started before the server was registered. Exit and run `claude --resume <id>`. |
| A config error that doesn't match your `.env`, such as `MAX_TURNS must be between 1 and 200 (got 0)` | That session's bridge is running **old code**. Python loaded it when the server started. In that session run `/mcp`, select `credit_agent` and choose **Reconnect**. Do this after every code update. |
| `Control request timeout: initialize`, or very slow startup | The machine is short on RAM or swap, or an MCP server is slow to start. The worker allows 5 minutes. Check `free -h` and `uptime`, close stale `playwright-mcp` or Claude processes, and cut down `CREDIT_AGENT_MCP_SERVERS`. |
| `Browser is already in use for …mcp-chrome…` | The Playwright profile is shared. The worker adds `--isolated` automatically. If you see this, make sure the server's command contains `playwright-mcp`. |
| `ERR_PROXY_CONNECTION_FAILED` from a Playwright server that uses `--proxy-server` | The proxy it points at isn't running. |
| A tool is denied with `No such tool available` | In `dontAsk` mode only allowlisted tools exist. Enable it with `CREDIT_AGENT_ALLOW_FILE_EDITS` or `CREDIT_AGENT_ALLOW_BASH`, add the MCP server to `CREDIT_AGENT_MCP_SERVERS`, or switch to `bypassPermissions`. |
| `Configuration error: …` right after you changed `.env` | Check the value against the table in [§6](#6-configuration-reference). If the error doesn't match your file, the session is running old code: reconnect `credit_agent` in `/mcp`. |
| `BUDGET_REACHED` | The daily cap was reached. Raise `DAILY_BUDGET_USD` yourself, or wait for local midnight. |
| `Credit balance too low` | The organization's credits are used up, or the key belongs to the wrong organization. Check the Console's billing page. |
| `refusing to run: auth source is …` | The SDK picked up another credential. Check the key in `.env`, and that no `apiKeyHelper` is configured in the loaded settings. |
| `pip` fails with `No space left on device` | `/tmp` is a small tmpfs. `install.sh` already uses an on-disk temp folder. For manual installs, set `TMPDIR=$PWD/.piptmp`. |
| The status bar shows 0% API after `/clear` | The session ID changed. Reconnect `credit_agent` in `/mcp`. |
| A hand-off "timed out" | It exceeded `MCP_TOOL_TIMEOUT`. The worker may still have finished and logged its cost, but the result is lost. Raise the timeout, or split the task. |

---

## 14. Limitations

- The interactive session's own turns (writing the task, relaying the result) are always billed to your plan. Only the handed-off work uses credits.
- The worker does not see the conversation. Each task must carry its own context.
- Each hand-off starts the bundled CLI and your MCP servers. That takes about 10 to 15 seconds on a healthy machine and much longer under memory pressure.
- The worker's browser is isolated, so it doesn't share your interactive browser's logins. Put the login steps in the task, or extend the MCP config with `--storage-state`.
- The per-session split on the status line is approximate, because the plan side is Claude Code's API-equivalent estimate.
- The cost figures are estimates. The Console is authoritative.
- Hand-offs running in parallel on different projects can overshoot the daily cap (see [§9](#9-budget-and-safety-controls)).
- Not affiliated with or endorsed by Anthropic.

---

## 15. Updating and uninstalling

**Update:**
```bash
cd ~/claude-credit-agent && git pull && ./install.sh
```
Then reconnect `credit_agent` in `/mcp` in every open session, or restart them.

**Uninstall:**
```bash
claude mcp remove credit_agent --scope user
rm -rf ~/.claude/skills/usage-mode
rm -f ~/.claude/hooks/credit-api-mode.py ~/.claude/hooks/credit-statusline.py ~/.claude/hooks/statusline-combined.sh
# then remove the credit-api-mode hook, MCP_TOOL_TIMEOUT, the two ask rules and the statusLine from ~/.claude/settings.json
rm -rf ~/.config/claude-credit-agent ~/.local/state/claude-credit-agent
rm -rf ~/claude-credit-agent
```
Afterwards, revoke the API key in the Console if you no longer need it.

---

## 16. Design decisions and FAQ

### How do I use Claude Max API credits with Claude Code?
Install this project, put a Console API key from the organization linked to your plan into `~/.config/claude-credit-agent/.env`, restart Claude Code and run `/usage-mode api`. Tasks then run in the Agent SDK worker on your credits.

### Do Claude Max / Ultra API credits cover Claude Code?
No, not interactive Claude Code: the terminal, IDE, desktop and web. They cover the Claude API, the Agent SDK, `claude -p` run yourself with an API key from the linked organization, Managed Agents and the Console Playground. See [§1](#1-billing-rules-what-is-and-isnt-covered).

### Why do I get "Credit balance is too low" in Claude Code?
Your Console organization only has plan API credits, and the request came from a product those credits don't cover, such as interactive Claude Code, an IDE extension or the GitHub Action. Handing the work to the Agent SDK, which this project does, avoids that.

### Is this different from tools that set `CLAUDE_CODE_ENTRYPOINT` or proxy Claude Code?
Yes. Those make interactive Claude Code traffic look like SDK traffic, which goes against the documented scope of the credits. This project never rewrites how Claude Code identifies itself. The worker is a genuine Agent SDK program.

### Do the credits expire?
Yes, at the end of each billing cycle, with no rollover. That is a good reason to actually use them.


### Why not just run Claude Code interactively with the API key?
Interactive Claude Code is excluded from the credits. With only promotional credits in the organization, those requests fail with `Credit balance too low`.

### Why not a proxy that relabels requests?
It would misrepresent interactive traffic to Anthropic's billing system. That breaks the credit terms and risks the account. This project uses only the documented, covered route.

### Why MCP and not a subagent?
Subagents run inside the session's own process and authentication, which is your plan. An MCP server is a separate process with its own credentials, the API key.

### Why stdio MCP?
It needs no network port, no TLS and no daemon. Claude Code starts and stops it with the session.

### Why Sonnet 5.5 by default?
It costs half as much as Opus 5.5 per token and handles hand-off work well. Change `CLAUDE_MODEL` if you want a different model.

### Why per-project memory?
Follow-up hand-offs such as "continue" become cheap and natural. Use `fresh_session` when context isn't needed.

### Why `strict_mcp_config` with an allowlist?
Loading every user MCP server made startup take minutes on a busy machine. It would also start `credit_agent` inside the worker.

### Can it run several hand-offs in parallel?
Yes, on different project folders. On the same folder, only one runs at a time.

---

## 17. References

- [API credits for Max, Ultra and Team plans](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers)
- [Help Center: monthly API credits](https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans)
- [Claude Agent SDK overview](https://code.claude.com/docs/en/agent-sdk/overview) and [Python SDK](https://github.com/anthropics/claude-agent-sdk-python)
- [Claude Code MCP](https://code.claude.com/docs/en/mcp), [Status line](https://code.claude.com/docs/en/statusline) and [Hooks](https://code.claude.com/docs/en/hooks)
- [MCP Python SDK (v1)](https://github.com/modelcontextprotocol/python-sdk)
- [Pricing](https://platform.claude.com/docs/en/about-claude/pricing)

---

Vibecoded by **Mokksh Parekh**.
