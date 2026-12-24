"""Quickshell/Caelestia IPC discovery and calls."""
from __future__ import annotations

import re
import time

from runtime import Runtime, ToolError

_FUNC_RE = re.compile(r"^\s*function\s+(\w+)\(([^)]*)\)\s*:\s*(.+?)\s*$")
_TARGET_RE = re.compile(r"^\s*target\s+(\S+)\s*$")


def parse_show(text: str) -> dict:
    """Parse `caelestia-shell ipc show` into {target: {fn: {params, ret}}}."""
    targets: dict = {}
    current = None
    for line in text.splitlines():
        m = _TARGET_RE.match(line)
        if m:
            current = m.group(1)
            targets.setdefault(current, {})
            continue
        m = _FUNC_RE.match(line)
        if m and current is not None:
            raw_params = m.group(2).strip()
            params = []
            for part in raw_params.split(","):
                part = part.strip()
                if not part:
                    continue
                if ":" in part:
                    name, ptype = part.split(":", 1)
                    params.append({"name": name.strip(), "type": ptype.strip()})
                else:
                    params.append({"name": part, "type": "string"})
            targets[current][m.group(1)] = {"params": params, "ret": m.group(3).strip()}
    return targets


def _arg_to_str(value, typ: str) -> str:
    if isinstance(value, bool):
        return "true" if value else "false"
    if value is None:
        return ""
    return str(value)


def _parse_result(raw: str, ret: str):
    text = raw.strip()
    if ret == "bool":
        return text.lower() in ("true", "1")
    if ret in ("real", "double", "float"):
        try:
            return float(text)
        except ValueError:
            return raw
    if ret in ("int", "integer"):
        try:
            return int(text)
        except ValueError:
            return raw
    return raw.rstrip("\n")


class IpcClient:
    def __init__(self, rt: Runtime, cache_ttl: float = 5.0):
        self.rt = rt
        self.cache_ttl = cache_ttl
        self._show: dict | None = None
        self._shown_at = 0.0

    def show(self, refresh: bool = False) -> dict:
        if not refresh and self._show is not None and (time.time() - self._shown_at) < self.cache_ttl:
            return self._show
        proc = self.rt.run(self.rt.shell_command("ipc", "show"), timeout=10)
        self._show = parse_show(proc.stdout)
        self._shown_at = time.time()
        return self._show

    def has_target(self, target: str) -> bool:
        try:
            return target in self.show()
        except ToolError:
            return False

    def call(self, target: str, function: str, args=(), *, timeout: int = 10):
        show = self.show()
        if target not in show:
            raise ToolError(
                f"unknown IPC target '{target}' (available: {', '.join(sorted(show)) or 'none'})"
            )
        if function not in show[target]:
            raise ToolError(
                f"unknown IPC function '{target}.{function}' "
                f"(available: {', '.join(sorted(show[target])) or 'none'})"
            )
        sig = show[target][function]
        params = sig["params"]
        args = list(args or [])
        if len(args) != len(params):
            if len(args) > len(params):
                raise ToolError(
                    f"{target}.{function} takes {len(params)} arg(s), got {len(args)}"
                )
            raise ToolError(
                f"{target}.{function} requires {len(params)} arg(s) "
                f"({', '.join(p['name'] for p in params)}), got {len(args)}"
            )
        argv = self.rt.shell_command("ipc", "call", target, function)
        for arg, param in zip(args, params):
            argv.append(_arg_to_str(arg, param["type"]))
        proc = self.rt.run(argv, timeout=timeout)
        return {
            "target": target,
            "function": function,
            "ret": sig["ret"],
            "raw": proc.stdout,
            "value": _parse_result(proc.stdout, sig["ret"]),
        }
