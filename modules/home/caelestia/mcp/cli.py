"""Thin wrappers over the `caelestia` CLI (scheme, wallpaper preview, etc.)."""
from __future__ import annotations

import json

from runtime import Runtime, ToolError


class CaelestiaCli:
    def __init__(self, rt: Runtime):
        self.rt = rt

    def run(self, *args, timeout: int = 30, check: bool = True):
        return self.rt.run([self.rt.cli_bin, *args], timeout=timeout, check=check)

    # ── scheme ──────────────────────────────────────────────────────────────
    def scheme_list(self, kind: str = "names") -> list[str]:
        flag = {
            "names": "-n",
            "flavours": "-f",
            "modes": "-m",
            "variants": "-v",
        }.get(kind)
        if flag is None:
            raise ToolError("kind must be one of: names, flavours, modes, variants")
        proc = self.run("scheme", "list", flag)
        return [line.strip() for line in proc.stdout.splitlines() if line.strip()]

    def scheme_get(self, prop: str = "all") -> dict:
        flags = {
            "name": ["-n"],
            "flavour": ["-f"],
            "mode": ["-m"],
            "variant": ["-v"],
            "all": ["-n", "-f", "-m", "-v"],
        }.get(prop)
        if flags is None:
            raise ToolError("prop must be one of: name, flavour, mode, variant, all")
        proc = self.run("scheme", "get", *flags)
        lines = proc.stdout.splitlines()
        if prop != "all":
            return {prop: lines[0].strip() if lines else ""}
        keys = ["name", "flavour", "mode", "variant"]
        return {k: (lines[i].strip() if i < len(lines) else "") for i, k in enumerate(keys)}

    def scheme_set(
        self,
        *,
        name: str | None = None,
        flavour: str | None = None,
        mode: str | None = None,
        variant: str | None = None,
        random: bool = False,
        timeout: int = 90,
    ) -> dict:
        args = ["scheme", "set"]
        if random:
            args.append("--random")
        if name:
            args += ["--name", name]
        if flavour:
            args += ["--flavour", flavour]
        if mode:
            args += ["--mode", mode]
        if variant:
            args += ["--variant", variant]
        if len(args) == 2:
            raise ToolError("scheme_set needs one of: name, flavour, mode, variant, random")
        self.run(*args, timeout=timeout)
        return {"ok": True, "requested": {
            "name": name, "flavour": flavour, "mode": mode, "variant": variant, "random": random
        }}

    # ── wallpaper preview ───────────────────────────────────────────────────
    def wallpaper_preview(self, path: str, no_smart: bool = False) -> dict:
        args = ["wallpaper", "-p", path]
        if no_smart:
            args.append("--no-smart")
        proc = self.run(*args, timeout=60)
        try:
            return json.loads(proc.stdout)
        except json.JSONDecodeError:
            return {"raw": proc.stdout.strip()[:2000]}

    # ── misc CLI subcommands (interactive; documented surface only) ─────────
    def screenshot(self, region: str | None = None, freeze: bool = False) -> dict:
        args = ["screenshot"]
        if region is not None:
            args += ["--region", region]
        if freeze:
            args.append("--freeze")
        self.run(*args, timeout=30)
        return {"ok": True, "argv": ["caelestia", *args]}

    def record(self, *, region: str | None = None, sound: bool = False, pause: bool = False) -> dict:
        args = ["record"]
        if region is not None:
            args += ["--region", region]
        if sound:
            args.append("--sound")
        if pause:
            args.append("--pause")
        self.run(*args, timeout=30)
        return {"ok": True, "argv": ["caelestia", *args]}
