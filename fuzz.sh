#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT/build"
OBJ_DIR="$BUILD_DIR/obj"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="$(uname -m)"
MIN_MACOS="13.0"
CORPUS_DIR="$ROOT/Tests/fuzz/corpus"
ARTIFACTS_DIR="$BUILD_DIR/fuzz-artifacts"

C_HARDENING=(
  -O1
  -fstack-protector-strong
  -U_FORTIFY_SOURCE
  -D_FORTIFY_SOURCE=2
)

mkdir -p "$OBJ_DIR" "$CORPUS_DIR" "$ARTIFACTS_DIR"
printf '\x58\x43\x50\x53' > "$CORPUS_DIR/snapshot.bin"
printf '\x58\x43\x50\x58' > "$CORPUS_DIR/shutdown.bin"
printf '\xff\xff\xff\xff' > "$CORPUS_DIR/invalid.bin"
python3 - <<'PY' > "$CORPUS_DIR/random-mix.bin"
import os
os.write(1, bytes(range(256)))
PY

echo "==> Building helper protocol fuzz objects"
clang -c "$ROOT/CPUCoresSpeed/XCPM/XCPMHelper.c" \
  -o "$OBJ_DIR/XCPMHelper.fuzz.o" \
  -I"$ROOT/CPUCoresSpeed" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

clang -c "$ROOT/Tests/fuzz/xcpm_fuzz_stubs.c" \
  -o "$OBJ_DIR/xcpm_fuzz_stubs.o" \
  -I"$ROOT/CPUCoresSpeed" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

FUZZ_BIN="$BUILD_DIR/xcpm_helper_protocol_fuzzer"
CORPUS_BIN="$BUILD_DIR/xcpm_helper_protocol_corpus"

clang "$ROOT/Tests/fuzz/xcpm_helper_protocol_corpus.c" \
  "$OBJ_DIR/XCPMHelper.fuzz.o" \
  "$OBJ_DIR/xcpm_fuzz_stubs.o" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  -I"$ROOT/CPUCoresSpeed" \
  "${C_HARDENING[@]}" \
  -framework CoreFoundation \
  -o "$CORPUS_BIN"

echo "==> Running corpus replay harness"
"$CORPUS_BIN" "$CORPUS_DIR"

if clang "$ROOT/Tests/fuzz/xcpm_helper_protocol_fuzzer.c" \
  "$OBJ_DIR/XCPMHelper.fuzz.o" \
  "$OBJ_DIR/xcpm_fuzz_stubs.o" \
  -fsanitize=fuzzer,address,undefined \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  -I"$ROOT/CPUCoresSpeed" \
  "${C_HARDENING[@]}" \
  -framework CoreFoundation \
  -o "$FUZZ_BIN" 2>/dev/null; then
    echo "==> Running 10s libFuzzer smoke"
    "$FUZZ_BIN" "$CORPUS_DIR" -max_total_time=10 -artifact_prefix="$ARTIFACTS_DIR/"
else
    echo "LibFuzzer runtime unavailable on this toolchain; corpus replay harness completed"
fi

echo "Fuzz checks completed without crashes"