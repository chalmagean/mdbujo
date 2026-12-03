#!/bin/bash
# Checks that the iPhone app's sources compile. Builds and installs nothing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="$(xcode-select -p)/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk"

# Swift needs a writable module cache
mkdir -p "$ROOT/.build/modcache-ios"

swiftc -typecheck -swift-version 5 \
  -sdk "$SDK" \
  -target arm64-apple-ios26.0 \
  -module-cache-path "$ROOT/.build/modcache-ios" \
  -parse-as-library \
  "$ROOT"/Sources/Core/*.swift \
  "$ROOT"/Sources/Shared/*.swift \
  "$ROOT"/Sources/Phone/*.swift

echo "The iPhone sources compile."
