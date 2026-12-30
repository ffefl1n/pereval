#!/usr/bin/env bash
# Builds HevSocks5Tunnel.xcframework (iOS / iOS Simulator / macOS / tvOS) from source.
# Requires macOS with Xcode command line tools (make, libtool, lipo, xcodebuild).
#
# Usage: Scripts/build_hev.sh [git-ref]
# Environment: HEV_VERSION (default: 2.21.0)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REF="${1:-${HEV_VERSION:-2.21.0}}"
DEST="$ROOT/Frameworks/HevSocks5Tunnel.xcframework"
REPO="https://github.com/heiher/hev-socks5-tunnel.git"

if [[ -d "$DEST" ]]; then
  echo "HevSocks5Tunnel.xcframework already present at $DEST"
  ls "$DEST"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Cloning $REPO @ $REF (with submodules)"
git clone --depth 1 --branch "$REF" --recursive "$REPO" "$WORK/hev-socks5-tunnel"

(
  cd "$WORK/hev-socks5-tunnel"
  bash build-apple.sh
)

BUILT="$WORK/hev-socks5-tunnel/HevSocks5Tunnel.xcframework"
if [[ ! -d "$BUILT" ]]; then
  echo "error: build-apple.sh did not produce HevSocks5Tunnel.xcframework" >&2
  exit 1
fi

mkdir -p "$ROOT/Frameworks"
rm -rf "$DEST"
cp -R "$BUILT" "$DEST"

echo "Installed $DEST:"
ls "$DEST"
du -sh "$DEST"
