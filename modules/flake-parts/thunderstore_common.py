#!/usr/bin/env python3
"""Shared helpers for the Thunderstore CLI scripts."""

from __future__ import annotations

import importlib.util
import os
from typing import Any

HERE = os.path.dirname(os.path.abspath(__file__))


def load_api() -> Any:
    # Under `nix run` the scripts live alone in the store, so the Nix wrapper
    # points at the API module through THUNDERSTORE_API; invoked straight from
    # the repo it is a sibling file.
    path = os.environ.get("THUNDERSTORE_API") or os.path.join(HERE, "thunderstore-api.py")
    if not os.path.exists(path):
        raise SystemExit(
            f"thunderstore: cannot find thunderstore-api.py (looked at {path}); "
            f"run this through `nix run .#thunderstore-<tool>` so the wrapper can "
            f"point THUNDERSTORE_API at the store copy"
        )
    spec = importlib.util.spec_from_file_location("thunderstore_api", path)
    if spec is None or spec.loader is None:
        raise SystemExit(f"thunderstore: cannot import {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module
