"""Live UI observation and input helpers (grim, wlrctl, wtype, journalctl)."""
from __future__ import annotations

import os
import re
import struct
import time
from pathlib import Path

from automation import Automation
from hyprland import Hyprland
from ipc import IpcClient
from runtime import Runtime, ToolError

QML_ERROR_RE = re.compile(
    r"TypeError|ReferenceError|SyntaxError|RangeError|Unable to assign|Cannot assign|"
    r"is not a type|Binding loop|Cannot create|No such file|Type .* unavailable|"
    r"Failed to load|Non-existent property|Cannot read property|is not defined",
    re.IGNORECASE,
)


def _png_size(path: Path) -> tuple[int, int] | None:
    try:
        with open(path, "rb") as fh:
            head = fh.read(24)
        if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
            return None
        w, h = struct.unpack(">II", head[16:24])
        return int(w), int(h)
    except OSError:
        return None


class UiOps:
    def __init__(self, rt: Runtime, ipc: IpcClient, hypr: Hyprland, automation: Automation):
        self.rt = rt
        self.ipc = ipc
        self.hypr = hypr
        self.automation = automation
        Path(rt.shots_dir).mkdir(parents=True, exist_ok=True)

    # ── screenshots ─────────────────────────────────────────────────────────
    def screenshot(
        self,
        *,
        monitor: str | None = None,
        region: dict | None = None,
        label: str = "shot",
        delay: float = 0.0,
        max_width: int | None = None,
    ) -> dict:
        if delay and delay > 0:
            time.sleep(min(delay, 30))
        safe = re.sub(r"[^A-Za-z0-9_-]+", "-", label).strip("-") or "shot"
        stamp = time.strftime("%Y%m%d-%H%M%S")
        path = Path(self.rt.shots_dir) / f"{stamp}-{safe}-{os.getpid()}.png"
        argv = [self.rt.grim_bin]
        if region:
            x = int(region.get("x", 0))
            y = int(region.get("y", 0))
            w = int(region.get("width") or region.get("w") or 0)
            h = int(region.get("height") or region.get("h") or 0)
            if w <= 0 or h <= 0:
                raise ToolError("region needs positive width and height")
            argv += ["-g", f"{x},{y} {w}x{h}"]
        elif monitor:
            argv += ["-o", monitor]
        argv.append(str(path))
        self.rt.run(argv, timeout=30)
        if not path.exists() or path.stat().st_size == 0:
            raise ToolError(f"grim produced no image at {path}")
        size = _png_size(path)
        if max_width and size and size[0] > max_width:
            # Keep original; hint only (no image resize dependency bundled).
            pass
        return {
            "path": str(path),
            "bytes": path.stat().st_size,
            "width": size[0] if size else None,
            "height": size[1] if size else None,
            "monitor": monitor,
            "region": region,
            "__images__": [str(path)],
        }

    # ── pointer / keyboard input (real session; gated) ──────────────────────
    def _monitor_offset(self, monitor: str | None) -> tuple[int, int]:
        if not monitor:
            return 0, 0
        for m in self.hypr.monitors():
            if m["name"] == monitor:
                return int(m.get("x") or 0), int(m.get("y") or 0)
        raise ToolError(f"unknown monitor '{monitor}'")

    def _pointer_move(self, tx: int, ty: int, timeout: float = 8.0) -> None:
        deadline = time.time() + timeout
        while time.time() < deadline:
            x, y = self.hypr.cursorpos()
            dx, dy = tx - x, ty - y
            if abs(dx) <= 1 and abs(dy) <= 1:
                return
            sx = max(-60, min(60, dx))
            sy = max(-60, min(60, dy))
            self.rt.run([self.rt.wlrctl_bin, "pointer", "move", str(sx), str(sy)], timeout=5)
            time.sleep(0.01)
        raise ToolError(f"could not move pointer to {tx},{ty} (at {self.hypr.cursorpos()})")

    def click(
        self,
        *,
        x: int | None = None,
        y: int | None = None,
        monitor: str | None = None,
        button: str = "left",
        double: bool = False,
        move_only: bool = False,
    ) -> dict:
        self.rt.gate("allowInput")
        if x is None or y is None:
            if move_only:
                cx, cy = self.hypr.cursorpos()
                return {"x": cx, "y": cy}
            raise ToolError("x and y are required")
        ox, oy = self._monitor_offset(monitor)
        tx, ty = int(ox + x), int(oy + y)
        self._pointer_move(tx, ty)
        if not move_only:
            self.rt.run([self.rt.wlrctl_bin, "pointer", "click", button], timeout=5)
            if double:
                time.sleep(0.08)
                self.rt.run([self.rt.wlrctl_bin, "pointer", "click", button], timeout=5)
        cx, cy = self.hypr.cursorpos()
        return {"x": cx, "y": cy, "target": [tx, ty], "button": button, "double": double, "move_only": move_only}

    def type_text(self, *, text: str | None = None, key: str | None = None) -> dict:
        self.rt.gate("allowInput")
        argv = [self.rt.wtype_bin]
        if text is not None:
            argv += ["--", text]
        elif key:
            argv += ["-k", key]
        else:
            raise ToolError("type_text needs text or key")
        self.rt.run(argv, timeout=15)
        return {"ok": True, "mode": "text" if text is not None else "key", "value": text if text is not None else key}

    # ── logs / service ──────────────────────────────────────────────────────
    def logs(
        self,
        *,
        lines: int = 120,
        since: str | None = None,
        filter: str = "errors",
        unit: str = "caelestia.service",
        contains: str | None = None,
    ) -> dict:
        argv = [self.rt.journalctl_bin, "--user", "-u", unit, "--no-pager", "-n", str(int(lines))]
        if since:
            argv += ["--since", since]
        proc = self.rt.run(argv, timeout=20, check=False)
        out = proc.stdout.splitlines()
        if filter == "errors":
            matched = [line for line in out if QML_ERROR_RE.search(line)]
        elif filter in ("all", "raw"):
            matched = out
        else:
            raise ToolError("filter must be 'errors' or 'all'")
        if contains:
            try:
                rx = re.compile(contains)
            except re.error as exc:
                raise ToolError(f"invalid contains regex: {exc}") from exc
            matched = [line for line in matched if rx.search(line)]
        return {
            "unit": unit,
            "total_lines": len(out),
            "filter": filter,
            "count": len(matched),
            "matches": matched[-int(lines):],
            "returncode": proc.returncode,
        }

    def restart_service(
        self, *, unit: str = "caelestia.service", timeout: float = 25.0, wait_ipc: bool = True
    ) -> dict:
        self.rt.gate("allowServiceRestart")
        started = time.time()
        self.rt.run([self.rt.systemctl_bin, "--user", "restart", unit], timeout=30)
        deadline = time.time() + float(timeout)
        active = False
        ipc_ok = None
        while time.time() < deadline:
            proc = self.rt.run(
                [self.rt.systemctl_bin, "--user", "is-active", unit], timeout=5, check=False
            )
            active = proc.stdout.strip() == "active"
            if active:
                if not wait_ipc or unit != "caelestia.service":
                    break
                try:
                    self.ipc.show(refresh=True)
                    self.ipc.call("drawers", "list", ())
                    ipc_ok = True
                    break
                except ToolError:
                    ipc_ok = False
            time.sleep(0.5)
        errors = []
        if unit == "caelestia.service":
            try:
                errors = self.logs(lines=80, since=f"{int(time.time() - started) + 2} seconds ago")["matches"]
            except ToolError:
                pass
        return {
            "unit": unit,
            "active": active,
            "ipc_ok": ipc_ok,
            "elapsed_s": round(time.time() - started, 2),
            "errors": errors,
        }

    # ── wait / snapshot ─────────────────────────────────────────────────────
    @staticmethod
    def _matches(expect, actual) -> bool:
        if expect is None:
            return bool(actual)
        if isinstance(expect, bool):
            if isinstance(actual, bool):
                return actual == expect
            return str(actual).strip().lower() in (("true", "1") if expect else ("false", "0", ""))
        if isinstance(expect, (int, float)):
            try:
                return float(actual) == float(expect)
            except (TypeError, ValueError):
                return False
        return str(actual).strip() == str(expect)

    @staticmethod
    def _dig(obj, dotted: str):
        cur = obj
        for part in (dotted or "").split("."):
            if not part:
                continue
            if isinstance(cur, dict) and part in cur:
                cur = cur[part]
            elif isinstance(cur, list):
                try:
                    cur = cur[int(part)]
                except (ValueError, IndexError):
                    return None
            else:
                return None
        return cur

    def wait_for(self, *, kind: str, timeout: float = 10.0, interval: float = 0.25, **kw) -> dict:
        deadline = time.time() + float(timeout)
        attempts = 0
        last = None
        while True:
            attempts += 1
            matched = False
            try:
                if kind == "ipc":
                    res = self.ipc.call(kw["target"], kw["function"], kw.get("args") or [])
                    last = res["value"]
                    matched = self._matches(kw.get("expect"), last)
                elif kind == "plugin":
                    st = self.automation.plugin_state(kw["plugin"])
                    if isinstance(st, dict) and st.get("ok") is False:
                        last = st
                        matched = False
                    else:
                        state = (
                            st.get("state")
                            if isinstance(st, dict) and "state" in st
                            else st
                        )
                        last = self._dig(state, kw.get("key", ""))
                        matched = self._matches(kw.get("expect"), last)
                elif kind == "file":
                    p = Path(kw["path"])
                    info = {"exists": p.exists()}
                    if info["exists"]:
                        stt = p.stat()
                        info.update(size=stt.st_size, mtime=stt.st_mtime)
                    last = info
                    if kw.get("mtime_gt") is not None:
                        matched = info.get("mtime", 0) > float(kw["mtime_gt"])
                    elif kw.get("size_gt") is not None:
                        matched = info.get("size", 0) > int(kw["size_gt"])
                    else:
                        matched = info["exists"] == bool(kw.get("exists", True))
                elif kind == "log":
                    lg = self.logs(
                        lines=kw.get("lines", 200),
                        since=kw.get("since"),
                        filter=kw.get("filter", "all"),
                        contains=kw.get("contains"),
                    )
                    last = lg["matches"][-5:]
                    matched = bool(lg["matches"])
                else:
                    raise ToolError("kind must be one of: ipc, plugin, file, log")
            except ToolError as exc:
                last = f"error: {exc}"
            if matched or time.time() >= deadline:
                return {
                    "matched": matched,
                    "kind": kind,
                    "attempts": attempts,
                    "last": last,
                    "elapsed_s": round(float(timeout) - max(0.0, deadline - time.time()), 2),
                }
            time.sleep(interval)

    def snapshot(
        self,
        *,
        tab: str | None = None,
        open_dashboard: bool = False,
        screenshot: bool = True,
        lines: int = 120,
        timeout: float = 1.5,
        label: str = "snapshot",
        monitor: str | None = None,
        region: dict | None = None,
        include_plugins: bool = True,
    ) -> dict:
        since = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(time.time() - 1))
        auto_available = self.automation.available()
        state: dict = {"available": False}
        plugins: dict = {"available": False}
        if auto_available:
            if tab or open_dashboard:
                try:
                    state = {"available": True, **self.automation.open_dashboard(tab)}
                except ToolError as exc:
                    state = {"available": True, "error": str(exc)}
            else:
                try:
                    state = {"available": True, **self.automation.ui_state()}
                except ToolError as exc:
                    state = {"available": True, "error": str(exc)}
            if include_plugins:
                try:
                    plugins = self.automation.plugins()
                except ToolError as exc:
                    plugins = {"error": str(exc)}
        if timeout > 0:
            time.sleep(min(float(timeout), 10.0))
        shot = None
        if screenshot:
            shot = self.screenshot(label=label, monitor=monitor, region=region)
        err = self.logs(lines=lines, since=since, filter="errors")
        out: dict = {
            "automation_available": auto_available,
            "ui_state": state,
            "plugins": plugins,
            "errors": err["matches"],
            "error_count": err["count"],
            "screenshot": {k: v for k, v in shot.items() if k != "__images__"} if shot else None,
            "captured_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        }
        if shot:
            out["__images__"] = list(shot["__images__"])
        return out
