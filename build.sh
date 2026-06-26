#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="CPUCoresSpeed"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="$(uname -m)"
MIN_MACOS="13.0"

C_HARDENING=(
  -O2
  -fstack-protector-strong
  -D_FORTIFY_SOURCE=2
)

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

OBJ_DIR="$BUILD_DIR/obj"
mkdir -p "$OBJ_DIR"

clang -c "$ROOT/CPUCoresSpeed/XCPM/XCPMReader.c" \
  -o "$OBJ_DIR/XCPMReader.o" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

clang -c "$ROOT/CPUCoresSpeed/XCPM/XCPMHelper.c" \
  -o "$OBJ_DIR/XCPMHelper.o" \
  -I"$ROOT/CPUCoresSpeed" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

clang -c "$ROOT/CPUCoresSpeed/SMC/smc_io.c" \
  -o "$OBJ_DIR/smc_io.o" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

clang -c "$ROOT/CPUCoresSpeed/SMC/SMCReader.c" \
  -o "$OBJ_DIR/SMCReader.o" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

clang -c "$ROOT/CPUCoresSpeed/GPU/GPUReader.c" \
  -o "$OBJ_DIR/GPUReader.o" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}"

clang -c "$ROOT/CPUCoresSpeed/Power/SystemPowerReader.c" \
  -o "$OBJ_DIR/SystemPowerReader.o" \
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

clang "$ROOT/CPUCoresSpeed/helper_main.c" \
  "$OBJ_DIR/XCPMReader.o" \
  "$OBJ_DIR/XCPMHelper.o" \
  "$OBJ_DIR/PowermetricsReader.o" \
  -o "$MACOS_DIR/CPUCoresSpeedHelper" \
  -I"$ROOT/CPUCoresSpeed" \
  -isysroot "$SDK" \
  -arch "$ARCH" \
  -mmacosx-version-min="$MIN_MACOS" \
  "${C_HARDENING[@]}" \
  -framework IOKit \
  -framework CoreFoundation

swiftc \
  -I"$ROOT/CPUCoresSpeed" \
  "$ROOT/CPUCoresSpeed/main.swift" \
  "$ROOT/CPUCoresSpeed/CPUCoresSpeedApp.swift" \
  "$ROOT/CPUCoresSpeed/ContentView.swift" \
  "$ROOT/CPUCoresSpeed/CoreFrequencyViewModel.swift" \
  "$ROOT/CPUCoresSpeed/PerformanceStateClassifier.swift" \
  "$ROOT/CPUCoresSpeed/TelemetryFormatting.swift" \
  "$ROOT/CPUCoresSpeed/SystemPolicyParser.swift" \
  "$ROOT/CPUCoresSpeed/PrivilegedSnapshotReader.swift" \
  "$ROOT/CPUCoresSpeed/PrivilegedHelperInstaller.swift" \
  "$ROOT/CPUCoresSpeed/HelperSignatureVerifier.swift" \
  "$ROOT/CPUCoresSpeed/AppVersion.swift" \
  "$ROOT/CPUCoresSpeed/UISnapshotLogic.swift" \
  "$ROOT/CPUCoresSpeed/HelperStressSession.swift" \
  "$ROOT/CPUCoresSpeed/LoadTestSession.swift" \
  "$ROOT/CPUCoresSpeed/TelemetryCalibrationSample.swift" \
  "$ROOT/CPUCoresSpeed/SystemPolicyContext.swift" \
  "$ROOT/CPUCoresSpeed/CalibrationRecorder.swift" \
  "$OBJ_DIR/XCPMReader.o" \
  "$OBJ_DIR/XCPMHelper.o" \
  "$OBJ_DIR/SMCReader.o" \
  "$OBJ_DIR/GPUReader.o" \
  "$OBJ_DIR/SystemPowerReader.o" \
  "$OBJ_DIR/PowermetricsReader.o" \
  "$OBJ_DIR/smc_io.o" \
  -o "$MACOS_DIR/$APP_NAME" \
  -import-objc-header "$ROOT/CPUCoresSpeed/CPUCoresSpeed-Bridging-Header.h" \
  -sdk "$SDK" \
  -target "$ARCH-apple-macos$MIN_MACOS" \
  -O \
  -framework SwiftUI \
  -framework AppKit \
  -framework ServiceManagement \
  -framework Security \
  -framework IOKit \
  -framework CoreFoundation

cp "$ROOT/CPUCoresSpeed/Info.plist" "$CONTENTS_DIR/Info.plist"

/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$CONTENTS_DIR/Info.plist" 2>/dev/null || true

chmod +x "$ROOT/scripts/embed_helper_and_sign.sh"
"$ROOT/scripts/embed_helper_and_sign.sh" "$APP_DIR"

echo "Built $APP_DIR"