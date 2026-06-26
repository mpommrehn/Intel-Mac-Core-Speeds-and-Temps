#!/bin/bash
# Stress-test helper snapshot IPC (upgrade / leak / stability).
# Requires helper running (grant admin in app first).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BIN="${1:-$ROOT/build/CPUCoresSpeed.app/Contents/MacOS/CPUCoresSpeed}"
ITERS="${HELPER_STRESS_ITERS:-1000}"

if [[ ! -x "$APP_BIN" ]]; then
    echo "error: app binary not found at $APP_BIN" >&2
    exit 1
fi

echo "==> Helper upgrade stress: $ITERS snapshot fetches"
"$APP_BIN" --helper-stress="$ITERS"
echo "Helper upgrade stress OK"