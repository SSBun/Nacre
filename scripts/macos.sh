#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

mode="${1:-run}"
case "$mode" in
  build|run) ;;
  *) printf 'Usage: %s [build|run]\n' "$0" >&2; exit 2 ;;
esac

configuration=debug
if [[ "$mode" == build ]]; then configuration=release; fi

npm run build
swift build --configuration "$configuration"
binary="$(swift build --configuration "$configuration" --show-bin-path)/Nacre"
app="$PWD/.build/Nacre.app"
if [[ "$mode" == run ]]; then
  app="$PWD/.build/debug-app/Nacre.app"
fi
contents="$app/Contents"
if [[ "$mode" == run ]]; then
  running="$(ps -axo pid=,comm= | awk -v executable="$contents/MacOS/Nacre" -v legacy="$PWD/.build/debug-app/Folio.app/Contents/MacOS/Folio" 'substr($0, index($0, $2)) == executable || substr($0, index($0, $2)) == legacy { print $1 }')"
  for pid in $running; do
    kill -TERM "$pid"
    for attempt in {1..30}; do
      if ! kill -0 "$pid" 2>/dev/null; then break; fi
      sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
      printf 'Nacre is still running at %s\n' "$app" >&2
      exit 1
    fi
  done
fi
mkdir -p "$contents/MacOS" "$contents/Resources/Reader"
install -m 755 "$binary" "$contents/MacOS/Nacre"
install -m 644 src-tauri/icons/icon.icns "$contents/Resources/AppIcon.icns"
install -m 644 macOS/Resources/StatusIconTemplate*.png "$contents/Resources/"
rsync -a macOS/Resources/*.lproj "$contents/Resources/"
cp macOS/Info.plist "$contents/Info.plist"
version="$(node -p 'require("./package.json").version')"
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $version" "$contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $version" "$contents/Info.plist"
rsync -a --delete dist/ "$contents/Resources/Reader/"
plutil -lint "$contents/Info.plist"
if [[ "$mode" == run ]]; then
  open -n "$app"
fi
printf '%s\n' "$app"
