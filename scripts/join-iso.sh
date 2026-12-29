#!/usr/bin/env bash
# join-iso.sh — download, reassemble, and verify a split NixOS build from GitHub Releases
#
# Usage (Linux/Mac):
#   bash <(curl -sL "https://github.com/Cairnstew-Projects/nixos-config/releases/download/iso-<host>/join-iso.sh") <host>

set -euo pipefail

HOST="${1:?Usage: $0 <host>}"
[[ "$HOST" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "Error: invalid host: $HOST" >&2; exit 2; }
REPO="Cairnstew-Projects/nixos-config"
TAG="iso-${HOST}"
API_URL="https://api.github.com/repos/${REPO}/releases/tags/${TAG}"
RELEASE_PREFIX="https://github.com/${REPO}/releases/download/${TAG}/"

# --- Download ---
echo "==> Fetching asset list from: ${API_URL}"

if command -v jq &>/dev/null; then
    URLS=$(curl -fsSL "$API_URL" | jq -r '.assets[].browser_download_url')
else
    URLS=$(curl -fsSL "$API_URL" | grep -o '"browser_download_url": *"[^"]*"' | cut -d'"' -f4)
fi

if [[ -z "$URLS" ]]; then
    echo "Error: no release assets found for ${TAG}" >&2
    exit 1
fi
while IFS= read -r url; do
    if [[ "$url" != "${RELEASE_PREFIX}"* ]]; then
        echo "Error: release asset URL outside ${RELEASE_PREFIX}: ${url}" >&2
        exit 1
    fi
    asset="${url#"$RELEASE_PREFIX"}"
    if [[ ! "$asset" =~ ^[A-Za-z0-9._+-]+$ ]]; then
        echo "Error: unsafe release asset name: ${asset}" >&2
        exit 1
    fi
done <<< "$URLS"

echo "==> Downloading assets in parallel..."
while IFS= read -r url; do
    [[ -n "$url" ]] && printf '%s\0' "$url"
done <<< "$URLS" | xargs -0 -P4 -n1 curl -fsSL -O --

# --- Detect output type ---
FILE_BASE="nixos-${HOST}"
CHECKSUM_FILE=$(find . -maxdepth 1 -name "${FILE_BASE}.*.sha256" -print 2>/dev/null | head -1 || true)

if [[ -z "$CHECKSUM_FILE" ]]; then
    echo "Error: no checksum file (${FILE_BASE}.*.sha256) found" >&2
    exit 1
fi

FILE_EXT="${CHECKSUM_FILE%.sha256}"
FILE_NAME="${FILE_EXT}"

# --- Join ---
echo "==> Locating segments for: ${FILE_NAME}"
# shellcheck disable=SC2206
mapfile -t PARTS < <(find . -maxdepth 1 -name "${FILE_NAME}.part*" -type f -print 2>/dev/null | sort -V)

if [[ ${#PARTS[@]} -eq 0 ]]; then
    echo "Error: no files matching '${FILE_NAME}.part*' found in $(pwd)" >&2
    exit 1
fi

echo "    Found ${#PARTS[@]} segment(s):"
for p in "${PARTS[@]}"; do
    printf "      %s  (%s)\n" "$p" "$(du -sh "$p" | cut -f1)"
done

echo ""
echo "==> Joining segments → ${FILE_NAME}"
cat "${PARTS[@]}" > "${FILE_NAME}"
echo "    Done. Size: $(du -sh "${FILE_NAME}" | cut -f1)"

# --- Verify ---
echo ""
echo "==> Verifying SHA-256 checksum..."
if sha256sum --check "${CHECKSUM_FILE}"; then
    echo ""
    echo "==> OK — file is intact: ${FILE_NAME}"
else
    echo ""
    echo "Error: checksum mismatch!" >&2
    rm -f "${FILE_NAME}"
    exit 1
fi