#!/usr/bin/env python3
"""Status line segment for the credit agent's API mode (stdlib only).

Reads the Claude Code status line JSON on stdin. Prints nothing unless the API
mode flag file exists for this session. Otherwise prints a bar of this
session's API-credit spend vs. its plan-equivalent cost, plus today's credit
spend against the daily cap. Never raises; reads state files read-only.

Test overrides: CREDIT_AGENT_STATE_DIR, CREDIT_AGENT_CONFIG_FILE.
"""
import json
import os
import sys
import time

HOME = os.path.expanduser("~")
STATE = os.environ.get("CREDIT_AGENT_STATE_DIR") or os.path.join(HOME, ".local/state/claude-credit-agent")
CONFIG = os.environ.get("CREDIT_AGENT_CONFIG_FILE") or os.path.join(HOME, ".config/claude-credit-agent/.env")
BAR = 8

RST = "\033[0m"
DIM = "\033[38;5;245m"
API_C = "\033[38;5;80m"    # teal
PLAN_C = "\033[38;5;111m"  # soft blue
OK, WARN, BAD = "\033[38;5;114m", "\033[38;5;221m", "\033[38;5;203m"


def num(v):
    try:
        f = float(v)
        return f if f == f and f not in (float("inf"), float("-inf")) else None
    except (TypeError, ValueError):
        return None


def read_json(path):
    try:
        with open(path, "rb") as f:
            data = json.loads(f.read(4_000_000))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def daily_cap():
    try:
        with open(CONFIG, "r", errors="replace") as f:
            for line in f.read(100_000).splitlines():
                line = line.strip()
                if line.startswith("export "):
                    line = line[7:].lstrip()
                key, sep, val = line.partition("=")
                if sep and key.strip() == "DAILY_BUDGET_USD":
                    return num(val.split("#")[0].strip().strip("'\""))
    except OSError:
        pass
    return None


def main():
    try:
        data = json.load(sys.stdin)
        if not isinstance(data, dict):
            return
    except ValueError:
        return
    sid = data.get("session_id")
    if not isinstance(sid, str) or not (0 < len(sid) <= 128) \
            or not all((c.isascii() and c.isalnum()) or c in "._-" for c in sid) or sid.startswith("."):
        return
    if not os.path.isfile(os.path.join(STATE, "mode", f"{sid}.on")):
        return

    entry = read_json(os.path.join(STATE, "ledger.json")).get(time.strftime("%Y-%m-%d"))
    entry = entry if isinstance(entry, dict) else {}
    sessions = entry.get("sessions")
    api = num(sessions.get(sid)) if isinstance(sessions, dict) else None
    api = max(api or 0.0, 0.0)
    today = max(num(entry.get("spent_usd")) or 0.0, 0.0)

    cost = data.get("cost")
    plan = num(cost.get("total_cost_usd")) if isinstance(cost, dict) else None
    plan = max(plan or 0.0, 0.0)

    total = api + plan
    if total > 0:
        pct = round(100 * api / total)
        filled = min(BAR, round(BAR * api / total))
        bar = f"{API_C}{'▓' * filled}{DIM}{'░' * (BAR - filled)}"
        shares = f"{API_C}API {bar} {API_C}{pct}%{DIM} | {PLAN_C}Plan {100 - pct}%"
    else:
        shares = f"{API_C}API {DIM}{'░' * BAR} – | {PLAN_C}Plan –"

    cap = daily_cap()
    if cap and cap > 0:
        r = today / cap
        c = BAD if r >= 0.85 else WARN if r >= 0.6 else OK
        credits = f"{DIM}credits today {c}${today:.2f}{DIM}/${cap:g}"
    else:
        credits = f"{DIM}credits today {OK}${today:.2f}"

    out = f"{shares}{DIM} · {credits}"

    rl = data.get("rate_limits")
    five = rl.get("five_hour") if isinstance(rl, dict) else None
    p5 = num(five.get("used_percentage")) if isinstance(five, dict) else None
    if p5 is not None:
        c = BAD if p5 >= 85 else WARN if p5 >= 60 else PLAN_C
        out += f"{DIM} · plan 5h {c}{p5:.0f}%"
    sys.stdout.write(out + RST)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
