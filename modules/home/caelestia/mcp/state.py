"""Read-only readers for Caelestia config/state files + Nix option mapping."""
from __future__ import annotations

import json
import os
import sqlite3
from pathlib import Path

from runtime import Runtime, ToolError

# shell.json top-level key -> Nix option prefix (exceptions listed first).
_SHELL_SPECIAL = [
    (("notifs",), "my.programs.caelestia.notifications"),
    (("bar", "workspaces", "windowIcons"), "my.programs.caelestia.icons.windowRules"),
    (("bar", "workspaces", "workspaceIcons"), "my.programs.caelestia.icons.workspaceRules"),
    (("bar", "workspaces", "specialWorkspaceIcons"), "my.programs.caelestia.icons.specialWorkspaceRules"),
    (("bar", "tray", "iconSubs"), "my.programs.caelestia.icons.traySubs"),
    (("bar", "tray", "hiddenIcons"), "my.programs.caelestia.icons.hiddenTrayIcons"),
    (("general", "apps"), "my.programs.caelestia.apps"),
    (("general", "battery", "warnLevels"), "my.programs.caelestia.notifications.battery.warnLevels"),
    (("general", "battery", "criticalLevel"), "my.programs.caelestia.notifications.battery.criticalLevel"),
    (("utilities", "toasts"), "my.programs.caelestia.notifications.toasts"),
]
_CONFIG_SPECIAL = [
    (("paths", "wallpapersDir"), "my.programs.caelestia.wallpapersDir"),
    (("theme", "targets"), "my.programs.caelestia.theme.targets"),
    (("theme", "postHook"), "my.programs.caelestia.theme.postHook / postHooks"),
    (("theme", "iconTheme"), "my.programs.caelestia.icons.theme"),
    (("theme", "iconThemeLight"), "my.programs.caelestia.icons.light"),
    (("theme", "iconThemeDark"), "my.programs.caelestia.icons.dark"),
    (("theme", "smart"), "my.programs.caelestia.theme.smart"),
    (("scheme", "smart"), "my.programs.caelestia.theme.smart"),
]


def _split_pointer(pointer: str) -> list[str]:
    pointer = (pointer or "").strip().strip("/")
    if not pointer:
        return []
    if "/" in pointer:
        return [p.replace("~1", "/").replace("~0", "~") for p in pointer.split("/") if p != ""]
    return [p for p in pointer.split(".") if p != ""]


def _dig(doc, parts):
    cur = doc
    for p in parts:
        if isinstance(cur, dict) and p in cur:
            cur = cur[p]
        elif isinstance(cur, list):
            try:
                cur = cur[int(p)]
            except (ValueError, IndexError):
                return False, None
        else:
            return False, None
    return True, cur


def _list_summary(doc, depth: int = 0, max_depth: int = 2):
    if isinstance(doc, dict) and depth <= max_depth:
        out = {}
        for k, v in doc.items():
            if isinstance(v, (dict, list)) and depth < max_depth:
                out[k] = _list_summary(v, depth + 1, max_depth)
            else:
                out[k] = type(v).__name__
        return out
    if isinstance(doc, list):
        return f"list[{len(doc)}]"
    return type(doc).__name__


