#!/bin/bash
# Build, test and install Immij, or upgrade the installed copy.
#
#   scripts/install.sh               test, build, install
#   scripts/install.sh --skip-tests  build and install
#
# The new app is checked before the old one is touched, the old one goes to the Trash, and a
# failed swap is undone. Documents, palettes and settings live outside the app and are not
# touched.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
APP=/Applications/Immij.app
NEW=/Applications/.Immij-installing.app
OLD=/Applications/.Immij-previous.app
BUNDLE_ID=dev.immij.Immij
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
PLIST_BUDDY=/usr/libexec/PlistBuddy

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nerror: %s\n' "$*" >&2; exit 1; }
version() { echo "$("$PLIST_BUDDY" -c 'Print CFBundleShortVersionString' "$1/Contents/Info.plist") ($("$PLIST_BUDDY" -c 'Print CFBundleVersion' "$1/Contents/Info.plist"))"; }
check_not_running() {
  # Replacing a running app can crash it, and quitting it here could interrupt someone's work.
  if pgrep -qf "^$APP/Contents/MacOS/Immij"; then die "Immij is running. Save, quit it, and run this again."; fi
}

SKIP_TESTS=no
for arg in "$@"; do
  case $arg in
    --skip-tests) SKIP_TESTS=yes ;;
    *) die "unknown option $arg" ;;
  esac
done

cd "$ROOT"
check_not_running
for leftover in "$NEW" "$OLD"; do
  if [ -e "$leftover" ]; then die "$leftover is left from an interrupted install. Look at it, then remove or restore it."; fi
done
mkdir -p build
xcodegen generate --quiet

# Any other registered copy can be picked to open documents. Deletes nothing.
unregister_copies() {
  find "$ROOT/build" -maxdepth 7 -name Immij.app -type d -prune 2>/dev/null | while read -r copy; do
    "$LSREGISTER" -u "$copy" >/dev/null 2>&1 || true
  done
}
trap unregister_copies EXIT

if [ $SKIP_TESTS = no ]; then
  say "Testing"
  swift test --package-path Core > build/install-core-tests.log 2>&1 || die "core tests failed; see build/install-core-tests.log"
  # Its own bundle ID, so tests can't touch the real app's settings.
  xcodebuild -project Immij.xcodeproj -scheme Immij -derivedDataPath build/test IMMIJ_BUNDLE_ID=dev.immij.ImmijTest \
    test > build/install-app-tests.log 2>&1 || die "app tests failed; see build/install-app-tests.log"
fi

say "Building"
# Finder only notices changed extensions when the version changes.
xcodebuild -project Immij.xcodeproj -scheme Immij -configuration Release -derivedDataPath build \
  CURRENT_PROJECT_VERSION="$(date +%Y%m%d.%H%M%S)" build > build/install-build.log 2>&1 || die "build failed; see build/install-build.log"
BUILT=build/Build/Products/Release/Immij.app

say "Checking"
verify() {
  codesign --verify --deep --strict "$1" || die "bad signature on $1"
  [ "$("$PLIST_BUDDY" -c 'Print CFBundleIdentifier' "$1/Contents/Info.plist")" = $BUNDLE_ID ] || die "wrong bundle ID in $1"
  local part rights
  for part in "$1" "$1/Contents/PlugIns/ImmijThumbnail.appex" "$1/Contents/PlugIns/ImmijPreview.appex"; do
    rights=$(codesign -d --entitlements - "$part" 2>/dev/null) || die "can't read entitlements of $part"
    [[ $rights == *com.apple.security.app-sandbox* ]] || die "$part isn't sandboxed"
    [[ $rights != *get-task-allow* ]] || die "$part allows debugging"
  done
}
verify "$BUILT"
ditto "$BUILT" "$NEW"
if ! (verify "$NEW"); then trash "$NEW" || true; exit 1; fi

check_not_running
say "Installing"
if [ -e "$APP" ]; then
  echo "replacing $(version "$APP")"
  mv "$APP" "$OLD"
fi
if ! mv "$NEW" "$APP"; then
  if [ -e "$OLD" ]; then mv "$OLD" "$APP"; fi
  trash "$NEW" || true
  die "couldn't install; the previous version is still in place"
fi
if [ -e "$OLD" ]; then
  trash "$OLD" || echo "couldn't move the previous version to the Trash; it's at $OLD"
fi

unregister_copies
"$LSREGISTER" -f "$APP"
# Old extension processes would keep serving thumbnails; macOS restarts them on demand.
pkill -f "^$APP/Contents/PlugIns/Immij" || true

say "Installed Immij $(version "$APP")"
