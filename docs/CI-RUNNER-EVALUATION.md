# Zeus CI Runner Platform Evaluation (December 2026)

This evaluation compares stock GitHub-hosted runners against faster third-party GitHub Actions runner platforms (**Blacksmith**, **Depot**, **WarpBuild**, and **GitHub Larger Runners**) using Zeus's measured 30-day workflow telemetry (`mysticalsin/Zeus-native`) and architectural lessons from `pingdotgg/t3code`.

## 1. Zeus 30-Day Baseline Telemetry

Extrapolating Dec 7–25 steady-state volume to 30 days on stock GitHub Actions:

| Workload | Runs / 30d | Runner Hours / 30d | Share | Equivalent Value (GitHub 2026 rates)* |
| --- | ---: | ---: | ---: | ---: |
| macOS (`macos-15`, 3 vCPU M1 / 7 GB) | ~1,309 jobs | **572.1 h** | **95.0%** | ~$2,128 / mo |
| Windows (`windows-latest`) | ~638 jobs | 20.1 h | 3.3% | ~$12 / mo |
| Linux (`ubuntu-latest`) | ~1,900+ jobs | 10.3 h | 1.7% | ~$4 / mo |
| **Total** | — | **602.5 h** | **100%** | **~$2,144 / mo** |

\*`mysticalsin/Zeus-native` is currently a public repository (`$0` billed directly on stock GitHub runners); equivalent value uses GitHub's 2026 standard rates (`$0.062/min` 3-core macOS, `$0.010/min` Windows, `$0.006/min` Linux) to compare apples-to-apples against paid platforms and private-repo economics.

### Root Cause of 79m Execution + 30–150m Queue Waits

On a passing PR run (`51667209321`), `app` spent **79m53s** on 3-core M1 `macos-15`:
- `Native build`: **27m58s** (3,690+ Swift files recompiled from scratch on every run because `actions/checkout@v4` resets mtimes).
- `All Core tests & 147 App partitions`: **49m26s** (`VoiceKeyWalkTests` 19m42s + 134 non-AppKit `ZeusAppTests` suites paying ~9.66s of `swift test` startup each = ~21m35s overhead).
- Queue wait: **30–150 minutes** because GitHub caps standard macOS concurrency at **5 runners** across the repository, while `push` + `pull_request` + `feature-map` + `mac-path` previously requested up to **6 macOS runners per single commit**.

## 2. Runner Platform Comparison (Verified December 2026)

