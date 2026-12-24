"""Dev-shell overlay (live QML without rebuild) and isolated Quickshell probes."""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import time
from pathlib import Path

from runtime import Runtime, ToolError
from ui import QML_ERROR_RE

def _rmtree_force(path: Path) -> None:
    if not path.exists():
        return
    for root, dirs, files in os.walk(path):
        try:
            os.chmod(root, 0o755)
        except OSError:
            pass
        for name in files:
            try:
                os.chmod(os.path.join(root, name), 0o644)
            except OSError:
                pass
    shutil.rmtree(path, ignore_errors=True)


_WATCH_FALSE = "settings.watchFiles: false"
_WATCH_TRUE = "settings.watchFiles: true"


class DevManager:
    def __init__(self, rt: Runtime):
        self.rt = rt
        self.root = Path(rt.dev_dir)
        self.overlay = self.root / "shell"
        self.logfile = self.root / "shell.log"
        self.pidfile = self.root / "shell.pid"
        self.statefile = self.root / "state.json"
        self.metafile = self.root / "overlay.json"
        self.envfile = self.root / "env.json"
        self._proc: subprocess.Popen | None = None

    # ── paths / metadata ────────────────────────────────────────────────────
    def _installed_tree(self) -> Path:
        pkg = Path(self.rt.shell_bin).resolve().parent.parent
        tree = pkg / "share" / "caelestia-shell"
        if not tree.is_dir():
            raise ToolError(f"installed shell tree not found at {tree}")
        return tree

    def _repo_assets(self) -> Path:
        assets = Path(self.rt.spotify_repo) / "caelestia"
        if not (assets / "Spotify.qml").is_file():
            raise ToolError(f"spotify repo assets not found at {assets} (need Spotify.qml)")
        return assets

    def _read_state(self) -> dict:
        try:
            return json.loads(self.statefile.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return {}

    def _write_state(self, state: dict) -> None:
        self.root.mkdir(parents=True, exist_ok=True)
        self.statefile.write_text(json.dumps(state, indent=2), encoding="utf-8")

    def _dpkg(self) -> Path:
        return self.overlay / "modules" / "dashboard"

    def _sha(self, path: Path) -> str:
        h = hashlib.sha256()
        h.update(path.read_bytes())
        return h.hexdigest()

    # ── overlay sync ────────────────────────────────────────────────────────
    def sync_overlay(self) -> dict:
        repo = self._repo_assets()
        installed = self._installed_tree()
        _rmtree_force(self.overlay)
        self.root.mkdir(parents=True, exist_ok=True)
        # Copy, then make the tree writable: the store source is read-only and
        # patch_shell/back-end patching need to edit files in the overlay.
        shutil.copytree(installed, self.overlay, symlinks=True)
        for root, _dirs, files in os.walk(self.overlay):
            os.chmod(root, 0o755)
            for name in files:
                fp = os.path.join(root, name)
                if not os.path.islink(fp):
                    os.chmod(fp, 0o644)
        dpkg = self._dpkg()
        dpkg.mkdir(parents=True, exist_ok=True)

        # Copy backend + run patch script (writes patched Backend.qml + Content.qml)
        backend_src = repo / "spotify" / "Backend.qml"
        (dpkg / "spotify").mkdir(parents=True, exist_ok=True)
        for existing in (dpkg / "Spotify.qml",):
            if existing.exists():
                existing.unlink()
        if (dpkg / "spotify").exists():
            _rmtree_force(dpkg / "spotify")
        (dpkg / "spotify").mkdir(parents=True)
        shutil.copy2(backend_src, dpkg / "spotify" / "Backend.qml")

        patch = repo / "patch_shell.py"
        if not patch.is_file():
            raise ToolError(f"patch script not found: {patch}")
        self.rt.run(
            [self.rt.python_bin, str(patch), str(dpkg), self.rt.spotify_ui_bin], timeout=30
        )

        # Symlink the remaining repo files so edits show up live.
        linked: list[str] = []
        for src in sorted(repo.iterdir()):
            if src.name in ("patch_shell.py", "spotify", "__pycache__"):
                continue
            if src.is_file() and src.suffix == ".qml":
                dst = dpkg / src.name
                if dst.exists() or dst.is_symlink():
                    dst.unlink()
                os.symlink(src, dst)
                linked.append(src.name)
        spotify_dir = repo / "spotify"
        for src in sorted(spotify_dir.iterdir()):
            if not src.is_file() or src.suffix != ".qml":
                continue
            if src.name == "Backend.qml":
                # patched copy stays in the overlay; dev_reload re-syncs it
                continue
            dst = dpkg / "spotify" / src.name
            if dst.exists() or dst.is_symlink():
                dst.unlink()
            os.symlink(src, dst)
            linked.append(f"spotify/{src.name}")

        shell_qml = self.overlay / "shell.qml"
        if shell_qml.is_file():
            text = shell_qml.read_text(encoding="utf-8")
            if _WATCH_FALSE in text:
                shell_qml.write_text(text.replace(_WATCH_FALSE, _WATCH_TRUE, 1), encoding="utf-8")
            elif _WATCH_TRUE not in text:
                raise ToolError("could not flip settings.watchFiles to true in overlay shell.qml")

        meta = {
            "repo": str(repo),
            "installed_tree": str(installed),
            "overlay": str(self.overlay),
            "backend_command": self.rt.spotify_ui_bin,
            "symlinked": linked,
            "backend_note": "spotify/Backend.qml is a patched copy; run dev_reload to resync after editing it",
            "synced_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        }
        self.metafile.write_text(json.dumps(meta, indent=2), encoding="utf-8")
        return meta

    def installed_diff(self) -> dict:
        repo = self._repo_assets()
        installed = self._installed_tree()
        idash = installed / "modules" / "dashboard"
        pairs = sorted(
            [p for p in repo.rglob("*.qml") if p.is_file()]
        )
        same, different, missing = [], [], []
        for src in pairs:
            rel = src.relative_to(repo)
            dst = idash / rel
            if not dst.is_file():
                missing.append(str(rel))
            elif self._sha(src) == self._sha(dst):
                same.append(str(rel))
            else:
                different.append(str(rel))
        return {
            "repo": str(repo),
            "installed": str(idash),
            "same": same,
            "different": different,
            "missing_installed": missing,
            "note": "Backend.qml is expected to differ (installed copy has @SPOTIFY_UI@ replaced).",
        }

    # ── dev process lifecycle ───────────────────────────────────────────────
    def _systemctl(self, *args, timeout: float = 25.0):
        return self.rt.run([self.rt.systemctl_bin, "--user", *args], timeout=timeout, check=False)

    def _service_state(self, unit: str = "caelestia.service") -> str:
        return self._systemctl("is-active", unit).stdout.strip() or "unknown"

    def _dev_pid(self) -> int | None:
        try:
            pid = int(self.pidfile.read_text(encoding="utf-8").strip())
        except (OSError, ValueError):
            return None
        if self._proc is not None and self._proc.pid == pid:
            return pid if self._proc.poll() is None else None
        try:
            os.kill(pid, 0)
            return pid
        except OSError:
            return None

    def _log_tail(self, lines: int = 100, from_offset: int = 0) -> str:
        try:
            data = self.logfile.read_bytes()[from_offset:]
            text = data.decode("utf-8", errors="replace")
        except OSError:
            return ""
        return "\n".join(text.splitlines()[-lines:])

    _ENV_KEYS = (
        "PATH", "NIXPKGS_QT6_QML_IMPORT_PATH", "QT_PLUGIN_PATH", "XDG_DATA_DIRS",
        "FONTCONFIG_FILE", "CAELESTIA_LIB_DIR", "CAELESTIA_XKB_RULES_PATH",
        "CAELESTIA_WALLPAPERS_DIR", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR",
        "HYPRLAND_INSTANCE_SIGNATURE", "QT_QPA_PLATFORM", "XDG_CURRENT_DESKTOP",
    )

    def _service_env(self) -> dict:
        """Environment of the running caelestia service (carries QML import paths)."""
        env = self.rt.env()
        proc = self.rt.run(
            [self.rt.systemctl_bin, "--user", "show", "caelestia.service", "-p", "MainPID", "--value"],
            timeout=5,
            check=False,
        )
        try:
            pid = int(proc.stdout.strip())
            raw = Path(f"/proc/{pid}/environ").read_bytes()
            for entry in raw.split(b"\0"):
                if b"=" not in entry:
                    continue
                key, value = entry.split(b"=", 1)
                k = key.decode(errors="replace")
                if k in self._ENV_KEYS:
                    env[k] = value.decode(errors="replace")
        except (ValueError, OSError):
            pass
        env.setdefault("QT_QPA_PLATFORM", "wayland")
        return env

    def _saved_env(self) -> dict:
        env = self.rt.env()
        try:
            saved = json.loads(self.envfile.read_text(encoding="utf-8"))
            if isinstance(saved, dict):
                env.update(saved)
        except (OSError, json.JSONDecodeError):
            pass
        return env

    def _spawn(self, env: dict | None = None) -> tuple[subprocess.Popen, int]:
        self.root.mkdir(parents=True, exist_ok=True)
        if env is None:
            env = self._saved_env()
        envfile_payload = {k: env[k] for k in self._ENV_KEYS if k in env}
        self.envfile.write_text(json.dumps(envfile_payload, indent=2), encoding="utf-8")
        offset = self.logfile.stat().st_size if self.logfile.exists() else 0
        with open(self.logfile, "ab") as logfh:
            proc = subprocess.Popen(
                [self.rt.quickshell_bin, "-p", str(self.overlay)],
                stdin=subprocess.DEVNULL,
                stdout=logfh,
                stderr=subprocess.STDOUT,
                start_new_session=True,
                env=env,
            )
        self._proc = proc
        self.pidfile.write_text(str(proc.pid), encoding="utf-8")
        return proc, offset

    def _wait_ready(self, proc: subprocess.Popen, offset: int, timeout: float = 20.0) -> tuple[bool, str]:
        deadline = time.time() + timeout
        while time.time() < deadline:
            tail = self._log_tail(60, offset)
            if proc.poll() is not None:
                return False, f"dev shell exited (code {proc.returncode}): {tail[-2000:]}"
            if "Configuration Loaded" in tail:
                return True, tail
            time.sleep(0.3)
        return False, self._log_tail(60, offset)

    def start(self) -> dict:
        self.rt.gate("allowDevShell")
        if self._dev_pid():
            raise ToolError(f"dev shell already running (pid {self._dev_pid()})")
        synced = False
        if not (self.overlay / "shell.qml").is_file():
            self.sync_overlay()
            synced = True
        service_active = self._service_state() == "active"
        dev_env = self._service_env()
        state = self._read_state()
        state.update({
            "service_was_active": service_active,
            "started_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        })
        if service_active:
            self._systemctl("stop", "caelestia.service")
            deadline = time.time() + 15
            while time.time() < deadline and self._service_state() == "active":
                time.sleep(0.3)
        proc, offset = self._spawn(dev_env)
        state["pid"] = proc.pid
        self._write_state(state)
        ready, tail = self._wait_ready(proc, offset)
        if proc.poll() is not None:
            self._write_state({})
            raise ToolError(tail)
        return {
            "pid": proc.pid,
            "ready": ready,
            "log_file": str(self.logfile),
            "overlay": str(self.overlay),
            "synced_overlay": synced,
            "service_stopped": service_active,
            "log_tail": tail[-2000:],
        }

    def _kill_dev(self) -> bool:
        pid = self._dev_pid()
        if not pid:
            return False
        proc = self._proc if self._proc is not None and self._proc.pid == pid else None
        try:
            os.killpg(os.getpgid(pid), signal.SIGTERM)
        except OSError:
            try:
                os.kill(pid, signal.SIGTERM)
            except OSError:
                pass
        deadline = time.time() + 6
        while time.time() < deadline:
            if proc is not None:
                if proc.poll() is not None:
                    break
            else:
                try:
                    os.kill(pid, 0)
                except OSError:
                    break
            time.sleep(0.2)
        else:
            try:
                os.killpg(os.getpgid(pid), signal.SIGKILL)
            except OSError:
                pass
            if proc is not None:
                try:
                    proc.wait(timeout=2)
                except (subprocess.TimeoutExpired, OSError):
                    pass
        if proc is not None:
            self._proc = None
        try:
            self.pidfile.unlink()
        except OSError:
            pass
        return True

    def stop(self) -> dict:
        self.rt.gate("allowDevShell")
        killed = self._kill_dev()
        state = self._read_state()
        restore = bool(state.get("service_was_active", True))
        self._write_state({})
        service_active = False
        if restore:
            self._systemctl("start", "caelestia.service")
            deadline = time.time() + 25
            while time.time() < deadline:
                if self._service_state() == "active":
                    service_active = True
                    break
                time.sleep(0.4)
        else:
            service_active = self._service_state() == "active"
        return {
            "killed": killed,
            "service_restored": restore,
            "service_active": service_active,
            "service_state": self._service_state(),
        }

    def status(self) -> dict:
        pid = self._dev_pid()
        meta = {}
        if self.metafile.is_file():
            try:
                meta = json.loads(self.metafile.read_text(encoding="utf-8"))
            except json.JSONDecodeError:
                pass
        return {
            "dev_running": pid is not None,
            "pid": pid,
            "overlay_exists": (self.overlay / "shell.qml").is_file(),
            "overlay": str(self.overlay),
            "log_file": str(self.logfile),
            "service_state": self._service_state(),
            "state": self._read_state(),
            "overlay_meta": meta,
            "recent_errors": [l for l in self._log_tail(150).splitlines() if QML_ERROR_RE.search(l)][-15:],
        }

    def logs(self, *, lines: int = 120, filter: str = "all") -> dict:
        text = self._log_tail(int(lines))
        rows = text.splitlines()
        if filter == "errors":
            rows = [l for l in rows if QML_ERROR_RE.search(l)]
        elif filter != "all":
            raise ToolError("filter must be 'all' or 'errors'")
        return {"log_file": str(self.logfile), "lines": rows, "count": len(rows)}

    def reload(self, mode: str = "touch") -> dict:
        self.rt.gate("allowDevShell")
        repo = self._repo_assets()
        if mode not in ("touch", "restart", "sync"):
            raise ToolError("mode must be one of: touch, restart, sync")
        if mode == "sync":
            self.sync_overlay()
            mode = "restart"
        if mode == "touch":
            now = time.time()
            touched = 0
            for p in list(repo.rglob("*.qml")):
                try:
                    os.utime(p, (now, now))
                    touched += 1
                except OSError:
                    pass
            return {"mode": "touch", "touched_files": touched, "dev_running": self._dev_pid() is not None}
        pid = self._dev_pid()
        if not pid:
            res = self.start()
            res["mode"] = "restart"
            return res
        self._kill_dev()
        proc, offset = self._spawn()
        ready, tail = self._wait_ready(proc, offset)
        if proc.poll() is not None:
            raise ToolError(tail)
        return {"mode": "restart", "pid": proc.pid, "ready": ready, "log_file": str(self.logfile), "log_tail": tail[-1500:]}

    def promote(self) -> dict:
        repo = Path(self.rt.spotify_repo)
        git = ["git", "-C", str(repo)]
        status = self.rt.run([*git, "status", "--porcelain"], timeout=10, check=False).stdout.strip()
        head = self.rt.run([*git, "log", "-1", "--oneline"], timeout=10, check=False).stdout.strip()
        return {
            "repo": str(repo),
            "head": head,
            "dirty": status.splitlines() if status else [],
            "steps": [
                "commit + push the verified QML in the spotify-playlist-manager repo",
                "cd ~/nixos-config && nix flake update spotify-playlist-manager",
                "rebuild the desktop host (nixos-rebuild switch / nix run)",
                "systemctl --user restart caelestia.service (or caelestia shell -r)",
                "re-run ui_snapshot to confirm the packaged build matches the dev result",
            ],
            "note": "dev_promote never commits, pushes, or rebuilds.",
        }

    def qml_probe(
        self,
        *,
        qml: str,
        timeout: float = 10.0,
        offscreen: bool = True,
        shell_base: bool = True,
        extra_env: dict | None = None,
    ) -> dict:
        if not qml or not qml.strip():
            raise ToolError("qml is required")
        probe_root = Path(self.rt.probe_dir)
        probe_root.mkdir(parents=True, exist_ok=True)
        d = probe_root / f"probe-{int(time.time() * 1000)}"
        d.mkdir(parents=True)
        (d / "shell.qml").write_text(qml, encoding="utf-8")
        if shell_base:
            tree = self._installed_tree()
            for name in ("modules", "components", "services", "utils"):
                src = tree / name
                if src.exists():
                    os.symlink(src, d / name)
        env = self._service_env()
        if "NIXPKGS_QT6_QML_IMPORT_PATH" not in env and self.envfile.is_file():
            env = self._saved_env()
        if offscreen:
            env["QT_QPA_PLATFORM"] = "offscreen"
        if extra_env:
            env.update({str(k): str(v) for k, v in extra_env.items()})
        argv = [self.rt.quickshell_bin, "-p", str(d)]
        try:
            proc = subprocess.run(
                argv, capture_output=True, text=True, timeout=float(timeout), env=env
            )
            rc, out, err, timed_out = proc.returncode, proc.stdout, proc.stderr, False
        except subprocess.TimeoutExpired as exc:
            out = exc.stdout.decode() if isinstance(exc.stdout, bytes) else (exc.stdout or "")
            err = exc.stderr.decode() if isinstance(exc.stderr, bytes) else (exc.stderr or "")
            rc, timed_out = None, True
        logs = (out + ("\n" + err if err else "")).strip()
        return {
            "dir": str(d),
            "argv": argv,
            "offscreen": offscreen,
            "timed_out": timed_out,
            "exit_code": rc,
            "logs": logs[-8000:],
            "qml_errors": [l for l in logs.splitlines() if QML_ERROR_RE.search(l)],
        }
