# CPUCoresSpeed QA Checklist

## Minimum bar (personal daily-use confidence)

Run automated:

```bash
./scripts/ci.sh
./scripts/smoke.sh
```

With helper granted in the app:

```bash
./scripts/helper_upgrade_stress.sh
```

Then manual (≈30 min):

- [ ] **Grant admin** once → monitoring starts, footer shows `v1.0 (1)`
- [ ] **Pause / Resume** → no duplicate helpers (`pgrep -l CPUCoresSpeedHelper`)
- [ ] **Kill helper recovery**: `sudo killall CPUCoresSpeedHelper` → app prompts re-grant
- [ ] **Calibration CSV**: open today’s file — 50 columns, rows append while monitoring
- [ ] **1h soak** (optional but recommended): memory stable, UI responsive, sparklines populate

---

## Automated CI (every change)

```bash
./scripts/ci.sh
```

Includes:

| Step | Script | Notes |
|------|--------|-------|
| Build | `build.sh` | signed ad-hoc helper embedded |
| Unit tests | `test.sh` | XCTest + peer + fuzz corpus |
| Integration | `scripts/integration.sh` | `--probe-smc`, `--calibration-record=5` |
| Helper stress | optional in integration | set `SKIP_HELPER_STRESS=0` when helper running |

GitHub Actions: `.github/workflows/ci.yml` (macOS runner).

---

## Integration suite

```bash
./build.sh
./scripts/integration.sh
```

| Check | Admin? |
|-------|--------|
| `--probe-smc` | No |
| `--calibration-record=5` | No (partial CPU data without helper) |
| `--probe` | Yes (helper running) |
| `--helper-stress=100` | Yes (when `SKIP_HELPER_STRESS` unset) |

Quick smoke:

```bash
./scripts/smoke.sh
```

---

## Helper upgrade / IPC stress

Requires helper running (grant admin first):

```bash
./scripts/helper_upgrade_stress.sh              # 1000 fetches
HELPER_STRESS_ITERS=5000 ./scripts/helper_upgrade_stress.sh
```

Or:

```bash
build/CPUCoresSpeed.app/Contents/MacOS/CPUCoresSpeed --helper-stress=1000
```

Pass criteria: exit 0, no failures, last package MHz printed.

---

## UI manual checklist

Automated UI logic tests: `Tests/UISmokeTests.swift` (admin prompt, sparkline gates, banner).

**Manual (5 min):**

- [ ] **Admin callout** visible when not approved; text mentions temps, fans, power
- [ ] **Grant Admin Access** → single password prompt → callout disappears
- [ ] **Throttle history**: CPU MHz, AMD MHz (if dGPU), iGPU % strips; time window picker works
- [ ] **Performance banner** appears on warm/throttle/severe (if thermally stressed)
- [ ] **Power row**: System DC, Wall Est, CPU Package (with admin), iGPU GT
- [ ] **Footer**: version `vX (build)`, calibration path while monitoring
- [ ] **Cooling row**: fan % of max, advice text

---

## Install / upgrade matrix

- [ ] Fresh install → grant admin → probe OK (`--probe`)
- [ ] Quit app, relaunch → helper still reachable or clean re-prompt
- [ ] Rebuild app, re-grant → new helper binary matches embedded hash
- [ ] Deny admin → cancel leaves app usable for SMC/power without crash

---

## Long-run / edge cases

- [ ] Sleep/wake while monitoring — metrics recover
- [ ] On battery vs AC — wall/DC and calibration `gpu_switch_*` sensible
- [ ] Low Power Mode on/off — idle-saving vs throttle labels
- [ ] High load — sparklines + performance state match feel

---

## Security / distribution (before sharing)

- [ ] Build with `CODESIGN_IDENTITY` (Developer ID)
- [ ] SMJobBless path on team-signed build
- [ ] Notarize + staple
- [ ] Helper trust check after install

---

## Uninstall

```bash
sudo killall CPUCoresSpeedHelper 2>/dev/null || true
sudo rm -f /Library/PrivilegedHelperTools/CPUCoresSpeedHelper
sudo rm -f /Library/PrivilegedHelperTools/com.markpommrehn.CPUCoresSpeedHelper
rm -f /tmp/CPUCoresSpeed.* /tmp/CPUCoresSpeed-helper.log
rm -rf ~/Library/Application\ Support/CPUCoresSpeed/calibration   # optional: remove telemetry
```