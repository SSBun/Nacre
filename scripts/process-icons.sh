#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  printf 'Usage: %s app-source.png shape-source.png output-directory\n' "$0" >&2
  exit 2
fi
app_source="$1"
shape_source="$2"
output="$3"
[[ "$(magick identify -format '%wx%h' "$app_source")" == 2048x2048 ]]
[[ "$(magick identify -format '%wx%h' "$shape_source")" == 1254x1254 ]]
mkdir -p "$output"
icon_work="$(mktemp -d "${TMPDIR:-/tmp}/nacre-process-icons.XXXXXX")"
trap 'rm -rf "$icon_work"' EXIT
export MAGICK_THREAD_LIMIT=1

# This crop and approximate rounded mask match the supplied glass panel.
magick "$app_source" -crop 1792x1792+128+128 +repage "$icon_work/panel.png"
magick "$icon_work/panel.png" -alpha extract -alpha off "$icon_work/original-alpha.png"
magick -size 1792x1792 xc:black -fill white \
  -draw 'roundrectangle 0,0,1791,1791 440,440' -alpha off "$icon_work/mask.png"
magick "$icon_work/original-alpha.png" "$icon_work/mask.png" \
  -compose Multiply -composite -alpha off "$icon_work/alpha.png"
magick "$icon_work/panel.png" "$icon_work/alpha.png" \
  -compose CopyOpacity -composite -compose Over \
  -filter Lanczos -resize 864x864 -background none -gravity center -extent 1024x1024 \
  -colorspace sRGB "PNG32:$output/app-master.png"

# Use the original alpha, not its noisy RGB, to preserve the spiral opening.
magick "$shape_source" -alpha extract -threshold 50% \
  -morphology Open Disk:4 -morphology Close Disk:3 -trim +repage -alpha off \
  "$icon_work/status-mask.png"
for scale in 1 2 3; do
  content=$((16 * scale))
  canvas=$((18 * scale))
  magick "$icon_work/status-mask.png" -filter Lanczos -resize "${content}x${content}" \
    -background black -gravity center -extent "${canvas}x${canvas}" -alpha off \
    "$icon_work/status-alpha.png"
  suffix=""
  if [[ "$scale" -gt 1 ]]; then suffix="@${scale}x"; fi
  magick -size "${canvas}x${canvas}" xc:black "$icon_work/status-alpha.png" \
    -compose CopyOpacity -composite -compose Over -colorspace sRGB \
    "PNG32:$output/StatusIconTemplate${suffix}.png"
done

for appearance in light dark; do
  background='#eeeeee'
  if [[ "$appearance" == dark ]]; then background='#202124'; fi
  magick "$output/app-master.png" -resize 512x512 -background "$background" \
    -alpha remove -alpha off "$output/app-${appearance}.png"
  if [[ "$appearance" == light ]]; then
    magick "$output/StatusIconTemplate.png" -background "$background" -alpha remove -alpha off \
      "$output/status-${appearance}-actual.png"
  else
    magick "$output/StatusIconTemplate.png" -channel RGB -evaluate set 100% +channel \
      -background "$background" -alpha remove -alpha off "$output/status-${appearance}-actual.png"
  fi
  magick "$output/status-${appearance}-actual.png" -filter point -resize 216x216 \
    "$output/status-${appearance}-enlarged.png"
done
magick "$output/app-light.png" "$output/app-dark.png" +append "$output/app-preview.png"
magick "$output/status-light-enlarged.png" "$output/status-dark-enlarged.png" +append \
  "$output/status-preview.png"
shasum -a 256 "$app_source" "$shape_source" > "$output/source-sha256.txt"
magick identify -format '%f: %m %wx%h %[channels] colorspace=%[colorspace] opaque=%[opaque]\n' \
  "$output/app-master.png" "$output"/StatusIconTemplate*.png
