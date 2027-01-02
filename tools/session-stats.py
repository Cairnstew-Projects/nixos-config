#!/usr/bin/env python3
"""session-stats.py — one-shot stats for an opencode session.

Collapses the schema discovery the SELF_IMPROVE efficiency lens re-runs every
session. Reads the live tables (`session_v2`, `session_message`) and falls back
to the legacy pair (`session`, `part`) for sessions written before 2026-11-02.

Usage:
    tools/session-stats.py [--session ID] [--db PATH] [--top N] [--pretty]

Session resolution: --session, else $OPENCODE_SESSION_ID, else the most
recently updated row in `session_v2`.

Output (JSON by default):
    {
      "available": true,
      "session": "ses_...",
      "source": "session_v2",
      "agent": "build",
      "model": "deepseek-v4.1-flash",
      "cost": 0.0,
      "tokens": {input, output, reasoning, cache_read, cache_write},
      "messages": {"assistant": N, "user": N, ...},
      "tools": {"shell": N, ...},
      "top_commands": [{"command": "nix eval", "count": N}, ...]
    }

A missing session row prints {"available": false, "reason": "..."} and exits 0:
the lens must report "unavailable", never infer zero.
"""

import argparse
import json
import os
import re
import sqlite3
import sys
from collections import Counter
from pathlib import Path

DEFAULT_DB = Path.home() / ".local/share/opencode/opencode.db"

# `cd /path && …`, `cd "/path with space" && …`, `cd /path; …`
_CD_RE = re.compile(
    r"""^cd\s+(?:"[^"]*"|'[^']*'|\S+)\s*(?:&&|;)\s*(.*)$""", re.DOTALL
)


def normalise_command(cmd: str) -> str:
    """Collapse a shell command to a stable 'first two words' bucket."""
    text = cmd.strip()
    match = _CD_RE.match(text)
    if match:
        text = match.group(1).strip()
    # Drop leading environment assignments (`FOO=bar BAR=baz cmd …`).
    words = text.split()
    while words and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", words[0]):
        words = words[1:]
    if not words:
        return "<empty>"
    return " ".join(words[:2])


def open_readonly(path: Path) -> sqlite3.Connection:
    uri = path.resolve().as_uri() + "?mode=ro"
    conn = sqlite3.connect(uri, uri=True, timeout=5)
    conn.row_factory = sqlite3.Row
    return conn


def has_table(conn: sqlite3.Connection, name: str) -> bool:
    row = conn.execute(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (name,)
    ).fetchone()
    return row is not None


def table_columns(conn: sqlite3.Connection, name: str) -> set[str]:
    return {row["name"] for row in conn.execute(f"PRAGMA table_info({name})")}


def resolve_session(conn: sqlite3.Connection, explicit: str | None) -> str | None:
    if explicit:
        return explicit
    env = os.environ.get("OPENCODE_SESSION_ID")
    if env:
        return env
    for table in ("session_v2", "session"):
        if not has_table(conn, table):
            continue
        row = conn.execute(
            f"SELECT id FROM {table} ORDER BY time_updated DESC LIMIT 1"
        ).fetchone()
        if row:
            return row["id"]
    return None


def load_session_row(conn: sqlite3.Connection, session_id: str):
    """Return (row, source_table) preferring the live table."""
    for table in ("session_v2", "session"):
        if not has_table(conn, table):
            continue
        cols = table_columns(conn, table)
        if "id" not in cols:
            continue
        row = conn.execute(f"SELECT * FROM {table} WHERE id = ?", (session_id,)).fetchone()
        if row is not None:
            return row, table
    return None, None


def count_messages(conn: sqlite3.Connection, session_id: str) -> dict[str, int]:
    counts: Counter[str] = Counter()
    if has_table(conn, "session_message"):
        for row in conn.execute(
            "SELECT type, COUNT(*) AS n FROM session_message "
            "WHERE session_id = ? GROUP BY type",
            (session_id,),
        ):
            counts[row["type"]] = row["n"]
    return dict(counts)


