"""Client for the optional Automation.qml IPC target (deeper UI/service control)."""
from __future__ import annotations

import json
import time
from typing import Any

from ipc import IpcClient
from runtime import Runtime, ToolError

_UNAVAILABLE = (
    "automation IPC target unavailable: enable my.programs.caelestia.mcp.automation.enable "
    "and rebuild, then restart caelestia.service (see modules/home/caelestia/assets/automation/)."
)


class Automation:
    def __init__(self, rt: Runtime, ipc: IpcClient):
        self.rt = rt
        self.ipc = ipc

    def available(self) -> bool:
        return self.ipc.has_target("automation")

    def _call(self, fn: str, args=(), *, timeout: int = 15) -> Any:
        if not self.available():
            raise ToolError(_UNAVAILABLE)
        res = self.ipc.call("automation", fn, args, timeout=timeout)
        raw = res["raw"].strip()
        if not raw:
            return {"ok": True}
        try:
            return json.loads(raw)
        except json.JSONDecodeError:
            return {"raw": raw}

    def ui_state(self) -> dict:
        return self._call("uiState")

    def tabs(self) -> Any:
        return self._call("tabs")

    def select_tab(self, target: str) -> Any:
        return self._call("selectTab", [target])

    def set_drawer(self, drawer: str, open: bool) -> Any:
        return self._call("setDrawer", [drawer, bool(open)])

    def open_dashboard(self, tab: str | None = None) -> dict:
        opened = self.set_drawer("dashboard", True)
        selected = None
        if tab:
            # Tabs.qml is behind the dashboard's lazy Loader, so the tab list
            # is only populated after the drawer opens.
            deadline = time.time() + 2.0
            while True:
                selected = self.select_tab(tab)
                if isinstance(selected, dict) and selected.get("ok"):
                    break
                if time.time() >= deadline:
                    break
                time.sleep(0.05)
        return {"tab": selected, "drawer": opened, "state": self.ui_state()}

    def plugins(self) -> Any:
        return self._call("plugins")

    def plugin_state(self, plugin_id: str) -> Any:
        return self._call("pluginState", [plugin_id])

    def plugin_action(self, plugin_id: str, action: str, args: Any = None) -> Any:
        args_json = json.dumps(args if args is not None else {})
        return self._call("pluginAction", [plugin_id, action, args_json])

    def controls(self) -> Any:
        return self._call("controls")

    def invoke_control(self, control_id: str) -> Any:
        return self._call("invokeControl", [control_id])

    def services(self) -> Any:
        return self._call("services")

    def service_action(self, domain: str, action: str, args: Any = None) -> Any:
        args_json = json.dumps(args if args is not None else {})
        return self._call("serviceAction", [domain, action, args_json])
