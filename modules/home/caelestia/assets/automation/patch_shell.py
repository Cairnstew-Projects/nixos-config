#!/usr/bin/env python3
"""Install Automation.qml and patch a Caelestia shell tree (idempotent, fails loudly)."""
from __future__ import annotations

import re
import shutil
import sys
from pathlib import Path

IMPORT_LINE = 'import "modules/automation"'
TAB_IMPORT = "import qs.modules.automation"
LOAD_LINE = "    QtObject { Component.onCompleted: Automation.init() }"


def die(msg: str) -> int:
    print(f"automation patch: {msg}", file=sys.stderr)
    return 1


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: patch_shell.py <caelestia-shell-share-dir>", file=sys.stderr)
        return 2
    share = Path(argv[1])
    if not (share / "modules").is_dir():
        return die(f"not a Caelestia shell tree: {share}")

    src = Path(__file__).resolve().parent / "Automation.qml"
    if not src.is_file():
        return die(f"missing {src}")
    auto_dir = share / "modules" / "automation"
    auto_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, auto_dir / "Automation.qml")

    shell = share / "shell.qml"
    if not shell.is_file():
        return die(f"missing {shell}")
    text = shell.read_text(encoding="utf-8")
    if IMPORT_LINE not in text:
        anchor = 'import "modules"\n'
        if anchor not in text:
            return die(f"'import \"modules\"' anchor missing in {shell}")
        text = text.replace(anchor, anchor + IMPORT_LINE + "\n", 1)
    if "Automation.init()" not in text:
        anchor = "ShellRoot {\n    id: root\n"
        if anchor in text:
            text = text.replace(anchor, anchor + "\n" + LOAD_LINE + "\n", 1)
        else:
            anchor = "ShellRoot {\n"
            if anchor not in text:
                return die(f"ShellRoot anchor missing in {shell}")
            text = text.replace(anchor, anchor + LOAD_LINE + "\n", 1)
    shell.write_text(text, encoding="utf-8")

    tabs = share / "modules" / "dashboard" / "Tabs.qml"
    if not tabs.is_file():
        return die(f"missing {tabs}")
    ttext = tabs.read_text(encoding="utf-8")
    if TAB_IMPORT not in ttext:
        anchor = "import qs.services\n"
        if anchor not in ttext:
            return die(f"'import qs.services' anchor missing in {tabs}")
        ttext = ttext.replace(anchor, anchor + TAB_IMPORT + "\n", 1)
    if "Automation.registerTab(" not in ttext:
        pattern = re.compile(
            r"(\n)([ \t]*)delegate: Tab \{\n([ \t]*)required property var modelData\n"
        )
        m = pattern.search(ttext)
        if not m:
            return die(f"delegate: Tab anchor missing in {tabs}")
        indent = m.group(3)
        line = f"{indent}Component.onCompleted: Automation.registerTab(modelData.text)\n"
        ttext = ttext[: m.end()] + line + ttext[m.end() :]
    tabs.write_text(ttext, encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
