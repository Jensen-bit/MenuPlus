#!/bin/bash
# Builds "Menu+.app" and installs it into /Applications (or ~/Applications).
# Usage:  ./build.sh            build, install and open
#         ./build.sh --no-install   only build into ./build
set -euo pipefail
cd "$(dirname "$0")"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "This builds a Mac app, so run it on your Mac."; exit 1
fi
if ! command -v swift >/dev/null 2>&1; then
  echo "Swift isn't installed yet. Run this, accept the prompt, then run ./build.sh again:"
  echo "    xcode-select --install"
  exit 1
fi

echo "› Compiling (first build takes a minute)…"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/MenuPlus"

APP="build/Menu+.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MenuPlus"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -d Resources/AppIcon.iconset ]]; then
  iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" || true
fi

echo "› Signing for this Mac…"
codesign --force --deep --sign - --identifier local.menuplus.app "$APP"

if [[ "${1:-}" == "--no-install" ]]; then
  echo "✓ Built: $APP"; exit 0
fi

pkill -x MenuPlus 2>/dev/null || true
if [[ -w /Applications ]]; then DEST="/Applications"; else DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
rm -rf "$DEST/Menu+.app"
cp -R "$APP" "$DEST/"

# Each build gets a new signature, so macOS's old Accessibility entry no longer matches it.
# Clear the stale entry so the new build asks fresh instead of showing a switch that is "on" but ignored.
tccutil reset Accessibility local.menuplus.app >/dev/null 2>&1 || true

echo "✓ Installed to $DEST/Menu+.app"
open "$DEST/Menu+.app"
echo
echo "Look for the grid icon in your menu bar."
echo "When macOS asks, open System Settings → Privacy & Security → Accessibility and turn on Menu+."
echo "Menu+ notices within a couple of seconds; no restart needed."
