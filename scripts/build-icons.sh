#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

icon_master="$PWD/macOS/Resources/AppIcon.png"
icon_temp="$(mktemp -d "${TMPDIR:-/tmp}/nacre-icon.XXXXXX")"
trap 'rm -rf "$icon_temp"' EXIT
iconset="$icon_temp/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  double=$((size * 2))
  sips -z "$size" "$size" "$icon_master" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$double" "$double" "$icon_master" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil --convert icns --output macOS/Resources/AppIcon.icns "$iconset"
