#!/usr/bin/env python3
"""gotcha.py — bounded search over GOTCHAS.md.

GOTCHAS.md is 620 KB / ~455 entries in one flat file, so reading it whole costs
~150 k tokens. This prints only matching entries, with the title, the first
`--lines` body lines, and the line range for a full read. Entries start at a
line beginning with `**` and run to the next one.

Usage:
    tools/gotcha.py <regex> [--lines N] [--max N] [--json]
    tools/gotcha.py --list [--max N]
    tools/gotcha.py --count

Examples:
    tools/gotcha.py hyprland
    tools/gotcha.py 'nix fmt' --lines 5
    tools/gotcha.py --list | head
"""

import argparse
import json
import re
import sys
from pathlib import Path

DEFAULT_FILE = Path(__file__).resolve().parent.parent / "GOTCHAS.md"


def parse_entries(lines: list[str]) -> list[dict]:
    entries = []
    current = None
    for index, line in enumerate(lines):
        if line.startswith("**"):
            if current is not None:
                entries.append(current)
            current = {"line": index + 1, "title": line.strip(), "body": []}
        elif current is not None:
            current["body"].append(line)
    if current is not None:
        entries.append(current)

    for entry in entries:
        body = entry["body"]
        while body and (not body[-1].strip() or body[-1].strip() == "---"):
            body.pop()
        entry["end"] = entry["line"] + len(body)
        entry["text"] = entry["title"] + "\n" + "\n".join(body)
    return entries


def main() -> int:
    parser = argparse.ArgumentParser(description="Bounded search over GOTCHAS.md.")
    parser.add_argument("pattern", nargs="?", help="case-insensitive Python regex")
    parser.add_argument("--file", default=str(DEFAULT_FILE), help=f"file to search (default: {DEFAULT_FILE})")
    parser.add_argument("--lines", type=int, default=12, help="body lines to show per match (default: 12)")
    parser.add_argument("--chars", type=int, default=400, help="truncate each printed line (default: 400; 0 = no cap)")
    parser.add_argument("--max", type=int, default=8, help="max matching entries (default: 8)")
    parser.add_argument("--list", action="store_true", help="list entry titles instead of searching")
    parser.add_argument("--count", action="store_true", help="print the entry count")
    parser.add_argument("--json", action="store_true", help="emit matches as JSON")
    args = parser.parse_args()
    if args.lines < 0 or args.chars < 0 or args.max < 0:
        parser.error("--lines, --chars, and --max must be non-negative")

    path = Path(args.file)
    if not path.is_file():
        print(f"gotcha: file not found: {path}", file=sys.stderr)
        return 1
    lines = path.read_text(errors="replace").splitlines()
    entries = parse_entries(lines)

    if args.count:
        print(len(entries))
        return 0

    if args.list:
        for entry in entries[: args.max] if args.max > 0 else entries:
            print(f"{entry['line']:5d}  {entry['title']}")
        if args.max > 0 and len(entries) > args.max:
            print(f"... {len(entries) - args.max} more (raise --max)")
        return 0

    if not args.pattern:
        parser.error("a pattern is required unless --list/--count is used")

    try:
        regex = re.compile(args.pattern, re.IGNORECASE)
    except re.error as exc:
        print(f"gotcha: bad regex: {exc}", file=sys.stderr)
        return 2

    matches = [entry for entry in entries if regex.search(entry["text"])]

    if args.json:
        print(json.dumps(
            [
                {
                    "line": entry["line"],
                    "end": entry["end"],
                    "title": entry["title"],
                    "body": entry["body"][: args.lines],
                }
                for entry in matches[: args.max]
            ],
            indent=2,
        ))
        return 0

    if not matches:
        print(f"gotcha: no entry matches {args.pattern!r}")
        return 0

    shown = matches[: args.max]
    for entry in shown:
        body = entry["body"]
        print(f"\n{entry['title']}  [line {entry['line']}-{entry['end']}]")
        for line in body[: args.lines]:
            if args.chars > 0 and len(line) > args.chars:
                print(line[: args.chars] + f" … (+{len(line) - args.chars} chars)")
            else:
                print(line)
        if len(body) > args.lines:
            print(f"  … {len(body) - args.lines} more line(s); read lines {entry['line']}-{entry['end']}")
    if len(matches) > len(shown):
        print(f"\n{len(matches) - len(shown)} more match(es); raise --max or narrow the pattern")
    print(f"\n{len(shown)}/{len(matches)} shown, {len(entries)} entries total")
    return 0


if __name__ == "__main__":
    sys.exit(main())