def tool_stats(
    conn: sqlite3.Connection, session_id: str, top: int
) -> tuple[Counter[str], list[dict]]:
    """Tool-call histogram + top normalised shell commands.

    Live shape: session_message.data.content[] items of type 'tool' with `name`
    and `state.input.command`. Legacy shape: part.data has `type`/`tool` at the
    top level. Both are handled; live wins when it has tool blocks.
    """
    tools: Counter[str] = Counter()
    commands: Counter[str] = Counter()

    if has_table(conn, "session_message"):
        for row in conn.execute(
            "SELECT data FROM session_message WHERE session_id = ? AND type = 'assistant'",
            (session_id,),
        ):
            try:
                payload = json.loads(row["data"])
            except (TypeError, ValueError):
                continue
            for item in payload.get("content") or []:
                if not isinstance(item, dict) or item.get("type") != "tool":
                    continue
                name = item.get("name") or "unknown"
                tools[name] += 1
                if name in ("shell", "bash"):
                    command = (
                        (item.get("state") or {}).get("input") or {}
                    ).get("command")
                    if isinstance(command, str) and command.strip():
                        commands[normalise_command(command)] += 1

    if tools or not has_table(conn, "part"):
        return tools, _top(commands, top)

    # Legacy fallback (sessions written before 2026-11-02).
    for row in conn.execute(
        "SELECT data FROM part WHERE session_id = ? AND "
        "json_extract(data, '$.type') = 'tool'",
        (session_id,),
    ):
        try:
            payload = json.loads(row["data"])
        except (TypeError, ValueError):
            continue
        name = payload.get("tool") or "unknown"
        tools[name] += 1
        if name in ("shell", "bash"):
            command = (payload.get("state") or {}).get("input", {}).get("command")
            if isinstance(command, str) and command.strip():
                commands[normalise_command(command)] += 1

    return tools, _top(commands, top)


def _top(counter: Counter[str], limit: int) -> list[dict]:
    if limit <= 0:
        return []
    return [
        {"command": command, "count": count}
        for command, count in counter.most_common(limit)
    ]


def build_report(args) -> dict:
    db = Path(args.db).expanduser()
    if not db.exists():
        return {"available": False, "reason": f"database not found: {db}"}

    conn = open_readonly(db)
    try:
        session_id = resolve_session(conn, args.session)
        if not session_id:
            return {"available": False, "reason": "no session row in session_v2/session"}

        row, source = load_session_row(conn, session_id)
        if row is None:
            return {
                "available": False,
                "session": session_id,
                "reason": "session row not flushed yet or unknown id",
            }

        def value(key):
            return row[key] if key in row.keys() else 0

        tools, top_commands = tool_stats(conn, session_id, args.top)
        model = value("model")
        if isinstance(model, str) and model.startswith("{"):
            try:
                model = json.loads(model).get("id", model)
            except ValueError:
                pass

        return {
            "available": True,
            "session": session_id,
            "source": source,
            "agent": value("agent"),
            "model": model,
            "cost": round(float(value("cost") or 0.0), 6),
            "tokens": {
                "input": int(value("tokens_input") or 0),
                "output": int(value("tokens_output") or 0),
                "reasoning": int(value("tokens_reasoning") or 0),
                "cache_read": int(value("tokens_cache_read") or 0),
                "cache_write": int(value("tokens_cache_write") or 0),
            },
            "messages": count_messages(conn, session_id),
            "tools": dict(tools.most_common()),
            "top_commands": top_commands,
        }
    finally:
        conn.close()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="One-shot stats for an opencode session (read-only)."
    )
    parser.add_argument("--session", help="session id (default: $OPENCODE_SESSION_ID or newest)")
    parser.add_argument("--db", default=str(DEFAULT_DB), help=f"opencode.db path (default: {DEFAULT_DB})")
    parser.add_argument("--top", type=int, default=10, help="number of top shell commands (default: 10, 0 disables)")
    parser.add_argument("--pretty", action="store_true", help="indent the JSON output")
    args = parser.parse_args()

    try:
        report = build_report(args)
    except sqlite3.Error as exc:
        report = {"available": False, "reason": f"sqlite error: {exc}"}

    print(json.dumps(report, indent=2 if args.pretty else None, sort_keys=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
