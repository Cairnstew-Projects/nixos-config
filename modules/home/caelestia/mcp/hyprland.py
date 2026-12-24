"""Hyprland compositor queries via hyprctl."""
from __future__ import annotations

import json

from runtime import Runtime, ToolError


class Hyprland:
    def __init__(self, rt: Runtime):
        self.rt = rt

    def _json(self, args, timeout: int = 10):
        proc = self.rt.run([self.rt.hyprctl_bin, *args], timeout=timeout)
        try:
            return json.loads(proc.stdout)
        except json.JSONDecodeError as exc:
            raise ToolError(f"hyprctl {' '.join(args)} returned non-JSON: {exc}") from None

    def monitors(self) -> list:
        raw = self._json(["monitors", "-j"])
        if not isinstance(raw, list):
            return []
        return [
            {
                "id": m.get("id"),
                "name": m.get("name"),
                "description": m.get("description"),
                "width": m.get("width"),
                "height": m.get("height"),
                "x": m.get("x"),
                "y": m.get("y"),
                "scale": m.get("scale"),
                "focused": m.get("focused"),
                "activeWorkspace": (m.get("activeWorkspace") or {}).get("id"),
                "specialWorkspace": (m.get("specialWorkspace") or {}).get("name"),
            }
            for m in raw
        ]

    def activewindow(self) -> dict:
        raw = self._json(["activewindow", "-j"])
        if not isinstance(raw, dict):
            return {}
        return {
            "address": raw.get("address"),
            "class": raw.get("class"),
            "initialClass": raw.get("initialClass"),
            "title": raw.get("title"),
            "workspace": (raw.get("workspace") or {}).get("id"),
            "monitor": raw.get("monitor"),
            "size": raw.get("size"),
            "fullscreen": raw.get("fullscreen"),
            "floating": raw.get("floating"),
            "pid": raw.get("pid"),
        }

    def workspaces(self) -> list:
        raw = self._json(["workspaces", "-j"])
        if not isinstance(raw, list):
            return []
        return [
            {
                "id": w.get("id"),
                "name": w.get("name"),
                "monitor": w.get("monitor"),
                "windows": w.get("windows"),
                "lastwindow": w.get("lastwindow"),
                "lastwindowtitle": w.get("lastwindowtitle"),
            }
            for w in raw
        ]

    def clients(self) -> list:
        raw = self._json(["clients", "-j"])
        if not isinstance(raw, list):
            return []
        return [
            {
                "address": c.get("address"),
                "class": c.get("class"),
                "title": c.get("title"),
                "workspace": (c.get("workspace") or {}).get("id"),
                "monitor": c.get("monitor"),
                "at": c.get("at"),
                "size": c.get("size"),
                "floating": c.get("floating"),
                "focusHistoryID": c.get("focusHistoryID"),
            }
            for c in raw
        ]

    def cursorpos(self) -> tuple[int, int]:
        proc = self.rt.run([self.rt.hyprctl_bin, "cursorpos"], timeout=5)
        text = proc.stdout.strip()
        try:
            x, y = text.split(",")
            return int(float(x)), int(float(y))
        except ValueError as exc:
            raise ToolError(f"unexpected cursorpos output: {text!r}") from exc

    def state(self, section: str = "summary") -> dict:
        if section == "monitors":
            return {"monitors": self.monitors()}
        if section == "workspaces":
            return {"workspaces": self.workspaces()}
        if section == "clients":
            return {"clients": self.clients()}
        if section == "activewindow":
            return {"activewindow": self.activewindow()}
        if section == "summary":
            return {
                "cursor": self.cursorpos(),
                "activewindow": self.activewindow(),
                "workspaces": self.workspaces(),
                "monitors": self.monitors(),
                "client_count": len(self.clients()),
            }
        raise ToolError("section must be one of: summary, monitors, workspaces, clients, activewindow")

    def dispatch(self, *args, timeout: int = 10) -> dict:
        self.rt.gate("allowHyprDispatch")
        proc = self.rt.run([self.rt.hyprctl_bin, "dispatch", *args], timeout=timeout)
        return {"ok": proc.stdout.strip() == "ok", "output": proc.stdout.strip(), "argv": list(args)}
