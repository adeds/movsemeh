#!/bin/bash
# Builds build/MovseMeh.app from source. Needs Xcode Command Line Tools (Swift 5.9+).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/MovseMeh.app"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
BUILD="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 0)"
ARCH="$(uname -m)"

SWIFT_VER="$(xcrun swiftc --version 2>&1 | sed -nE 's/.*Swift version ([0-9]+)\.([0-9]+).*/\1 \2/p' | head -1)"
read -r MAJOR MINOR <<< "${SWIFT_VER:-0 0}"
if [ "$MAJOR" -lt 5 ] || { [ "$MAJOR" -eq 5 ] && [ "$MINOR" -lt 9 ]; }; then
    echo "error: Swift 5.9 or newer is needed (found ${MAJOR}.${MINOR}). Update Xcode Command Line Tools." >&2
    exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/presets"

xcrun swiftc -O -swift-version 5 \
    -target "$ARCH-apple-macos13.0" \
    -o "$APP/Contents/MacOS/MovseMeh" \
    "$ROOT"/Sources/*.swift

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$APP/Contents/Info.plist"
plutil -replace MovseMehSourceDir -string "$ROOT" "$APP/Contents/Info.plist"
cp "$ROOT"/presets/*.json "$APP/Contents/Resources/presets/"

# Ad-hoc signature: required for the bundle to run and to show up in Privacy settings.
codesign --force --sign - --identifier com.adeds.movsemeh "$APP" >/dev/null

echo "Built $APP ($VERSION, build $BUILD, $ARCH)"
