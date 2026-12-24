"""Runtime configuration, paths and subprocess helpers (stdlib only)."""
from __future__ import annotations

import os
import subprocess
from dataclasses import dataclass, field
from pathlib import Path


class ToolError(Exception):
    """Expected failure surfaced to the agent as an MCP tool error."""


def _pick_wayland(runtime_dir: Path) -> str | None:
    socks = [p for p in runtime_dir.glob("wayland-*") if not p.name.endswith(".lock")]
    socks.sort(key=lambda p: p.stat().st_mtime)
    return socks[-1].name if socks else None


def _pick_hypr_signature(runtime_dir: Path) -> str | None:
    base = runtime_dir / "hypr"
    if not base.is_dir():
        return None
    dirs = [d for d in base.iterdir() if (d / ".socket.sock").exists()]
    dirs.sort(key=lambda d: d.stat().st_mtime)
    return dirs[-1].name if dirs else None


@dataclass
class Runtime:
    shell_bin: str
    cli_bin: str
    hyprctl_bin: str
    grim_bin: str
    wlrctl_bin: str
    wtype_bin: str
    quickshell_bin: str
    systemctl_bin: str
    journalctl_bin: str
    python_bin: str
    spotify_ui_bin: str
    spotify_repo: str
    config_dir: str
    state_dir: str
    cache_dir: str
    gates: dict = field(default_factory=dict)

    def __post_init__(self) -> None:
        self.shots_dir = str(Path(self.cache_dir) / "shots")
        self.dev_dir = str(Path(self.cache_dir) / "dev")
        self.probe_dir = str(Path(self.cache_dir) / "probe")
        self.spotify_state_dir = str(Path(self.state_dir).parent / "spotify-playlist-manager")

    def env(self) -> dict:
        env = os.environ.copy()
        runtime_dir = Path(env.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
        env["XDG_RUNTIME_DIR"] = str(runtime_dir)
        if not env.get("WAYLAND_DISPLAY"):
            wl = _pick_wayland(runtime_dir)
            if wl:
                env["WAYLAND_DISPLAY"] = wl
        if not env.get("HYPRLAND_INSTANCE_SIGNATURE"):
            sig = _pick_hypr_signature(runtime_dir)
            if sig:
                env["HYPRLAND_INSTANCE_SIGNATURE"] = sig
        return env

    def gate(self, name: str) -> None:
        if not self.gates.get(name, False):
            raise ToolError(
                f"blocked by gate: {name} is disabled "
                f"(enable my.programs.caelestia.mcp.{name} and rebuild)"
            )

    def shell_command(self, *args):
        """Build shell IPC argv; targets the dev overlay when it is running."""
        pidfile = Path(self.dev_dir) / "shell.pid"
        try:
            pid = int(pidfile.read_text(encoding="utf-8").strip())
            os.kill(pid, 0)
            # The wrapper pins `-p` to the installed tree, so use quickshell
            # directly when addressing the overlay instance.
            return [self.quickshell_bin, "-p", str(Path(self.dev_dir) / "shell"), *args]
        except (OSError, ValueError):
            return [self.shell_bin, *args]

    def run(self, argv, *, timeout=20, env_extra=None, check=True, input_text=None):
        env = self.env()
        if env_extra:
            env.update(env_extra)
        try:
            proc = subprocess.run(
                [str(a) for a in argv],
                capture_output=True,
                text=True,
                timeout=timeout,
                env=env,
                input=input_text,
            )
        except FileNotFoundError as e:
            raise ToolError(f"missing binary: {argv[0]}") from e
        except subprocess.TimeoutExpired as e:
            raise ToolError(f"command timed out after {timeout}s: {' '.join(map(str, argv))}") from e
        if check and proc.returncode != 0:
            detail = (proc.stderr or proc.stdout).strip()
            raise ToolError(
                f"command failed ({proc.returncode}): {' '.join(map(str, argv))}: {detail[:800]}"
            )
        return proc
