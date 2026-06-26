#!/bin/bash
# Quick post-build smoke: SMC probe + short calibration capture.
# Usage: ./scripts/smoke.sh [path-to-app-binary]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BIN="${1:-$ROOT/build/CPUCoresSpeed.app/Contents/MacOS/CPUCoresSpeed}"
CAL_OUT="${SMOKE_CAL_OUT:-/tmp/CPUCoresSpeed-smoke-cal.csv}"
CAL_SECONDS="${SMOKE_CAL_SECONDS:-5}"

if [[ ! -x "$APP_BIN" ]]; then
    echo "Building app first…" >&2
    "$ROOT/build.sh"
    APP_BIN="$ROOT/build/CPUCoresSpeed.app/Contents/MacOS/CPUCoresSpeed"
fi

echo "==> Smoke: SMC thermal probe"
"$APP_BIN" --probe-smc

echo "==> Smoke: calibration capture (${CAL_SECONDS}s)"
rm -f "$CAL_OUT"
"$APP_BIN" --calibration-record="$CAL_SECONDS" --output="$CAL_OUT"
test -s "$CAL_OUT"
head -2 "$CAL_OUT"
ROW_COUNT="$(($(wc -l < "$CAL_OUT") - 2))"
echo "Calibration rows: $ROW_COUNT"

if "$APP_BIN" --probe 2>/dev/null; then
    echo "==> Smoke: CPU snapshot probe OK"
else
    echo "==> Smoke: CPU probe skipped (grant admin in app for full smoke)"
fi

echo "Smoke completed OK"