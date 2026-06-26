# Intel Mac Core Speeds and Temps

**Portfolio project — [mpommrehn](https://github.com/mpommrehn) · Product Manager who Builds**

A native macOS monitor for **Intel MacBook Pro** class machines: live per-core CPU MHz (via XCPM), SMC temperatures and fans, AMD/iGPU metrics, throttle diagnostics with sparkline history, Intel RAPL–style package power, and calibration telemetry for future ML (idle-save vs thermal throttle).

Built on a **MacBookPro16,1** (i9-9980HK). SwiftUI + C (IOKit, SMC, privileged helper). No Electron, no discontinued Intel Power Gadget.

Internal codename: **CPUCoresSpeed**.

## Highlights (PM + builder)

- Problem: Intel Mac users can’t see *why* the machine feels slow — idle power-save vs real thermal throttle vs GPU policy.
- Solution: Ryzen-Master-like visibility using only Apple-supported and reverse-engineered local APIs.
- Security: minimal root helper, peer-UID socket checks, signed install path, unit + fuzz tests.
- Future: calibration CSV (schema v2) for modeling settings interventions (GPU switching, Low Power Mode, etc.).

## Build

```bash
./build.sh
open build/CPUCoresSpeed.app
```

Optional signing for distribution:

```bash
CODESIGN_IDENTITY="Developer ID Application: Your Name" ./build.sh
```

## Grant admin access

CPU core MHz and Intel RAPL package power need a **privileged helper** reading `/dev/xcpm`.

1. Open the app → **Grant Admin Access** → enter password once.
2. Helper installs to `/Library/PrivilegedHelperTools/CPUCoresSpeedHelper`.
3. Socket: `/tmp/CPUCoresSpeed.<uid>.sock`

**Without admin:** temperatures, fans, system DC/wall power, AMD/iGPU IORegistry metrics still work.

## CLI

```bash
APP=build/CPUCoresSpeed.app/Contents/MacOS/CPUCoresSpeed

$APP --probe-smc                    # SMC temps/fans (no admin)
$APP --probe                        # CPU snapshot (needs helper)
$APP --probe-detail
$APP --calibration-record=300       # append calibration CSV
$APP --calibration-record=60 --output=/tmp/test.csv
$APP --load-test=120 --output=/tmp/load.csv
$APP --helper-stress=1000           # 1000 helper fetches (helper must be running)
```

## Calibration CSV

While monitoring, the app appends every 0.5s to:

`~/Library/Application Support/CPUCoresSpeed/calibration/telemetry-YYYY-MM-DD.csv`

Schema v2 — clocks, util, temps, fans, power, GPU policy, heuristic labels for future ML.

## Test & CI

```bash
./test.sh                  # unit tests + peer test + fuzz smoke
./scripts/smoke.sh         # SMC + short calibration (+ probe if helper up)
./scripts/integration.sh   # integration suite
./scripts/ci.sh            # build + test + integration
```

With helper running:

```bash
./scripts/helper_upgrade_stress.sh   # 1000 snapshot IPC fetches
HELPER_STRESS_ITERS=5000 ./scripts/helper_upgrade_stress.sh
```

See [CHECKLIST.md](CHECKLIST.md) for manual QA (install matrix, soak, UI).

## Uninstall

1. Quit CPUCoresSpeed.
2. Remove helper and temp files:

```bash
sudo killall CPUCoresSpeedHelper 2>/dev/null || true
sudo rm -f /Library/PrivilegedHelperTools/CPUCoresSpeedHelper
sudo rm -f /Library/PrivilegedHelperTools/com.markpommrehn.CPUCoresSpeedHelper
rm -f /tmp/CPUCoresSpeed.* /tmp/CPUCoresSpeed-helper.log
```

Calibration logs are in `~/Library/Application Support/CPUCoresSpeed/` — delete that folder if you want telemetry removed.