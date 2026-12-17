#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

mode="${1:-run}"
case "$mode" in
  build|run) ;;
  *) printf 'Usage: %s [build|run]\n' "$0" >&2; exit 2 ;;
esac

if [[ "$mode" == run && "${NACRE_DEV_LOCK_HELD:-}" != 1 ]]; then
  lock_dir="$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)"
  # Share the lock across checkouts in the same macOS user session.
  exec /usr/bin/lockf -k -t 0 "${lock_dir%/}/nacre-dev.lock" \
    /usr/bin/env NACRE_DEV_LOCK_HELD=1 "$BASH" "$PWD/scripts/macos.sh" run
fi

configuration=debug
if [[ "$mode" == build ]]; then configuration=release; fi

npm run build
swift build --configuration "$configuration" --explicit-target-dependency-import-check error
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
  const bundleIDs = [bundleID, "com.ssbun.nacre", "com.linguamark.reader"];
  const workspace = $.NSWorkspace.sharedWorkspace;
  const files = $.NSFileManager.defaultManager;
  const requested = new Set();
  const deadline = Date.now() + 10000;

  function isNacre(app) {
    const identifier = ObjC.unwrap(app.bundleIdentifier) || "";
    const executable = ObjC.unwrap(app.executableURL.lastPathComponent);
    const name = ObjC.unwrap(app.localizedName);
    if (bundleIDs.some(id => identifier === id || identifier.startsWith(`${id}.`))) {
      return executable === "Nacre" || name === "Nacre";
    }
    if (executable !== "Nacre") return false;

    const bundle = ObjC.unwrap(app.bundleURL.path);
    if (bundle && files.fileExistsAtPath(`${bundle}/Contents/Resources/Reader/index.html`) &&
        files.fileExistsAtPath(`${bundle}/Contents/Resources/Reader/main.js`)) return true;

    const path = ObjC.unwrap(app.executableURL.path) || "";
    return !identifier && /\/\.build\/(?:[^/]+\/)?(?:debug|release)\/Nacre$/.test(path);
  }

  for (;;) {
    const apps = workspace.runningApplications;
    const running = [];
    for (let index = 0; index < apps.count; index++) {
      const app = apps.objectAtIndex(index);
      if (isNacre(app)) running.push(app);
    }
    if (running.length === 0) return;
    if (Date.now() >= deadline) {
      const pids = running.map(app => app.processIdentifier).join(", ");
      throw new Error(`Timed out waiting for Nacre to quit (PIDs: ${pids}).`);
    }
    for (const app of running) {
      const pid = app.processIdentifier;
      if (requested.has(pid)) continue;
      requested.add(pid);
      app.terminate;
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