| Platform | macOS Shape | macOS Rate | Linux Shape & Rate | Cache / Disk Model | Concurrency & Queueing | Best Fit for Zeus |
| --- | --- | --- | --- | --- | --- | --- |
| **GitHub `macos-15` (Stock)** | 3 vCPU **M1**, 7 GB RAM | `$0` public / `$0.062/min` private | 4 vCPU `$0` public / `$0.006/min` (2 vCPU) | Standard `actions/cache` (10 GB cap, tar upload/download) | Hard **5-runner macOS cap** (frequent 30–150m queues) | Baseline (free for public repos, very slow) |
| **GitHub `macos-15-xlarge` / `macos-26-xlarge`** | 5 vCPU **M2 Pro**, 14 GB RAM | **`$0.102/min`** (paid even on public repos) | Larger runners paid | Standard `actions/cache` | Higher concurrency, billed per whole minute | Moderate speedup (~1.8x), weaker value than M4 |
| **Blacksmith** *(used by `pingdotgg/t3code`)* | **6 vCPU M4 (24 GB)** or **12 vCPU M4** (`blacksmith-6vcpu-macos-26` / `12vcpu`) | **`$0.08/min`** (6 vCPU) / **`$0.16/min`** (12 vCPU); **Free OSS plan available** | 2 vCPU `$0.004/min` (scales to 32 vCPU) | **Sticky Disks** (`$0.50/GB/mo` — instant NVMe mount for `.build`/Cargo, zero tar/download) + 25 GB/wk free cache | High concurrency, bare-metal M4 Mac minis | **Top recommendation** — M4 IPC + 2x–4x cores + Sticky Disks + OSS tier |
| **Depot** | **8 vCPU M4 (20–24 GB)** (`depot-macos-26`) | **`$0.08/min`** billed per-second (`$20/mo` Developer w/ 2,000 mins; `$200/mo` Startup) | 2 vCPU `$0.006/min`, 4 vCPU `$0.012/min` | 25 GB cache included; **no disk accelerator on M4 macOS** (shared Docker cache is Depot's core strength) | Fixed macOS pool (can queue during peak hours) | Strong 8-vCPU M4 option if already using Depot; no Sticky Disks on M4 |
| **WarpBuild** | **6 vCPU M4/M5 Pro (14 GB)** or **12 vCPU (28 GB)** | **`$0.08/min`** (6 vCPU) / **`$0.16/min`** (12 vCPU), `$0` base fee | 2 vCPU `$0.003/min` | Built-in fast cache (Linux), standard cache on macOS | High concurrency, pure pay-as-you-go | Strong pay-as-you-go runner-up with no monthly platform fee |

> Note: GitHub's `$0.002/min` self-hosted runner platform fee applies to private repositories only (`$0` on public repos).

## 3. Projected `app` Job Wall-Clock Time & 30-Day Cost

Combining Zeus's workflow optimizations (PRs #1282–#1287) with faster Apple Silicon M4 runners:

| Configuration | `app` Cold Build | `app` Incremental Build | `app` Tests (148 partitions) | Total `app` Job (Incremental) | Est. 30d macOS Compute* | Est. 30d Paid Bill (Private / Paid) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| **Baseline** (`macos-15` M1 3-core, before PRs) | 27m58s | 27m58s | 49m26s | **79m53s** (+30–150m queue) | 572.1 h | ~$2,128 / mo |
| **Stock `macos-15` + PRs #1282–#1287** | 27m58s | ~4–7m | ~9m15s | **~15–18m** (~4.5–5.3x faster) | ~105 h | ~$390 / mo (`$0` public) |
| **Blacksmith 6-vCPU M4** + PRs #1282–#1287 | ~9–11m | **~1m30s–2m30s** | **~3m30s–4m30s** | **~6–8m** (~10–13x faster) | ~42 h | ~$202 / mo (**`$0` on OSS plan**) |
| **Blacksmith 12-vCPU M4** + PRs #1282–#1287 | ~6–7m | **~1m00s–1m30s** | **~2m30s–3m00s** | **~4–5m** (~16–20x faster) | ~26 h | ~$250 / mo |
| **Depot 8-vCPU M4** + PRs #1282–#1287 | ~8–9m | ~2–3m | ~3m00s–3m45s | **~6–8m** (~10–13x faster) | ~38 h | ~$182 / mo + `$20/mo` plan |
| **WarpBuild 6-vCPU M4/M5 Pro** + PRs #1282–#1287 | ~9–10m | ~2–3m | ~3m30s–4m30s | **~6–8m** (~10–13x faster) | ~42 h | ~$202 / mo |

\*Post-PRs #1282–#1287 steady-state volume (~288 macOS `app` runs/30d: 195 PR + 65 `main` + 28 `schedule`, plus lightweight `mac-path`).

## 4. Lessons Applied from `pingdotgg/t3code`

1. **Right-size runners per job**: Run Linux-compatible checks (`extension`, `release-scripts`, `required-checks`, and PR `feature-map`) on fast Linux runners; reserve expensive macOS Silicon strictly for native Swift/AppKit compilation and macOS test suites.
2. **Eliminate duplicate triggers & stale PR runs**: Scope `push:` to `branches: [main]` and enable `cancel-in-progress: ${{ github.event_name == 'pull_request' }}` so superseded commits release runners immediately.
3. **Avoid cache thrash**: Split `actions/cache/restore` + conditional `actions/cache/save` (and move `.build` onto Blacksmith Sticky Disks when migrating).
4. **Zero wasted archive compression**: Use `compression-level: 0` when uploading pre-compressed `.zip` preview archives.

## 5. How to Switch Runners with Zero Workflow Edits

`.github/workflows/build.yml` and `.github/workflows/windows-path.yml` read optional GitHub repository variables (`Settings -> Secrets and variables -> Actions -> Variables`) and default to stock GitHub-hosted runners when unset:

| Repository Variable | Default (Unset) | Blacksmith M4 Example | Depot M4 Example | WarpBuild Example |
| --- | --- | --- | --- | --- |
| `ZEUS_MACOS_RUNNER` | `macos-15` | `blacksmith-6vcpu-macos-26` | `depot-macos-26` | `warp-macos-15-arm64-6x` |
| `ZEUS_LINUX_RUNNER` | `ubuntu-latest` | `blacksmith-4vcpu-ubuntu-2404` | `depot-ubuntu-24.04-4` | `warp-ubuntu-latest-x64-4x` |
| `ZEUS_WINDOWS_RUNNER` | `windows-latest` | `windows-latest` | `depot-windows-2025` | `windows-latest` |
| `ZEUS_CI_DISPOSABLE_MAC_RUNNER` | *(empty)* | `1` | `1` | `1` |

### Why `ZEUS_CI_DISPOSABLE_MAC_RUNNER=1` Is Required for Third-Party macOS Runners

`qa/closed-loop/ci_motion_profile.py` and `qa/native-app-host/NativeAppTestHost.swift` temporarily toggle macOS `reduceMotion` off for `OnboardingFilmLifecycleTests` and restore it in `finally`. To guarantee a developer's local Mac or a persistent self-hosted workstation is never touched, both scripts require `GITHUB_ACTIONS == "true"` AND either:
- `RUNNER_ENVIRONMENT == "github-hosted"`, OR
- explicit opt-in `ZEUS_CI_DISPOSABLE_MAC_RUNNER == "1"` (set only for ephemeral, single-use cloud macOS VMs such as Blacksmith, Depot, or WarpBuild).

### Recommended Rollout Order

1. Merge the zero-dependency workflow/harness wins first (PRs #1282–#1287) — these alone achieve **~4.5x–5.3x** faster PR CI on free stock GitHub Actions.
2. Enroll `mysticalsin/Zeus-native` on **Blacksmith's OSS plan** (or Pay-as-you-go), set `ZEUS_MACOS_RUNNER=blacksmith-6vcpu-macos-26` and `ZEUS_CI_DISPOSABLE_MAC_RUNNER=1`, and measure one PR run (~6–8m end-to-end, **~10x–13x faster** than baseline).
3. Optionally attach a Blacksmith Sticky Disk to `.build` and `~/Library/Caches/org.swift.swiftpm` to eliminate the remaining ~60s cache restore/save overhead.
