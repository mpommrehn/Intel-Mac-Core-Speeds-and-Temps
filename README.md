# Intel Mac Core Speeds and Temps

**Portfolio project · [mpommrehn](https://github.com/mpommrehn) · Product leader who builds**

A native macOS diagnostic for **Intel MacBook Pro** machines that answers a question Activity Monitor cannot: *Is my Mac slow because it is protecting itself from heat, saving power on light load, or both—and what should I do about it?*

Built on a **MacBookPro16,1** (Core i9-9980HK). SwiftUI + C (IOKit, SMC, privileged helper). No Electron. No discontinued Intel Power Gadget.

Internal codename: **CPUCoresSpeed**.

---

## Why this exists

I use a 2019 16" Intel MacBook Pro daily. On paper it is a fast machine. In practice it often feels like an 8080: multi-second keystroke lag, fans screaming, and no obvious explanation in the tools Apple ships.

One afternoon with 30% total CPU load and no browser tabs open, I could not type at normal speed—and the fans were already at maximum. A command-line probe showed most cores pinned around **1000 MHz** against a **2400 MHz base**. That gap between *felt* performance and *measured* clocks is the product.

**The insight:** Low clock speeds are not always bad. Modern CPUs down-clock aggressively on light load—that is healthy energy management, not a defect. Thermal throttling is different: the machine *wants* more speed under load but firmware and thermals say no. Conflating those states is why users panic, buy the wrong fixes, or blame software when the real issue is heat and power policy.

This app is **Ryzen Master–like visibility for a platform that never got it**—and a deliberate step toward explaining *why*, not just *what*.

---

## What it does

| Capability | Without admin | With privileged helper |
|------------|---------------|------------------------|
| Per-core CPU MHz (8 physical / 16 logical) | — | ✓ via `/dev/xcpm` |
| SMC temperatures (CPU, proximity, GPU) | ✓ | ✓ |
| Fan speeds (left / right) | ✓ | ✓ |
| AMD dGPU + Intel iGPU clocks & utilization | ✓ | ✓ |
| System DC / wall power estimate | ✓ | ✓ |
| Intel CPU package + iGPU power (RAPL-style) | — | ✓ via `powermetrics` |
| Performance state + actionable guidance | ✓ | ✓ (full clock context) |
| Throttle history sparklines (CPU, AMD, iGPU %) | ✓ | ✓ |
| Calibration CSV for future ML | ✓ | ✓ |

### Performance states (the product differentiator)

A heuristic classifier separates five states users actually care about:

| State | Meaning |
|-------|---------|
| **Normal** | Clocks match demand. |
| **Idle Saving** | Low clocks *because load is low*—not thermal panic. |
| **Warm** | Soft-capped; watch temps if load rises. |
| **Throttled** | High demand, low clocks—likely heat or firmware limits. |
| **Severely Throttled** | Expect typing lag and sluggish UI. |

Copy in the UI is written for humans, not kernel engineers: *"Clocks are down because load is low"* vs *"Load wants more speed but clocks stayed low."*

### Throttle history

Rolling sparklines (1 / 5 / 15 / 60 min) show CPU MHz, AMD GPU MHz, and iGPU utilization over time—so patterns like *"CPU throttled → AMD GPU drops to 30 MHz"* become visible instead of anecdotal.

### Calibration telemetry (future AI)

While monitoring, the app appends schema **v2** rows every 0.5s to:

`~/Library/Application Support/CPUCoresSpeed/calibration/telemetry-YYYY-MM-DD.csv`

~50 columns: clocks, utilization, temps, fans, power, GPU policy flags, battery context, and heuristic labels (`label_idle_saving`, `label_thermal_concern`, `label_gpu_heat_limited`) designed for supervised learning on *settings interventions*—GPU switching, Low Power Mode, fan curves—not just pretty graphs.

---

## How I built it (AI-assisted product development)

I did not hand-author 70+ files from a blank editor. I **led** the build: problem framing, acceptance criteria, UX iteration, security bar, and QA gates—with **Grok in Cursor** as implementation partner.

That workflow is intentional portfolio signal:

1. **Start from pain, not architecture** — "My Mac is sluggish; I need to know what's happening and why."
2. **Tight feedback loops** — Each prompt refined one slice: admin install reliability, layout stability, idle-save vs throttle semantics, power row, sparklines, security hardening.
3. **Ship-quality bar** — I pushed for unit tests, peer-UID verification, fuzz corpus, CI, integration scripts, and a manual checklist—not "demo code."
4. **Dogfood validation** — Compared against Macs Fan Control; reproduced the AMD-GPU-drop-when-CPU-throttles pattern; ran load tests to label calibration data.

The full prompt history—34 messages from first question to production polish—is in **[docs/AI-BUILD-LOG.md](docs/AI-BUILD-LOG.md)**. It shows *how* a product leader directs AI toward a real tool, not how a model autocompletes a toy app.

---

## Product decisions worth noting

### 1. Idle saving ≠ throttling

Early builds flagged low clocks as "throttled" even at 2–8% thread utilization. I validated against a well-cooled AMD Ryzen desktop (same idle down-clocking behavior) and reframed the product around **utilization-aware classification**—the single most important UX decision in the project.

### 2. Consolidate hyperthreads per physical core

Per-logical-core boxes duplicated information and implied independent clocks when the hardware does not scale that way. Eight physical-core cards with paired thread gauges reduced noise and matched mental models.

### 3. Reserve space for state banners

Pop-in messages ("CPU Throttled", "Fans Maxed") originally reflowed the entire layout—distracting during the exact moments users need calm guidance. Fixed-height banner slots anchor the chrome.

### 4. Power without Intel Power Gadget

Intel discontinued Power Gadget in 2023. Intel PCM exists but requires driver builds almost no Mac user will do. The app uses **`powermetrics` in a root helper** plus IORegistry for GPU power—practical, local, no third-party kernel extensions.

### 5. Minimal root surface

Only XCPM and `powermetrics` require root. Temperatures, fans, GPU metrics, and most power reads work **without admin**—reducing install friction and attack surface.

### 6. Security as a product requirement

When I asked "how impenetrable is the helper?", we did not stop at "it's root, be careful." We added peer-UID socket checks, compiler hardening, SHA256 helper trust verification, protocol fuzzing, and 23 automated tests—because a diagnostic that installs a privileged helper must earn trust.

---

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│  CPUCoresSpeed.app (SwiftUI, user session)              │
│  · UI, SMC, GPU IORegistry, battery/policy, calibration │
└──────────────────────────┬──────────────────────────────┘
                           │ Unix socket (0600)
                           │ /tmp/CPUCoresSpeed.<uid>.sock
                           │ peer-UID verified on accept
┌──────────────────────────▼──────────────────────────────┐
│  CPUCoresSpeedHelper (root)                             │
│  · /dev/xcpm per-core frequencies                       │
│  · powermetrics (CPU package / iGPU power)              │
└─────────────────────────────────────────────────────────┘
```

| Component | Role |
|-----------|------|
| `CoreFrequencyViewModel` | Sampling loop, history buffers, performance classification |
| `PerformanceStateClassifier` | Pure logic—unit tested, no UI coupling |
| `CalibrationRecorder` | Append-only daily CSV |
| `PrivilegedHelperInstaller` | SMJobBless path + ad-hoc fallback |
| `HelperSignatureVerifier` | SHA256 match embedded vs installed binary |

---

## Quality & security

| Layer | What |
|-------|------|
| **Unit tests** | 23 XCTest cases—classifier, CSV schema, policy parser, UI logic, helper security |
| **IPC hardening** | `getpeereid` verification; socket mode `0600` |
| **Build flags** | `-fstack-protector-strong`, `-D_FORTIFY_SOURCE=2` |
| **Fuzz** | Helper protocol corpus replay (+ LibFuzzer when toolchain supports it) |
| **CI** | `scripts/ci.sh`, GitHub Actions on `macos-14`, smoke + integration suites |
| **Manual QA** | [CHECKLIST.md](CHECKLIST.md)—install matrix, soak, helper stress |

```bash
./test.sh                  # unit + peer + fuzz smoke
./scripts/smoke.sh         # SMC + short calibration
./scripts/integration.sh   # broader CLI integration
./scripts/ci.sh            # full pipeline
```

With helper running: `./scripts/helper_upgrade_stress.sh` (1000+ IPC fetches).

---

## Roadmap (explicitly deferred)

- **On-device ML** — Train on calibration CSV to predict thermal vs idle-save and recommend settings (GPU switching, Low Power Mode, fan curves).
- **Signed distribution** — Developer ID + notarized helper for users outside my machine.
- **Screenshots / demo GIF** — Portfolio polish once repo is public.

---

## Build & run

```bash
./build.sh
open build/CPUCoresSpeed.app
```

Optional signing:

```bash
CODESIGN_IDENTITY="Developer ID Application: Your Name" ./build.sh
```

### Grant admin access

CPU core MHz and Intel package power need the privileged helper.

1. Open the app → **Grant Admin Access** → enter password once.
2. Helper installs to `/Library/PrivilegedHelperTools/CPUCoresSpeedHelper`.

**Without admin:** temperatures, fans, system DC/wall power, and AMD/iGPU IORegistry metrics still work.

### CLI

```bash
APP=build/CPUCoresSpeed.app/Contents/MacOS/CPUCoresSpeed

$APP --probe-smc
$APP --probe
$APP --calibration-record=300
$APP --helper-stress=1000
```

---

## Uninstall

1. Quit CPUCoresSpeed.
2. Remove helper and temp files:

```bash
sudo killall CPUCoresSpeedHelper 2>/dev/null || true
sudo rm -f /Library/PrivilegedHelperTools/CPUCoresSpeedHelper
sudo rm -f /Library/PrivilegedHelperTools/com.markpommrehn.CPUCoresSpeedHelper
rm -f /tmp/CPUCoresSpeed.* /tmp/CPUCoresSpeed-helper.log
```

Delete `~/Library/Application Support/CPUCoresSpeed/` to remove calibration telemetry.

---

## For hiring reviewers

**If you are a VP of Product or Engineering:** This is a zero-to-one tool scoped from a personal workflow failure, iterated with measurable acceptance criteria, and hardened to a bar I would ship internally—not a weekend hack.

**If you are a Principal Engineer:** The interesting bits are the classifier semantics, the minimal-privilege split, the calibration schema designed for labeled ML, and the security/test story around a root helper—not SwiftUI boilerplate.

**If you are evaluating AI-assisted building:** Read [docs/AI-BUILD-LOG.md](docs/AI-BUILD-LOG.md). The prompts show diagnosis-first troubleshooting, explicit tradeoff calls (PCM vs powermetrics), and progressive quality gates—how I use AI as a builder's accelerator while owning product judgment.

---

## License

**Public repo, proprietary code.** The repository is **public on GitHub** so hiring reviewers can browse it without access requests. The [LICENSE](LICENSE) is **all rights reserved**—not open source. Viewing for portfolio evaluation is welcome; reuse, forks that redistribute, or commercial use require written permission.

---

*Mark Pommrehn · Product Manager who Builds · Intel Mac survivor*