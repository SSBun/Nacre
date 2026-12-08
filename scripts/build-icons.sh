#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

source_icon="$PWD/src-tauri/icons/icon.png"
icon_temp="$(mktemp -d "${TMPDIR:-/tmp}/nacre-icons.XXXXXX")"
trap 'rm -rf "$icon_temp"' EXIT
iconset="$icon_temp/AppIcon.iconset"
mkdir -p "$iconset"

for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$source_icon" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double_size=$((size * 2))
  sips -z "$double_size" "$double_size" "$source_icon" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil --convert icns --output src-tauri/icons/icon.icns "$iconset"
sips -z 256 256 "$source_icon" --out "$icon_temp/windows.png" >/dev/null
node --input-type=module - "$icon_temp/windows.png" "$PWD/src-tauri/icons/icon.ico" <<'NODE'
import { readFileSync, writeFileSync } from "node:fs";
const png = readFileSync(process.argv[2]);
const header = Buffer.alloc(22);
header.writeUInt16LE(1, 2);
header.writeUInt16LE(1, 4);
header.writeUInt16LE(1, 10);
header.writeUInt16LE(32, 12);
header.writeUInt32LE(png.length, 14);
header.writeUInt32LE(22, 18);
writeFileSync(process.argv[3], Buffer.concat([header, png]));
NODE
printf 'Generated Nacre icons: PNG, ICNS, ICO\n'
