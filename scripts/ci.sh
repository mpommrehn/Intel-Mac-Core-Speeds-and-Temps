#!/bin/bash
# CI entry point: build, unit tests, integration (no-admin paths always).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export SKIP_FUZZ="${SKIP_FUZZ:-0}"
export SKIP_HELPER_STRESS="${SKIP_HELPER_STRESS:-1}"

echo "==> CI: build"
./build.sh

echo "==> CI: unit tests + peer + fuzz"
./test.sh

echo "==> CI: integration"
./scripts/integration.sh

echo "CI completed OK"