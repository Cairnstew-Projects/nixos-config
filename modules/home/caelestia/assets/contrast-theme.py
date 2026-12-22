#!/usr/bin/env python3
"""Raise foreground contrast in a rendered JSON theme file.

Usage: contrast-theme.py <min-ratio> <file>

Caelestia's dynamic Material You palette is generated from the wallpaper, so
some foreground roles (muted text, comments, syntax tokens, ...) can land too
close to the surface colour for a TUI/editor to read comfortably. This helper
is deterministic: it finds the theme's `background` colour and raises any
foreground colour below the requested WCAG contrast ratio by adjusting only
its lightness in HLS space (preserving hue and saturation). Dark backgrounds
lighten toward white, light backgrounds darken toward black.

Background and border layer keys (`*background*`, `*Bg`, `border`,
`borderSubtle`, `shadow`, `scrim`) are left untouched so panels and separators
keep their intended subtlety. Only `#rrggbb` strings in JSON files are
transformed; all other content is preserved.
"""

import colorsys
import json
import os
import re
import sys
import tempfile

HEX_RE = re.compile(r"^#([0-9a-fA-F]{6})$")
SKIP_KEYS = {"border", "bordersubtle", "shadow", "scrim"}


def parse_hex(value):
    match = HEX_RE.match(value)
    if not match:
        return None
    digits = match.group(1)
    return tuple(int(digits[i : i + 2], 16) / 255 for i in (0, 2, 4))


def format_hex(rgb):
    return "#" + "".join(f"{round(max(0.0, min(1.0, c)) * 255):02x}" for c in rgb)


def luminance(rgb):
    def linear(channel):
        if channel <= 0.03928:
            return channel / 12.92
        return ((channel + 0.055) / 1.055) ** 2.4

    red, green, blue = (linear(c) for c in rgb)
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue


def contrast(first, second):
    a, b = luminance(first), luminance(second)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)


def find_background(node):
    candidates = []

    def walk(value, key=None, path=()):
        if isinstance(value, dict):
            for child_key, child in value.items():
                walk(child, child_key, path + (child_key,))
        elif isinstance(value, list):
            for index, child in enumerate(value):
                walk(child, None, path + (index,))
        elif isinstance(value, str) and key is not None and key.lower() == "background":
            rgb = parse_hex(value)
            if rgb is not None:
                candidates.append((path, rgb))

    walk(node)
    if not candidates:
        return None
    for path, rgb in candidates:
        if path[-2:] == ("theme", "background") or path == ("background",):
            return rgb
    return candidates[0][1]


def quantize(rgb):
    return tuple(round(max(0.0, min(1.0, c)) * 255) / 255 for c in rgb)


def adjust_colour(rgb, background, min_ratio):
    if contrast(rgb, background) >= min_ratio:
        return rgb

    hue, lightness, saturation = colorsys.rgb_to_hls(*rgb)
    # Move toward whichever extreme (white or black) has more contrast with the
    # background; this also handles mid-luminance backgrounds gracefully.
    target_lightness = (
        1.0
        if contrast((1.0, 1.0, 1.0), background)
        >= contrast((0.0, 0.0, 0.0), background)
        else 0.0
    )

    good = target_lightness
    bad = lightness
    # Contrast is monotonic along the lightness axis between the current colour
    # and the chosen extreme, so binary search converges deterministically.
    # Quantize to 8-bit RGB inside the loop so the written hex value itself
    # meets the threshold instead of falling a rounding step short.
    for _ in range(24):
        mid = (good + bad) / 2
        candidate = quantize(colorsys.hls_to_rgb(hue, mid, saturation))
        if contrast(candidate, background) >= min_ratio:
            good = mid
        else:
            bad = mid

    result = quantize(colorsys.hls_to_rgb(hue, good, saturation))
    if contrast(result, background) <= contrast(rgb, background):
        result = quantize(colorsys.hls_to_rgb(hue, target_lightness, saturation))
    return result


def skip_key(key):
    if key is None:
        return False
    lowered = key.lower()
    return "background" in lowered or lowered.endswith("bg") or lowered in SKIP_KEYS


def transform(node, background, min_ratio, key=None):
    if isinstance(node, dict):
        return {k: transform(v, background, min_ratio, k) for k, v in node.items()}
    if isinstance(node, list):
        return [transform(item, background, min_ratio) for item in node]
    if isinstance(node, str) and not skip_key(key):
        rgb = parse_hex(node)
        if rgb is not None:
            adjusted = adjust_colour(rgb, background, min_ratio)
            if adjusted != rgb:
                return format_hex(adjusted)
    return node


def process(path, min_ratio):
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)

    background = find_background(data)
    if background is None:
        raise ValueError(f"{path}: no '#rrggbb' background colour found")

    updated = transform(data, background, min_ratio)

    mode = os.stat(path).st_mode
    directory = os.path.dirname(os.path.abspath(path))
    fd, tmp_path = tempfile.mkstemp(prefix=".contrast-", dir=directory, text=True)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(updated, handle, indent=2, ensure_ascii=False)
            handle.write("\n")
        os.chmod(tmp_path, mode & 0o777)
        os.replace(tmp_path, path)
    finally:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)


def main():
    if len(sys.argv) < 3:
        sys.exit("usage: contrast-theme.py <min-ratio> <file>...")
    try:
        min_ratio = float(sys.argv[1])
    except ValueError:
        sys.exit(f"contrast-theme.py: invalid contrast ratio: {sys.argv[1]!r}")
    if min_ratio < 1.0 or min_ratio > 21.0:
        sys.exit(f"contrast-theme.py: contrast ratio must be between 1 and 21: {min_ratio}")

    for path in sys.argv[2:]:
        process(path, min_ratio)


if __name__ == "__main__":
    main()
