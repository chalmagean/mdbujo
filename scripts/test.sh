#!/bin/bash
# Compiles the Core sources together with the tests into one executable and runs it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/.build"

# Swift needs a writable module cache
mkdir -p "$BUILD/modcache"

# Compile Core + Tests into a single test runner
swiftc -swift-version 5 \
  -target arm64-apple-macos26.0 \
  -module-cache-path "$BUILD/modcache" \
  -module-name MDBujoTests \
  "$ROOT"/Sources/Core/*.swift \
  "$ROOT"/Tests/*.swift \
  -o "$BUILD/mdbujo-tests"

# Run it
"$BUILD/mdbujo-tests"
