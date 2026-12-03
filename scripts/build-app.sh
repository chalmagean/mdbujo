#!/bin/bash
# Builds MDBujo.app into ./build without Xcode or SwiftPM: just swiftc + a bundle layout.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/.build"
APP="$ROOT/build/MDBujo.app"

# Swift needs a writable module cache
mkdir -p "$BUILD/modcache"

# Compile Core + App into one optimized executable
swiftc -swift-version 5 -O \
  -target arm64-apple-macos26.0 \
  -module-cache-path "$BUILD/modcache" \
  -module-name MDBujo \
  -parse-as-library \
  "$ROOT"/Sources/Core/*.swift \
  "$ROOT"/Sources/Shared/*.swift \
  "$ROOT"/Sources/App/*.swift \
  -o "$BUILD/MDBujo"

# Lay out the .app bundle
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/MDBujo" "$APP/Contents/MacOS/MDBujo"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# App icon, generated once from code (the app still works without it)
if [ ! -f "$BUILD/AppIcon.icns" ]; then
  "$ROOT/scripts/make-icon.sh" || echo "warning: couldn't generate the app icon; continuing without it"
fi
if [ -f "$BUILD/AppIcon.icns" ]; then
  cp "$BUILD/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc signature so macOS will run it locally
codesign --force --sign - "$APP"

echo "Built $APP"
