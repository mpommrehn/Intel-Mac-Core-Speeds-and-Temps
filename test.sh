#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT/build"
OBJ_DIR="$BUILD_DIR/obj"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="$(uname -m)"
MIN_MACOS="13.0"

C_HARDENING=(
  -O2
  -fstack-protector-strong
  -D_FORTIFY_SOURCE=2
)

mkdir -p "$OBJ_DIR"

echo "==> Building C objects for tests"
clang -c "$ROOT/CPUCoresSpeed/XCPM/XCPMHelper.c" \
  -o "$OBJ_DIR/XCPMHelper.o" \
  -I"$ROOT/CPUCoresSpeed" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

clang -c "$ROOT/CPUCoresSpeed/XCPM/XCPMReader.c" \
  -o "$OBJ_DIR/XCPMReader.o" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

clang -c "$ROOT/CPUCoresSpeed/Power/PowermetricsReader.c" \
  -o "$OBJ_DIR/PowermetricsReader.o" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

echo "==> Running helper peer verification test"
clang "$ROOT/Tests/helper_peer_test.c" \
  "$OBJ_DIR/XCPMHelper.o" \
  "$OBJ_DIR/XCPMReader.o" \
  "$OBJ_DIR/PowermetricsReader.o" \
  -I"$ROOT/CPUCoresSpeed" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}" \
  -framework IOKit \
  -framework CoreFoundation \
  -o "$BUILD_DIR/helper_peer_test"

"$BUILD_DIR/helper_peer_test"

echo "==> Running Swift unit tests (XCTest via SwiftPM)"
cd "$ROOT"
swift test

if [[ "${SKIP_FUZZ:-}" != "1" ]]; then
    echo "==> Running helper protocol fuzz smoke"
    "$ROOT/fuzz.sh"
fi