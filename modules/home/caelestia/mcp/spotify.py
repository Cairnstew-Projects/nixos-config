"""Read-only helpers around the spotify-playlist-manager desktop JSON surface."""
from __future__ import annotations

import json
import time
from pathlib import Path

from runtime import Runtime, ToolError

READ_ONLY = {"now", "playlists", "playlist", "search", "ratings"}
LEVELS = {"DEBUG": 10, "INFO": 20, "WARNING": 30, "ERROR": 40, "CRITICAL": 50}


class Spotify:
    def __init__(self, rt: Runtime):
        self.rt = rt

    def ui(self, subcommand: str, args: list[str] | None = None, *, timeout: int = 90) -> dict:
        args = [str(a) for a in (args or [])]
        if subcommand not in READ_ONLY and not self.rt.gates.get("allowBackendActions", False):
            raise ToolError(
                f"spotify ui '{subcommand}' is mutating; allowBackendActions is disabled "
                "(my.programs.caelestia.mcp.allowBackendActions)"
            )
        proc = self.rt.run([self.rt.spotify_ui_bin, "ui", subcommand, *args], timeout=timeout)
        stdout = proc.stdout.strip()
        parsed = None
        try:
            parsed = json.loads(stdout)
        except json.JSONDecodeError:
            pass
        return {
            "subcommand": subcommand,
            "args": args,
            "exit_code": proc.returncode,
            "result": parsed if parsed is not None else stdout[:4000],
        }

    def logs(
        self,
        *,
        lines: int = 120,
        min_level: str = "INFO",
        contains: str | None = None,
        timeout: int = 15,
    ) -> dict:
        log_path = Path(self.rt.spotify_state_dir) / "logs" / "spm.log"
        if not log_path.is_file():
            return {"exists": False, "path": str(log_path), "entries": []}
        cutoff = LEVELS.get(min_level.upper())
        if cutoff is None:
            raise ToolError("min_level must be DEBUG, INFO, WARNING, ERROR or CRITICAL")
        try:
            raw = log_path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError as exc:
            raise ToolError(f"failed reading {log_path}: {exc}") from exc
        out = []
        needle = contains.lower() if contains else None
        for line in raw[-4000:]:
            if not line.startswith("{"):
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            level = str(rec.get("level", "INFO")).upper()
            if LEVELS.get(level, 20) < cutoff:
                continue
            if needle and needle not in json.dumps(rec).lower():
                continue
            out.append(rec)
        return {
            "exists": True,
            "path": str(log_path),
            "min_level": min_level.upper(),
            "count": len(out),
            "entries": out[-int(lines):],
            "as_of": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        }
