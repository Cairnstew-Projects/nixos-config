#!/usr/bin/env python3
"""Caelestia MCP server: shell control, live UI observation/verification and dev overlay.

Stdlib-only stdio JSON-RPC server (same transport pattern as
modules/home/goals/mcp_server.py). Run with:
  python3 server.py --shell ... --cli ... --config-dir ... --state-dir ...
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import socket
import sys
import time
import traceback
from dataclasses import dataclass
from pathlib import Path

from automation import Automation
from cli import CaelestiaCli
from dev import DevManager
from hyprland import Hyprland
from ipc import IpcClient
from runtime import Runtime, ToolError
from spotify import Spotify
from state import CaelestiaState
from ui import UiOps


@dataclass
class Context:
    rt: Runtime
    ipc: IpcClient
    cli: CaelestiaCli
    state: CaelestiaState
    hypr: Hyprland
    auto: Automation
    ui: UiOps
    spotify: Spotify
    dev: DevManager


def build_context(argv: list[str]) -> Context:
    p = argparse.ArgumentParser(description="Caelestia MCP server")
    p.add_argument("--shell", required=True)
    p.add_argument("--cli", required=True)
    p.add_argument("--hyprctl", required=True)
    p.add_argument("--grim", required=True)
    p.add_argument("--wlrctl", required=True)
    p.add_argument("--wtype", required=True)
    p.add_argument("--quickshell", required=True)
    p.add_argument("--systemctl", required=True)
    p.add_argument("--journalctl", required=True)
    p.add_argument("--python", required=True)
    p.add_argument("--spotify-ui", required=True)
    p.add_argument("--spotify-repo", required=True)
    p.add_argument("--config-dir", required=True)
    p.add_argument("--state-dir", required=True)
    p.add_argument("--cache-dir", required=True)
    p.add_argument("--gate", action="append", default=[], help="enabled gate name")
    args = p.parse_args(argv)

    gates = {name: True for name in args.gate}
    rt = Runtime(
        shell_bin=args.shell,
        cli_bin=args.cli,
        hyprctl_bin=args.hyprctl,
        grim_bin=args.grim,
        wlrctl_bin=args.wlrctl,
        wtype_bin=args.wtype,
        quickshell_bin=args.quickshell,
        systemctl_bin=args.systemctl,
        journalctl_bin=args.journalctl,
        python_bin=args.python,
        spotify_ui_bin=args.spotify_ui,
        spotify_repo=args.spotify_repo,
        config_dir=args.config_dir,
        state_dir=args.state_dir,
        cache_dir=args.cache_dir,
        gates=gates,
    )
    ipc = IpcClient(rt)
    hypr = Hyprland(rt)
    auto = Automation(rt, ipc)
    return Context(
        rt=rt,
        ipc=ipc,
        cli=CaelestiaCli(rt),
        state=CaelestiaState(rt),
        hypr=hypr,
        auto=auto,
        ui=UiOps(rt, ipc, hypr, auto),
        spotify=Spotify(rt),
        dev=DevManager(rt),
    )


def _tool(name, description, properties=None, required=None, read_only=False, destructive=False):
    spec = {
        "name": name,
        "description": description,
        "inputSchema": {"type": "object", "properties": properties or {}},
    }
    if required:
        spec["inputSchema"]["required"] = list(required)
    ann = {}
    if read_only:
        ann["readOnlyHint"] = True
    if destructive:
        ann["destructiveHint"] = True
    if ann:
        spec["annotations"] = ann
    return spec


_STR = {"type": "string"}
_BOOL = {"type": "boolean"}
_NUM = {"type": "number"}
_INT = {"type": "integer"}

TOOLS = [
    _tool("caelestia_status", "Service, shell instances, IPC targets, versions, config/state dirs and gate summary.", read_only=True),
    _tool("caelestia_diagnostics", "Combined snapshot: status + recent QML errors + config summary + state + hypr summary.", read_only=True),
    _tool("caelestia_ipc_list", "List Caelestia shell IPC targets, functions and signatures.", read_only=True),
    _tool(
        "caelestia_ipc_call",
        "Call a Caelestia shell IPC function (validates target/function/args against `ipc show`).",
        {"target": _STR, "function": _STR, "args": {"type": "array", "items": {}}},
        ["target", "function"],
    ),
    _tool(
        "shell_logs",
        "Tail journal logs for the caelestia service, with QML error filtering.",
        {"lines": {"type": "integer", "default": 120}, "since": _STR, "filter": {"type": "string", "enum": ["errors", "all"], "default": "errors"}, "unit": _STR, "contains": _STR},
        read_only=True,
    ),
    _tool(
        "shell_restart",
        "Restart the caelestia systemd user service and wait until it is active + IPC responds. Gated by allowServiceRestart.",
        {"unit": {"type": "string", "default": "caelestia.service"}, "timeout": {"type": "number", "default": 25}, "wait_ipc": _BOOL},
        destructive=True,
    ),
    _tool(
        "caelestia_config_read",
        "Read a generated Caelestia config JSON (shell.json/config.json/cli.json) or a JSON pointer inside it. Read-only store symlink.",
        {"file": {"type": "string", "enum": ["shell", "config", "cli"], "default": "shell"}, "pointer": _STR},
        read_only=True,
    ),
    _tool("caelestia_config_list", "Summarise generated config JSON keys and their store targets.", read_only=True),
    _tool(
        "caelestia_config_explain",
        "Map a shell/config/cli JSON key path to candidate Nix options in my.programs.caelestia.*.",
        {"path": _STR},
        ["path"],
        read_only=True,
    ),
    _tool(
        "caelestia_state",
        "Read runtime state: scheme/palette, wallpaper, theme/templates, notifications or launcher app db.",
        {"section": {"type": "string", "enum": ["all", "scheme", "wallpaper", "theme", "notifications", "apps"], "default": "all"}},
        read_only=True,
    ),
    _tool("ui_monitors", "Hyprland monitor list with geometry/focus (basis for click coordinates).", read_only=True),
    _tool(
        "ui_screenshot",
        "Capture a screenshot via grim (full/monitor/region) without moving the pointer; returns saved path + inline image.",
        {"monitor": _STR, "region": {"type": "object", "properties": {"x": _INT, "y": _INT, "width": _INT, "height": _INT}}, "label": _STR, "delay": _NUM},
        read_only=True,
    ),
    _tool(
        "ui_click",
        "Move pointer and click via wlrctl (absolute or monitor-relative coords). Gate: allowInput. Prefer pointer-free Automation calls when possible.",
        {"x": _NUM, "y": _NUM, "monitor": _STR, "button": {"type": "string", "enum": ["left", "right", "middle"], "default": "left"}, "double": _BOOL, "move_only": _BOOL},
        destructive=True,
    ),
    _tool(
        "ui_type",
        "Type text or press a key via wtype. Gate: allowInput.",
        {"text": _STR, "key": _STR},
        destructive=True,
    ),
    _tool(
        "ui_wait_for",
        "Poll until a condition matches: ipc value, plugin state path, file state, or new journal line.",
        {"kind": {"type": "string", "enum": ["ipc", "plugin", "file", "log"]}, "timeout": {"type": "number", "default": 10}, "interval": {"type": "number", "default": 0.25}, "target": _STR, "function": _STR, "args": {"type": "array", "items": {}}, "expect": {}, "plugin": _STR, "key": _STR, "path": _STR, "exists": _BOOL, "mtime_gt": _NUM, "size_gt": _INT, "lines": _INT, "since": _STR, "filter": _STR, "contains": _STR},
        ["kind"],
        read_only=True,
    ),
    _tool(
        "ui_snapshot",
        "Composite live verification pass: optionally open dashboard/tab, wait, screenshot, collect automation/plugin state and QML errors since start. Returns JSON + inline image.",
        {"tab": _STR, "open_dashboard": _BOOL, "screenshot": _BOOL, "lines": _INT, "timeout": _NUM, "label": _STR, "monitor": _STR, "region": {"type": "object"}, "include_plugins": _BOOL},
        read_only=True,
    ),
    _tool("dashboard_tabs", "List live dashboard tabs (requires Automation.qml IPC target).", read_only=True),
    _tool("dashboard_open", "Open the dashboard, optionally selecting a tab by name (e.g. 'spotify'). Requires Automation.qml.", {"tab": _STR}),
    _tool("dashboard_select_tab", "Select a dashboard tab by name or index. Requires Automation.qml.", {"tab": _STR}, ["tab"]),
    _tool("automation_ui_state", "Per-screen drawer booleans + dashboardTab via Automation.qml.", read_only=True),
    _tool("automation_services", "Rich shell service snapshot (audio/network/vpn/bluetooth/players/weather/screens) via Automation.qml.", read_only=True),
    _tool("ui_plugins_list", "List custom-UI plugins registered with Automation.register(id, {state, actions}).", read_only=True),
    _tool("ui_plugin_state", "Read a custom-UI plugin's state JSON (e.g. spotify tab backend state).", {"plugin": _STR}, ["plugin"], read_only=True),
    _tool("ui_plugin_action", "Invoke a registered custom-UI plugin action.", {"plugin": _STR, "action": _STR, "args": {"type": "object"}}, ["plugin", "action"]),
    _tool("ui_controls_list", "List registered UI controls/buttons that can be invoked without pointer input.", read_only=True),
    _tool("ui_control_invoke", "Invoke a registered UI control by id (in-process, no pointer).", {"id": _STR}, ["id"]),
    _tool("drawers_list", "List drawer names (bar, osd, session, launcher, dashboard, utilities, sidebar).", read_only=True),
    _tool("drawer_toggle", "Toggle a shell drawer via existing drawers IPC.", {"drawer": _STR}, ["drawer"]),
    _tool("drawer_set", "Open or close a drawer (toggle if state differs).", {"drawer": _STR, "open": _BOOL}, ["drawer", "open"]),
    _tool("toaster", "Send a Caelestia toast (info/success/warn/error).", {"level": {"type": "string", "enum": ["info", "success", "warn", "error"]}, "title": _STR, "message": _STR, "icon": _STR}, ["level", "title", "message"]),
    _tool("picker_open", "Open the area picker (open/openFreeze/openClip/openFreezeClip).", {"variant": {"type": "string", "enum": ["open", "openFreeze", "openClip", "openFreezeClip"], "default": "open"}}),
    _tool("lock", "Read lock state or lock/unlock. Unlock requires allowUnlock gate.", {"action": {"type": "string", "enum": ["status", "lock", "unlock"], "default": "status"}}),
    _tool("brightness", "Read or set brightness (existing IPC brightness get/set/getFor/setFor).", {"action": {"type": "string", "enum": ["get", "set"], "default": "get"}, "value": {"type": ["number", "string"]}, "query": _STR}),
    _tool("wallpaper", "Get/list/set/random/preview wallpaper (IPC + CLI).", {"action": {"type": "string", "enum": ["get", "list", "set", "random", "preview"], "default": "get"}, "path": _STR, "preview": _BOOL, "no_smart": _BOOL}),
    _tool("scheme", "List/get/set the colour scheme (caelestia scheme CLI).", {"action": {"type": "string", "enum": ["list", "get", "set"], "default": "get"}, "kind": _STR, "prop": _STR, "name": _STR, "flavour": _STR, "mode": {"type": "string", "enum": ["dark", "light"]}, "variant": _STR, "random": _BOOL}),
    _tool("notifs", "Notification actions via IPC: dnd get/toggle/enable/disable, clear.", {"action": {"type": "string", "enum": ["dnd_get", "dnd_toggle", "dnd_enable", "dnd_disable", "clear"]}, "lines": _INT}),
    _tool("mpris", "MPRIS controls via IPC: list, active, play, pause, playPause, next, previous, stop.", {"action": {"type": "string", "enum": ["list", "active", "play", "pause", "playPause", "next", "previous", "stop"], "default": "list"}, "prop": _STR}),
    _tool("game_mode", "Game mode status/enable/disable/toggle via IPC.", {"action": {"type": "string", "enum": ["status", "enable", "disable", "toggle"], "default": "status"}}),
    _tool("idle_inhibitor", "Idle inhibitor status/enable/disable/toggle via IPC.", {"action": {"type": "string", "enum": ["status", "enable", "disable", "toggle"], "default": "status"}}),
    _tool("hypr_state", "Hyprland state (active window, workspaces, monitors, clients) via hyprctl.", {"section": {"type": "string", "enum": ["summary", "monitors", "workspaces", "clients", "activewindow"], "default": "summary"}}, read_only=True),
    _tool("hypr_dispatch", "Run `hyprctl dispatch <args>`. Gate: allowHyprDispatch.", {"args": {"type": "array", "items": _STR}, "timeout": _NUM}, ["args"], destructive=True),
    _tool("spotify_ui", "Run the spotify-playlist-manager desktop JSON surface (`spotify ui <subcommand>`). Only read-only subcommands unless allowBackendActions.", {"subcommand": _STR, "args": {"type": "array", "items": _STR}}, ["subcommand"], read_only=True),
    _tool("spotify_logs", "Read/filter the structured spotify-playlist-manager log (spm.log).", {"lines": _INT, "min_level": _STR, "contains": _STR}, read_only=True),
    _tool("dev_overlay_sync", "Build the writable dev-shell overlay from the installed shell tree + repo QML symlinks (no service change). Gate: allowDevShell."),
    _tool("dev_start", "Stop caelestia.service and run the dev-shell overlay (gated by allowDevShell).", destructive=True),
    _tool("dev_stop", "Kill the dev shell and restore caelestia.service (gated by allowDevShell).", destructive=True),
    _tool("dev_status", "Dev-shell status (pid, overlay, service state, recent QML errors).", read_only=True),
    _tool("dev_logs", "Tail the dev-shell log.", {"lines": _INT, "filter": {"type": "string", "enum": ["all", "errors"], "default": "all"}}, read_only=True),
    _tool("dev_reload", "Reload the dev shell: touch QML files, restart the overlay shell, or re-sync the overlay.", {"mode": {"type": "string", "enum": ["touch", "restart", "sync"], "default": "touch"}}, destructive=True),
    _tool("dev_diff_installed", "Diff repo Spotify assets against what is installed in the current package.", read_only=True),
    _tool("dev_promote", "Report repo git state + promote steps (commit/lock/rebuild) without performing them.", read_only=True),
    _tool("qml_probe", "Run a QML snippet in an isolated Quickshell probe (offscreen by default), returning logs/errors. Gate: allowDevShell.", {"qml": _STR, "timeout": {"type": "number", "default": 10}, "offscreen": _BOOL, "shell_base": _BOOL}, ["qml"]),
]

TOOL_GATES = {
    "ui_click": "allowInput",
    "ui_type": "allowInput",
    "shell_restart": "allowServiceRestart",
    "hypr_dispatch": "allowHyprDispatch",
    "dev_overlay_sync": "allowDevShell",
    "dev_start": "allowDevShell",
    "dev_stop": "allowDevShell",
    "dev_reload": "allowDevShell",
    "qml_probe": "allowDevShell",
}


def _kw(a: dict, keys) -> dict:
    return {k: a[k] for k in keys if k in a and a[k] is not None}


def _service_state(rt: Runtime, unit: str = "caelestia.service") -> str:
    proc = rt.run([rt.systemctl_bin, "--user", "is-active", unit], timeout=5, check=False)
    return proc.stdout.strip() or "unknown"


def _shell_instances(rt: Runtime) -> list:
    proc = rt.run([rt.shell_bin, "list", "-j"], timeout=5, check=False)
    out = proc.stdout.strip()
    if not out or out.startswith("No running instances"):
        return []
    try:
        data = json.loads(out)
        return data if isinstance(data, list) else []
    except json.JSONDecodeError:
        return [{"raw": out[:200]}]


def _status(ctx: Context) -> dict:
    rt = ctx.rt
    show = {}
    ipc_error = None
    try:
        show = ctx.ipc.show(refresh=True)
    except ToolError as exc:
        ipc_error = str(exc)
    versions = {}
    for key, argv in (
        ("caelestia", [rt.cli_bin, "--version"]),
        ("caelestia_shell", [rt.shell_bin, "--version"]),
    ):
        try:
            versions[key] = rt.run(argv, timeout=5, check=False).stdout.strip()[:300]
        except ToolError as exc:
            versions[key] = f"error: {exc}"
    dev_pid = ctx.dev._dev_pid()
    return {
        "host": socket.gethostname(),
        "service": _service_state(rt),
        "shell_instances": _shell_instances(rt),
        "ipc": {
            "targets": sorted(show),
            "function_count": sum(len(v) for v in show.values()),
            "error": ipc_error,
        },
        "automation_available": "automation" in show,
        "versions": versions,
        "config_dir": rt.config_dir,
        "state_dir": rt.state_dir,
        "cache_dir": rt.cache_dir,
        "dev_running": dev_pid is not None,
        "dev_pid": dev_pid,
        "gates_enabled": sorted(k for k, v in rt.gates.items() if v),
    }


def _diagnostics(ctx: Context) -> dict:
    out = {"status": _status(ctx)}
    try:
        out["config"] = ctx.state.config_list()
    except ToolError as exc:
        out["config"] = {"error": str(exc)}
    try:
        out["state"] = {
            "scheme": ctx.state.scheme(),
            "wallpaper": ctx.state.wallpaper(),
            "theme": ctx.state.theme(),
        }
        out["state"]["scheme"].pop("colours", None)
    except ToolError as exc:
        out["state"] = {"error": str(exc)}
    try:
        out["hypr"] = ctx.hypr.state("summary")
    except ToolError as exc:
        out["hypr"] = {"error": str(exc)}
    try:
        out["qml_errors"] = ctx.ui.logs(lines=100, since="5 minutes ago", filter="errors")["matches"]
    except ToolError as exc:
        out["qml_errors"] = {"error": str(exc)}
    return out


def _config_read(ctx: Context, a: dict) -> dict:
    return ctx.state.config_read(a.get("file", "shell"), a.get("pointer"))


def _config_explain(ctx: Context, a: dict) -> dict:
    return ctx.state.config_explain(a.get("path", ""))


def _state(ctx: Context, a: dict) -> dict:
    return ctx.state.summary(a.get("section", "all"))


def _ipc_call(ctx: Context, a: dict) -> dict:
    return ctx.ipc.call(a["target"], a["function"], a.get("args") or [])


def _shell_logs(ctx: Context, a: dict) -> dict:
    return ctx.ui.logs(**_kw(a, ("lines", "since", "filter", "unit", "contains")))


def _shell_restart(ctx: Context, a: dict) -> dict:
    return ctx.ui.restart_service(**_kw(a, ("unit", "timeout", "wait_ipc")))


def _ui_screenshot(ctx: Context, a: dict) -> dict:
    return ctx.ui.screenshot(**_kw(a, ("monitor", "region", "label", "delay")))


def _ui_click(ctx: Context, a: dict) -> dict:
    return ctx.ui.click(**_kw(a, ("x", "y", "monitor", "button", "double", "move_only")))


def _ui_type(ctx: Context, a: dict) -> dict:
    return ctx.ui.type_text(**_kw(a, ("text", "key")))


def _ui_wait_for(ctx: Context, a: dict) -> dict:
    kind = a.pop("kind", None) if isinstance(a, dict) else None
    if not kind:
        raise ToolError("kind is required")
    return ctx.ui.wait_for(kind=kind, **a)


def _ui_snapshot(ctx: Context, a: dict) -> dict:
    keys = ("tab", "open_dashboard", "screenshot", "lines", "timeout", "label", "monitor", "region", "include_plugins")
    return ctx.ui.snapshot(**_kw(a, keys))


def _dashboard_tabs(ctx: Context, a: dict) -> dict:
    return {"tabs": ctx.auto.tabs()}


def _dashboard_open(ctx: Context, a: dict) -> dict:
    return ctx.auto.open_dashboard(a.get("tab"))


def _dashboard_select(ctx: Context, a: dict) -> dict:
    return {"result": ctx.auto.select_tab(str(a["tab"]))}


def _plugins_list(ctx: Context, a: dict) -> dict:
    return {"plugins": ctx.auto.plugins()}


def _plugin_state(ctx: Context, a: dict) -> dict:
    return {"plugin": a["plugin"], "state": ctx.auto.plugin_state(a["plugin"])}


def _plugin_action(ctx: Context, a: dict) -> dict:
    return ctx.auto.plugin_action(a["plugin"], a["action"], a.get("args") or {})


def _controls_list(ctx: Context, a: dict) -> dict:
    return {"controls": ctx.auto.controls()}


def _control_invoke(ctx: Context, a: dict) -> dict:
    return ctx.auto.invoke_control(a["id"])


def _drawers_list(ctx: Context, a: dict) -> dict:
    res = ctx.ipc.call("drawers", "list")
    return {"drawers": [line for line in str(res["value"]).splitlines() if line.strip()]}


def _drawer_toggle(ctx: Context, a: dict) -> dict:
    drawer = a["drawer"]
    ctx.ipc.call("drawers", "toggle", [drawer])
    state = ctx.ipc.call("drawers", "isOpen", [drawer])
    return {"drawer": drawer, "open": str(state["value"]).strip() == "1", "raw": state["value"]}


def _drawer_set(ctx: Context, a: dict) -> dict:
    drawer = a["drawer"]
    want = bool(a["open"])
    cur = str(ctx.ipc.call("drawers", "isOpen", [drawer])["value"]).strip() == "1"
    if cur != want:
        ctx.ipc.call("drawers", "toggle", [drawer])
    after = str(ctx.ipc.call("drawers", "isOpen", [drawer])["value"]).strip() == "1"
    return {"drawer": drawer, "requested": want, "open": after}


def _toaster(ctx: Context, a: dict) -> dict:
    fn = a.get("level", "info")
    if fn not in ("info", "success", "warn", "error"):
        raise ToolError("level must be info, success, warn or error")
    ctx.ipc.call("toaster", fn, [a["title"], a["message"], a.get("icon", "")])
    return {"ok": True, "level": fn}


def _picker_open(ctx: Context, a: dict) -> dict:
    variant = a.get("variant", "open")
    if variant not in ("open", "openFreeze", "openClip", "openFreezeClip"):
        raise ToolError("variant must be open, openFreeze, openClip or openFreezeClip")
    ctx.ipc.call("picker", variant)
    return {"ok": True, "variant": variant}


def _lock(ctx: Context, a: dict) -> dict:
    action = a.get("action", "status")
    if action == "status":
        return {"locked": ctx.ipc.call("lock", "isLocked")["value"]}
    if action == "lock":
        ctx.ipc.call("lock", "lock")
        return {"ok": True, "action": "lock", "locked": ctx.ipc.call("lock", "isLocked")["value"]}
    if action == "unlock":
        ctx.rt.gate("allowUnlock")
        ctx.ipc.call("lock", "unlock")
        return {"ok": True, "action": "unlock", "locked": ctx.ipc.call("lock", "isLocked")["value"]}
    raise ToolError("action must be status, lock or unlock")


def _brightness(ctx: Context, a: dict) -> dict:
    action = a.get("action", "get")
    query = a.get("query")
    if action == "get":
        if query:
            return {"query": query, "value": ctx.ipc.call("brightness", "getFor", [query])["value"]}
        return {"value": ctx.ipc.call("brightness", "get")["value"]}
    if action == "set":
        if "value" not in a:
            raise ToolError("value is required for brightness set")
        value = str(a["value"])
        if query:
            return {"query": query, "result": ctx.ipc.call("brightness", "setFor", [query, value])["value"]}
        return {"result": ctx.ipc.call("brightness", "set", [value])["value"]}
    raise ToolError("action must be get or set")


def _wallpaper(ctx: Context, a: dict) -> dict:
    action = a.get("action", "get")
    if action == "get":
        return {"wallpaper": ctx.ipc.call("wallpaper", "get")["value"], "state": ctx.state.wallpaper()}
    if action == "list":
        raw = str(ctx.ipc.call("wallpaper", "list")["value"])
        return {"wallpapers": [line for line in raw.splitlines() if line.strip()]}
    if action == "set":
        if not a.get("path"):
            raise ToolError("path is required for wallpaper set")
        ctx.ipc.call("wallpaper", "set", [a["path"]])
        return {"ok": True, "wallpaper": ctx.ipc.call("wallpaper", "get")["value"]}
    if action == "random":
        args = ["wallpaper", "-r"]
        if a.get("path"):
            args.append(a["path"])
        ctx.cli.run(*args, timeout=90)
        return {"ok": True, "wallpaper": ctx.ipc.call("wallpaper", "get")["value"]}
    if action == "preview":
        if not a.get("path"):
            raise ToolError("path is required for wallpaper preview")
        return {"scheme": ctx.cli.wallpaper_preview(a["path"], bool(a.get("no_smart", False)))}
    raise ToolError("action must be get, list, set, random or preview")


def _scheme(ctx: Context, a: dict) -> dict:
    action = a.get("action", "get")
    if action == "list":
        kind = a.get("kind", "names")
        return {"kind": kind, "values": ctx.cli.scheme_list(kind)}
    if action == "get":
        prop = a.get("prop", "all")
        return {"current": ctx.cli.scheme_get(prop), "state": {k: v for k, v in ctx.state.scheme().items() if k not in ("colours",)}}
    if action == "set":
        res = ctx.cli.scheme_set(
            **_kw(a, ("name", "flavour", "mode", "variant", "random"))
        )
        res["state"] = {k: v for k, v in ctx.state.scheme().items() if k not in ("colours",)}
        return res
    raise ToolError("action must be list, get or set")


def _notifs(ctx: Context, a: dict) -> dict:
    action = a.get("action", "dnd_get")
    if action == "dnd_get":
        return {"dnd": ctx.ipc.call("notifs", "isDndEnabled")["value"]}
    if action == "dnd_toggle":
        ctx.ipc.call("notifs", "toggleDnd")
        return {"dnd": ctx.ipc.call("notifs", "isDndEnabled")["value"]}
    if action == "dnd_enable":
        ctx.ipc.call("notifs", "enableDnd")
        return {"dnd": ctx.ipc.call("notifs", "isDndEnabled")["value"]}
    if action == "dnd_disable":
        ctx.ipc.call("notifs", "disableDnd")
        return {"dnd": ctx.ipc.call("notifs", "isDndEnabled")["value"]}
    if action == "clear":
        ctx.ipc.call("notifs", "clear")
        return {"ok": True, "action": "clear"}
    raise ToolError("action must be dnd_get, dnd_toggle, dnd_enable, dnd_disable or clear")


def _mpris(ctx: Context, a: dict) -> dict:
    action = a.get("action", "list")
    if action == "list":
        raw = str(ctx.ipc.call("mpris", "list")["value"])
        return {"players": [line for line in raw.splitlines() if line.strip()]}
    if action == "active":
        prop = a.get("prop") or "identity"
        return {"prop": prop, "value": ctx.ipc.call("mpris", "getActive", [prop])["value"]}
    if action in ("play", "pause", "playPause", "next", "previous", "stop"):
        ctx.ipc.call("mpris", action)
        return {"ok": True, "action": action}
    raise ToolError("action must be list, active, play, pause, playPause, next, previous or stop")


def _game_mode(ctx: Context, a: dict) -> dict:
    action = a.get("action", "status")
    if action == "status":
        return {"enabled": ctx.ipc.call("gameMode", "isEnabled")["value"]}
    if action in ("enable", "disable", "toggle"):
        ctx.ipc.call("gameMode", action)
        return {"enabled": ctx.ipc.call("gameMode", "isEnabled")["value"]}
    raise ToolError("action must be status, enable, disable or toggle")


def _idle_inhibitor(ctx: Context, a: dict) -> dict:
    action = a.get("action", "status")
    if action == "status":
        return {"enabled": ctx.ipc.call("idleInhibitor", "isEnabled")["value"]}
    if action in ("enable", "disable", "toggle"):
        ctx.ipc.call("idleInhibitor", action)
        return {"enabled": ctx.ipc.call("idleInhibitor", "isEnabled")["value"]}
    raise ToolError("action must be status, enable, disable or toggle")


def _hypr_state(ctx: Context, a: dict) -> dict:
    return ctx.hypr.state(a.get("section", "summary"))


def _hypr_dispatch(ctx: Context, a: dict) -> dict:
    args = a.get("args") or []
    if not args:
        raise ToolError("args must be a non-empty list, e.g. ['workspace', '2']")
    return ctx.hypr.dispatch(*args, timeout=a.get("timeout", 10))


def _spotify_ui(ctx: Context, a: dict) -> dict:
    return ctx.spotify.ui(a["subcommand"], a.get("args") or [])


def _spotify_logs(ctx: Context, a: dict) -> dict:
    return ctx.spotify.logs(**_kw(a, ("lines", "min_level", "contains")))


def _dev_logs(ctx: Context, a: dict) -> dict:
    return ctx.dev.logs(**_kw(a, ("lines", "filter")))


def _qml_probe(ctx: Context, a: dict) -> dict:
    return ctx.dev.qml_probe(**_kw(a, ("qml", "timeout", "offscreen", "shell_base")))


DISPATCH = {
    "caelestia_status": lambda c, a: _status(c),
    "caelestia_diagnostics": lambda c, a: _diagnostics(c),
    "caelestia_ipc_list": lambda c, a: {"targets": c.ipc.show(refresh=True)},
    "caelestia_ipc_call": _ipc_call,
    "shell_logs": _shell_logs,
    "shell_restart": _shell_restart,
    "caelestia_config_read": _config_read,
    "caelestia_config_list": lambda c, a: c.state.config_list(),
    "caelestia_config_explain": _config_explain,
    "caelestia_state": _state,
    "ui_monitors": lambda c, a: {"monitors": c.hypr.monitors()},
    "ui_screenshot": _ui_screenshot,
    "ui_click": _ui_click,
    "ui_type": _ui_type,
    "ui_wait_for": _ui_wait_for,
    "ui_snapshot": _ui_snapshot,
    "dashboard_tabs": _dashboard_tabs,
    "dashboard_open": _dashboard_open,
    "dashboard_select_tab": _dashboard_select,
    "automation_ui_state": lambda c, a: c.auto.ui_state(),
    "automation_services": lambda c, a: c.auto.services(),
    "ui_plugins_list": _plugins_list,
    "ui_plugin_state": _plugin_state,
    "ui_plugin_action": _plugin_action,
    "ui_controls_list": _controls_list,
    "ui_control_invoke": _control_invoke,
    "drawers_list": _drawers_list,
    "drawer_toggle": _drawer_toggle,
    "drawer_set": _drawer_set,
    "toaster": _toaster,
    "picker_open": _picker_open,
    "lock": _lock,
    "brightness": _brightness,
    "wallpaper": _wallpaper,
    "scheme": _scheme,
    "notifs": _notifs,
    "mpris": _mpris,
    "game_mode": _game_mode,
    "idle_inhibitor": _idle_inhibitor,
    "hypr_state": _hypr_state,
    "hypr_dispatch": _hypr_dispatch,
    "spotify_ui": _spotify_ui,
    "spotify_logs": _spotify_logs,
    "dev_overlay_sync": lambda c, a: c.dev.sync_overlay(),
    "dev_start": lambda c, a: c.dev.start(),
    "dev_stop": lambda c, a: c.dev.stop(),
    "dev_status": lambda c, a: c.dev.status(),
    "dev_logs": _dev_logs,
    "dev_reload": lambda c, a: c.dev.reload(a.get("mode", "touch")),
    "dev_diff_installed": lambda c, a: c.dev.installed_diff(),
    "dev_promote": lambda c, a: c.dev.promote(),
    "qml_probe": _qml_probe,
}


def available_tools(ctx: Context) -> list:
    out = []
    for spec in TOOLS:
        gate = TOOL_GATES.get(spec["name"])
        if gate and not ctx.rt.gates.get(gate, False):
            continue
        out.append(spec)
    return out


def send(msg: dict) -> None:
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def _tool_result(result) -> dict:
    images = []
    if isinstance(result, dict) and "__images__" in result:
        result = dict(result)
        images = result.pop("__images__") or []
    content = [{"type": "text", "text": json.dumps(result, indent=2, default=str)}]
    for img in images:
        try:
            data = base64.b64encode(Path(img).read_bytes()).decode("ascii")
            content.append({"type": "image", "data": data, "mimeType": "image/png"})
        except OSError:
            pass
    return {"content": content}


def _tool_error(message: str) -> dict:
    return {
        "content": [{"type": "text", "text": json.dumps({"error": message}, indent=2)}],
        "isError": True,
    }


def handle_request(ctx: Context, msg: dict) -> dict | None:
    method = msg.get("method", "")
    _id = msg.get("id")
    params = msg.get("params") or {}

    if method == "initialize":
        return {
            "jsonrpc": "2.0",
            "id": _id,
            "result": {
                "protocolVersion": "2024-11-05",
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "caelestia-mcp", "version": "0.1.0"},
            },
        }
    if method in ("notifications/initialized", "notifications/cancelled"):
        return None
    if method == "ping":
        return {"jsonrpc": "2.0", "id": _id, "result": {}}
    if method == "tools/list":
        return {"jsonrpc": "2.0", "id": _id, "result": {"tools": available_tools(ctx)}}
    if method == "tools/call":
        name = params.get("name", "")
        arguments = dict(params.get("arguments") or {})
        gate = TOOL_GATES.get(name)
        if gate and not ctx.rt.gates.get(gate, False):
            return {"jsonrpc": "2.0", "id": _id, "result": _tool_error(
                f"tool '{name}' is disabled: gate {gate} is off (enable my.programs.caelestia.mcp.{gate})"
            )}
        fn = DISPATCH.get(name)
        if fn is None:
            return {"jsonrpc": "2.0", "id": _id, "error": {"code": -32601, "message": f"Unknown tool: {name}"}}
        try:
            result = fn(ctx, arguments)
            return {"jsonrpc": "2.0", "id": _id, "result": _tool_result(result)}
        except ToolError as exc:
            return {"jsonrpc": "2.0", "id": _id, "result": _tool_error(str(exc))}
        except Exception as exc:  # pragma: no cover - diagnostics for the agent
            tb = traceback.format_exc()
            return {"jsonrpc": "2.0", "id": _id, "error": {"code": -32603, "message": f"{exc}\n{tb}"}}
    return {"jsonrpc": "2.0", "id": _id, "error": {"code": -32601, "message": f"Method not found: {method}"}}


def main(argv: list[str] | None = None) -> None:
    ctx = build_context(argv if argv is not None else sys.argv[1:])
    print(
        f"[caelestia-mcp] ready gates={sorted(k for k, v in ctx.rt.gates.items() if v)}",
        file=sys.stderr,
        flush=True,
    )
    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            continue
        if not isinstance(msg, dict):
            continue
        resp = handle_request(ctx, msg)
        if resp is not None:
            send(resp)


if __name__ == "__main__":
    main()
