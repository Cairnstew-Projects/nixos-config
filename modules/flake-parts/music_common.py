#!/usr/bin/env python3
"""Shared helpers for the music playlist scripts."""

from __future__ import annotations

import base64
import hashlib
import os
import re
import subprocess
import tempfile

try:
    import tomllib
except ModuleNotFoundError:  # pragma: no cover
    import tomli as tomllib  # type: ignore


_SONG_KEY_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")


def validate_song_key(key: str) -> str:
    if not isinstance(key, str) or ".." in key or not _SONG_KEY_RE.fullmatch(key):
        raise ValueError(f"unsafe song key: {key!r}")
    return key


def sha256_sri(data: bytes) -> str:
    return "sha256-" + base64.b64encode(hashlib.sha256(data).digest()).decode()


def download_ytdlp(
    url: str,
    fmt: str = "ba[ext=m4a]",
    extractor_args: str | None = None,
    timeout: int = 180,
) -> bytes:
    """Run yt-dlp with the same flags/format as playlist-builder.nix."""
    extractor_args = extractor_args or "youtube:player_client=web_embedded"
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.join(tmp, "song.%(ext)s")
        cmd = [
            "yt-dlp", "--no-playlist", "--no-mtime", "--ignore-config", "--no-update",
            "-f", fmt,
        ]
        if extractor_args:
            cmd += ["--extractor-args", extractor_args]
        cmd += ["-o", out, url]
        subprocess.run(cmd, check=True, capture_output=True, timeout=timeout)
        files = [f for f in os.listdir(tmp) if f.startswith("song.")]
        if len(files) != 1:
            raise RuntimeError(f"yt-dlp produced {len(files)} files, expected 1")
        with open(os.path.join(tmp, files[0]), "rb") as fh:
            return fh.read()
