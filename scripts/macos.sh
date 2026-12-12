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
  bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' macOS/Info.plist)"
  /usr/bin/osascript -l JavaScript - "$bundle_id" <<'JXA'
ObjC.import("AppKit");

function run([bundleID]) {
  const runningApps = () => $.NSRunningApplication.runningApplicationsWithBundleIdentifier(bundleID);
  const apps = runningApps();
  for (let index = 0; index < apps.count; index++) {
    apps.objectAtIndex(index).terminate;
  }

  const deadline = Date.now() + 10000;
  while (runningApps().count > 0) {
    if (Date.now() >= deadline) {
      throw new Error(`Timed out waiting for ${bundleID} to quit.`);
    }
    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.1));
  }
}
JXA
fi
mkdir -p "$contents/MacOS" "$contents/Resources/Reader"
install -m 755 "$binary" "$contents/MacOS/Nacre"
install -m 644 macOS/Resources/AppIcon.icns "$contents/Resources/AppIcon.icns"
install -m 644 macOS/Resources/StatusIconTemplate*.png "$contents/Resources/"
rsync -a macOS/Resources/*.lproj "$contents/Resources/"
cp macOS/Info.plist "$contents/Info.plist"
version="$(node -p 'require("./package.json").version')"
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $version" "$contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $version" "$contents/Info.plist"
rsync -a --delete dist/ "$contents/Resources/Reader/"
plutil -lint "$contents/Info.plist"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
if [[ "$mode" == run ]]; then
  open -n "$app"
fi
printf '%s\n' "$app"
