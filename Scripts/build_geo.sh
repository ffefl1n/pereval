#!/usr/bin/env bash
# Builds lite geoip.dat / geosite.dat (only ru + private categories) into Resources/Geo.
#
# Optional environment overrides:
#   GEOIP_URL    - upstream geoip.dat URL      (default: v2fly/geoip latest)
#   GEOSITE_URL  - upstream geosite dat URL    (default: v2fly/domain-list-community dlc.dat)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

mkdir -p Resources/Geo .geocache

ARGS=(-out "$ROOT/Resources/Geo" -cache "$ROOT/.geocache")
if [[ -n "${GEOIP_URL:-}" ]]; then
  ARGS+=(-geoip-url "$GEOIP_URL")
fi
if [[ -n "${GEOSITE_URL:-}" ]]; then
  ARGS+=(-geosite-url "$GEOSITE_URL")
fi

(
  cd tools/geolite
  go run . "${ARGS[@]}"
)

echo "Lite geo assets:"
ls -lh Resources/Geo/geoip.dat Resources/Geo/geosite.dat
