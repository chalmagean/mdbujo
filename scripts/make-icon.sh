#!/bin/bash
# Renders the app icon from code and packs it into .build/AppIcon.icns.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/.build"
mkdir -p "$BUILD/modcache"

# Compile the small icon-drawing program
swiftc -swift-version 5 \
  -target arm64-apple-macos26.0 \
  -module-cache-path "$BUILD/modcache" \
  "$ROOT/scripts/IconRenderer.swift" \
  -o "$BUILD/IconRenderer"

# Draw every size into an .iconset folder, then pack it
rm -rf "$BUILD/AppIcon.iconset"
"$BUILD/IconRenderer" "$BUILD/AppIcon.iconset"
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$BUILD/AppIcon.icns"