class CaelestiaState:
    def __init__(self, rt: Runtime):
        self.rt = rt
        self.config_dir = Path(rt.config_dir)
        self.state_dir = Path(rt.state_dir)

    # ── config files ────────────────────────────────────────────────────────
    def config_path(self, name: str) -> Path:
        name = name.removesuffix(".json")
        if name not in ("shell", "config", "cli"):
            raise ToolError("file must be one of: shell, config, cli")
        return self.config_dir / f"{name}.json"

    def read_json(self, path: Path, default=None):
        try:
            with open(path, encoding="utf-8") as fh:
                return json.load(fh)
        except FileNotFoundError:
            if default is not None:
                return default
            raise ToolError(f"missing file: {path}") from None
        except json.JSONDecodeError as exc:
            raise ToolError(f"invalid JSON in {path}: {exc}") from None

    def config_docs(self) -> dict:
        docs = {}
        for name in ("shell", "config", "cli"):
            p = self.config_path(name)
            docs[name] = {
                "path": str(p),
                "store_target": os.path.realpath(p) if p.exists() else None,
                "read_only": bool(p.is_symlink() and os.path.realpath(p).startswith("/nix/store/")),
                "data": self.read_json(p, default={}),
            }
        return docs

    def config_read(self, file: str, pointer: str | None = None) -> dict:
        p = self.config_path(file)
        doc = self.read_json(p)
        store_target = os.path.realpath(p) if p.exists() else None
        parts = _split_pointer(pointer or "")
        found, value = _dig(doc, parts)
        return {
            "file": file,
            "path": str(p),
            "store_target": store_target,
            "pointer": pointer or "",
            "found": found if parts else True,
            "value": value if parts else doc,
        }

    def config_list(self) -> dict:
        return {
            name: {
                "path": info["path"],
                "store_target": info["store_target"],
                "keys": _list_summary(info["data"]),
            }
            for name, info in self.config_docs().items()
        }

    def config_explain(self, path: str) -> dict:
        """Map a shell/config/cli key path to candidate my.programs.caelestia.* options."""
        raw = (path or "").strip()
        file = "shell"
        for prefix in ("shell.", "config.", "cli."):
            if raw.startswith(prefix):
                file, raw = prefix[:-1], raw[len(prefix):]
                break
        parts = _split_pointer(raw)
        candidates = []
        if file == "shell":
            if not parts:
                candidates.append("my.programs.caelestia.ui")
            else:
                matched = False
                for prefix, opt in _SHELL_SPECIAL:
                    if tuple(parts[: len(prefix)]) == prefix:
                        rest = ".".join(parts[len(prefix):])
                        candidates.append(opt + (f".{rest}" if rest else ""))
                        matched = True
                        break
                if not matched:
                    candidates.append("my.programs.caelestia.ui." + ".".join(parts))
                candidates.append("my.programs.caelestia.settings" + ("." + ".".join(parts) if parts else ""))
        elif file == "config":
            matched = False
            for prefix, opt in _CONFIG_SPECIAL:
                if tuple(parts[: len(prefix)]) == prefix:
                    rest = ".".join(parts[len(prefix):])
                    candidates.append(opt + (f".{rest}" if rest else ""))
                    matched = True
                    break
            if not matched:
                candidates.append("my.programs.caelestia.libSettings" + ("." + ".".join(parts) if parts else ""))
            candidates.append("my.programs.caelestia.libSettings" + ("." + ".".join(parts) if parts else ""))
            candidates.append("my.programs.caelestia.icons / theme / wallpapersDir (if applicable)")
        else:
            candidates.append("my.programs.caelestia.cli.settings" + ("." + ".".join(parts) if parts else ""))
        return {
            "json_file": f"{file}.json",
            "key_path": ".".join(parts),
            "nix_options": list(dict.fromkeys(candidates)),
            "definitions": "modules/home/caelestia/{ui.nix,options.nix,notifications.nix,icons.nix,theme.nix,apps.nix,settings.nix}",
            "note": "config JSONs are rendered from Nix (read-only store symlinks); edit the repo, rebuild, then restart caelestia.service (shell.qml settings.watchFiles=false).",
        }

    # ── runtime state files ─────────────────────────────────────────────────
    def scheme(self) -> dict:
        doc = self.read_json(self.state_dir / "scheme.json", default={})
        colours = doc.get("colours") or {}
        return {
            "name": doc.get("name"),
            "flavour": doc.get("flavour"),
            "mode": doc.get("mode"),
            "variant": doc.get("variant"),
            "palette_keys": sorted(colours)[:12] + (["…"] if len(colours) > 12 else []),
            "palette_size": len(colours),
            "colours": colours,
            "path": str(self.state_dir / "scheme.json"),
        }

    def wallpaper(self) -> dict:
        p = self.state_dir / "wallpaper" / "path.txt"
        cur = None
        try:
            cur = p.read_text(encoding="utf-8").strip()
        except FileNotFoundError:
            pass
        thumb = self.state_dir / "wallpaper" / "thumbnail.jpg"
        return {
            "wallpaper": cur,
            "exists": bool(cur and os.path.exists(cur)),
            "thumbnail": str(thumb),
            "thumbnail_exists": thumb.exists(),
            "path_file": str(p),
        }

    def notifications(self, limit: int = 20) -> dict:
        p = self.state_dir / "notifs.json"
        try:
            with open(p, encoding="utf-8") as fh:
                items = json.load(fh)
        except FileNotFoundError:
            items = []
        except json.JSONDecodeError as exc:
            raise ToolError(f"invalid JSON in {p}: {exc}") from None
        if not isinstance(items, list):
            items = []
        return {
            "count": len(items),
            "items": [
                {
                    "time": n.get("time"),
                    "app": n.get("appName"),
                    "summary": n.get("summary"),
                    "body": n.get("body"),
                }
                for n in items[:limit]
            ],
            "path": str(p),
        }

    def theme(self) -> dict:
        theme_dir = self.state_dir / "theme"
        templates_dir = self.config_dir / "templates"
        cfg = self.read_json(self.config_path("config"), default={})
        return {
            "theme_dir": str(theme_dir),
            "rendered": sorted(p.name for p in theme_dir.iterdir()) if theme_dir.is_dir() else [],
            "templates_dir": str(templates_dir),
            "templates": sorted(p.name for p in templates_dir.iterdir()) if templates_dir.is_dir() else [],
            "targets": (cfg.get("theme") or {}).get("targets", {}),
            "postHook": (cfg.get("theme") or {}).get("postHook", ""),
            "wallpapersDir": (cfg.get("paths") or {}).get("wallpapersDir"),
        }

    def apps(self, limit: int = 20) -> dict:
        db = self.state_dir / "apps.sqlite"
        if not db.exists():
            return {"exists": False, "path": str(db)}
        try:
            conn = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
            conn.row_factory = sqlite3.Row
            tables = [r[0] for r in conn.execute("select name from sqlite_master where type='table'")]
            rows = []
            if "frequencies" in tables:
                cur = conn.execute("select * from frequencies order by rowid desc limit ?", (limit,))
                rows = [dict(r) for r in cur.fetchall()]
            conn.close()
        except sqlite3.Error as exc:
            raise ToolError(f"failed reading {db}: {exc}") from None
        return {"exists": True, "path": str(db), "tables": tables, "rows": rows}

    def summary(self, section: str = "all") -> dict:
        out = {"config_dir": str(self.config_dir), "state_dir": str(self.state_dir)}
        sections = {
            "scheme": self.scheme,
            "wallpaper": self.wallpaper,
            "theme": self.theme,
            "notifications": self.notifications,
            "apps": self.apps,
        }
        if section == "all":
            for key, fn in sections.items():
                out[key] = fn()
        elif section in sections:
            out[section] = sections[section]()
        else:
            raise ToolError(f"unknown section '{section}' (use all, {', '.join(sections)})")
        return out
