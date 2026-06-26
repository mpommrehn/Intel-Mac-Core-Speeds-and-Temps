#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$1"
HELPER_LABEL="com.markpommrehn.CPUCoresSpeedHelper"
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
ENTITLEMENTS="$ROOT/CPUCoresSpeed/Helper/CPUCoresSpeed.entitlements"

MACOS_DIR="$APP_DIR/Contents/MacOS"
APP_BIN="$MACOS_DIR/CPUCoresSpeed"
HELPER_SERVICE_DIR="$APP_DIR/Contents/Library/LaunchServices/$HELPER_LABEL"
HELPER_BIN="$HELPER_SERVICE_DIR/$HELPER_LABEL"
HELPER_INFO_SRC="$ROOT/CPUCoresSpeed/Helper/${HELPER_LABEL}-Info.plist"
HELPER_INFO_DST="$HELPER_SERVICE_DIR/Info.plist"
HELPER_LAUNCHD_SRC="$ROOT/CPUCoresSpeed/Helper/${HELPER_LABEL}.launchd.plist"
HELPER_LAUNCHD_DST="$HELPER_SERVICE_DIR/${HELPER_LABEL}.plist"
APP_INFO="$APP_DIR/Contents/Info.plist"

mkdir -p "$HELPER_SERVICE_DIR"
cp "$MACOS_DIR/CPUCoresSpeedHelper" "$HELPER_BIN"
cp "$HELPER_INFO_SRC" "$HELPER_INFO_DST"
cp "$HELPER_LAUNCHD_SRC" "$HELPER_LAUNCHD_DST"

sign_path() {
    local target="$1"
    local entitlements_arg=()
    if [[ -f "$ENTITLEMENTS" ]]; then
        entitlements_arg=(--entitlements "$ENTITLEMENTS")
    fi
    codesign --force --sign "$SIGN_IDENTITY" "${entitlements_arg[@]}" --timestamp=none "$target"
}

# Pass 1: sign helper, then app with helper designated requirement.
sign_path "$HELPER_BIN"
cp "$HELPER_BIN" "$MACOS_DIR/CPUCoresSpeedHelper"
sign_path "$MACOS_DIR/CPUCoresSpeedHelper"
HELPER_REQ="$(codesign -d -r- "$HELPER_BIN" 2>&1 | awk -F 'designated => ' '/designated =>/{print $2; exit}')"
if [[ -z "$HELPER_REQ" ]]; then
    echo "Failed to read helper designated requirement" >&2
    exit 1
fi

/usr/libexec/PlistBuddy -c "Delete :SMPrivilegedExecutables" "$APP_INFO" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :SMPrivilegedExecutables dict" "$APP_INFO"
/usr/libexec/PlistBuddy -c "Add :SMPrivilegedExecutables:$HELPER_LABEL string $HELPER_REQ" "$APP_INFO"

sign_path "$APP_BIN"
APP_REQ="$(codesign -d -r- "$APP_BIN" 2>&1 | awk -F 'designated => ' '/designated =>/{print $2; exit}')"
if [[ -z "$APP_REQ" ]]; then
    echo "Failed to read app designated requirement" >&2
    exit 1
fi

# Pass 2: embed app requirement in helper Info.plist and re-sign helper bundle.
/usr/libexec/PlistBuddy -c "Set :SMAuthorizedClients:0 string $APP_REQ" "$HELPER_INFO_DST"
sign_path "$HELPER_BIN"

# Keep the legacy MacOS copy aligned with the blessed helper signature.
cp "$HELPER_BIN" "$MACOS_DIR/CPUCoresSpeedHelper"
sign_path "$MACOS_DIR/CPUCoresSpeedHelper"
sign_path "$APP_BIN"

echo "Signed app and embedded helper (identity: $SIGN_IDENTITY)"