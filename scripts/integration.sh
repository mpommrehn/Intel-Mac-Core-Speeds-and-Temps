#!/bin/bash
# Integration checks against a built app binary.
# Runs without admin where possible; optional helper tests when helper is running.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BIN="${1:-$ROOT/build/CPUCoresSpeed.app/Contents/MacOS/CPUCoresSpeed}"
CAL_OUT="${INTEGRATION_CAL_OUT:-/tmp/CPUCoresSpeed-integration-cal.csv}"
CAL_SECONDS="${INTEGRATION_CAL_SECONDS:-5}"

if [[ ! -x "$APP_BIN" ]]; then
    echo "error: app binary not found at $APP_BIN (run ./build.sh first)" >&2
    exit 1
fi

echo "==> Integration: --probe-smc (no admin required)"
"$APP_BIN" --probe-smc

echo "==> Integration: --calibration-record=${CAL_SECONDS}"
rm -f "$CAL_OUT"
"$APP_BIN" --calibration-record="$CAL_SECONDS" --output="$CAL_OUT"
test -s "$CAL_OUT"
HEADER="$(head -1 "$CAL_OUT" | tr -d '\r')"
if [[ "$HEADER" != *"schema_version"* ]]; then
    echo "error: calibration CSV missing schema header" >&2
    exit 1
fi
ROWS="$(($(wc -l < "$CAL_OUT") - 2))"
if [[ "$ROWS" -lt 1 ]]; then
    echo "error: calibration CSV has no data rows" >&2
    exit 1
fi
echo "Calibration OK ($ROWS rows)"

if "$APP_BIN" --probe 2>/dev/null; then
    echo "==> Integration: --probe (helper available)"
    "$APP_BIN" --probe

    if [[ "${SKIP_HELPER_STRESS:-}" != "1" ]]; then
        STRESS_ITERS="${HELPER_STRESS_ITERS:-100}"
        echo "==> Integration: --helper-stress=${STRESS_ITERS}"
        "$APP_BIN" --helper-stress="$STRESS_ITERS"
    fi
else
    echo "==> Integration: --probe skipped (grant admin in app to enable helper tests)"
fi

echo "Integration completed OK"