#!/usr/bin/env bash
# Downloads the prebuilt LibXray.xcframework (cgo "apple" build) from XTLS/libXray releases.
#
# Usage: Scripts/fetch_libxray.sh [tag]
# Environment: LIBXRAY_VERSION (default: v26.12.22)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-${LIBXRAY_VERSION:-v26.12.22}}"
DEST="$ROOT/Frameworks/LibXray.xcframework"

if [[ -d "$DEST" ]]; then
  echo "LibXray.xcframework already present at $DEST"
  ls "$DEST"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

URL="https://github.com/XTLS/libXray/releases/download/${VERSION}/libxray-apple-cgo.zip"
echo "Downloading $URL"
curl -fL --retry 3 --retry-delay 3 -o "$WORK/libxray.zip" "$URL"

unzip -q "$WORK/libxray.zip" -d "$WORK/unpacked"
FOUND="$(find "$WORK/unpacked" -maxdepth 4 -type d -name 'LibXray.xcframework' -print -quit)"
if [[ -z "$FOUND" ]]; then
  echo "error: LibXray.xcframework was not found inside libxray-apple-cgo.zip" >&2
  find "$WORK/unpacked" -maxdepth 3 >&2
  exit 1
fi

mkdir -p "$ROOT/Frameworks"
rm -rf "$DEST"
cp -R "$FOUND" "$DEST"

echo "Installed $DEST:"
ls "$DEST"
du -sh "$DEST"
