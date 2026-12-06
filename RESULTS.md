# Swarm VM test report

Linux cloud VM only. No Totos Mac, no Mac I/O, no login prompts. One heavy suite at a time.

Swift: **6.2.4** (`swift-6.2.4-RELEASE`, `x86_64-unknown-linux-gnu`), the Swift release that matches Xcode 26.3.

Each tip:

```sh
./tools/check.sh development --jobs 8 --timeout 1800 --output /tmp/zeus-development-<pr>-<sha>
```

That is the portable development gate. Native fixtures stay not-run. macOS `swift test` / `xcodebuild` / UI are unmeasured.

Soft Digests are void and are not evidence. **#754 is HOLD and is never merged.** This run does not merge. Tip-exact GitHub `macos-15` (`app` and `feature-map`) is Hydra’s merge gate. A Linux `./tools/check.sh development` exit 1 caused only by Darwin-only groups is a Linux-host limitation. It is not a passing result, and it does not authorize a merge.

GitHub `app` and `feature-map` run on `macos-15`. On the tips checked so far they were **QUEUED**. They were not started or cancelled from this VM.

Linux-host limitations (same sources as `main`; not counted as a pass, and not treated as a PR regression):

| Suite | What Linux cannot do |
| --- | --- |
| portable-equaliser | `import Darwin` and `os_unfair_lock` in `EqualiserDSP.swift` |
| portable-mac-utilities, portable-pocket-jarvis | `UsageLimits.swift` uses Darwin `autoreleasepool` and pointer types |
| portable-socket-safety | Peer-signature tests need a Darwin audit token (`peer executable unknown`) |
| portable-bridge-transport | `PeerSigning.captureOwnIdentity()` is compiled only with `canImport(Darwin)` |

Separate from those limits: closed-loop selftests can be unittest OK (518) while the strict parser rejects 6 lines that print a diagnostic on the same line as `... ok`. `portable-pointing` fails to compile on tips that do not contain the #947 ring-file fix. Those are recorded as measured failures, not as passes.

## #947 — not READY_TO_MERGE

https://github.com/mysticalsin/Zeus-native/pull/947

- Branch: `cursor/tesla-fly-explain-draw-2564`
- Tip remasured: `7d16d28d90014a2cc76d4dde9499ea25d0bad4ec`
- Gate: **failed**, exit 1, ended 2026-12-06T00:48:53Z
- Evidence: `/tmp/zeus-development-947-7d16d28d`
- GitHub: release-scripts SUCCESS, extension SUCCESS, app QUEUED, feature-map QUEUED, merge state UNSTABLE

| Suite | Tests | Result |
| --- | ---: | --- |
| portable-voice-visual | 13 | passed |
| portable-pointing | 285 | passed (was a compile failure on `ccb12f52`) |
| portable-explain-showcase | 1227 | passed |
| portable-explanation | 183 | passed |
| portable-scribe | 452 | passed |
| portable-regressions | 172 | passed |
| plus the other portable passes listed in the PR comment | | passed |
| closed-loop-selftests | 518 unittest OK | parser rejected the log |
| equaliser, mac-utilities, pocket-jarvis, socket-safety, bridge-transport | | failed, Linux/Darwin limits above |

`7d16d28d` adds `PointingRingFallback.swift` to the portable pointing package and teaches `screenTextGuide` to accept OCR ids. Secrets and non-point asks still return nil. Comment is on the PR.

Earlier run of `ccb12f52` is superseded by this remasure. Pointing did not compile there.

## #948 — not READY_TO_MERGE

https://github.com/mysticalsin/Zeus-native/pull/948

- Branch: `cursor/speech-cue-clock-102e`
- Tip tested: `c8ea5baa8b6310686157394fe49147cbf567ab8d` (moved past `bc2298e6` before the run)
- Gate: **failed**, exit 1, ended 2026-12-06T00:39:45Z
- Evidence: `/tmp/zeus-development-948-c8ea5baa8b63`
- GitHub: release-scripts SUCCESS, extension SUCCESS, app QUEUED, feature-map QUEUED, merge state UNSTABLE

**portable-speech-cues passed, 30 tests.** explain-showcase 1226 passed. Pointing still fails to compile on this branch because it does not contain the #947 ring-file fix. The shared Linux/Darwin failures and the selftest parser miss are the same shape as #947. Comment is on the PR.

## #949 — not READY_TO_MERGE

https://github.com/mysticalsin/Zeus-native/pull/949

- Branch: `cursor/heyclicky-walkthrough-policy-7e67`
- Tip tested: `5d7cfb43a4202bc906d111f4af6800b7306fafb2`
- Gate: **failed**, exit 1, ended 2026-12-06T00:56:52Z
- Evidence: `/tmp/zeus-development-949-5d7cfb43a420`
- GitHub: release-scripts SUCCESS, extension SUCCESS, app QUEUED, feature-map QUEUED, merge state UNSTABLE

**portable-assistant-guidance passed, 58 tests.** explain-showcase 1226 passed. Pointing still fails to compile (no #947 ring-file fix on this branch). Shared Linux/Darwin failures and the selftest parser miss match #947. Mac jobs were not touched.

## #950 — not merged

https://github.com/mysticalsin/Zeus-native/pull/950

- Branch: `cursor/roadster-visual-fixture-ff7e`
- Tip tested: `24b05886b8e030ef778ca078690c8e2fca624c03`
- Gate: **failed**, exit 1, ended 2026-12-06T01:04:31Z
- Evidence: `/tmp/zeus-development-950-24b05886b8e0`

**portable-roadster-visuals passed, 11 tests.** explanation 183 passed. explain-showcase 1226 passed. The same Linux/Darwin failures and the pointing compile gap block the gate. Not merged.

## #951 — measured, not merged

https://github.com/mysticalsin/Zeus-native/pull/951

- Branch: `cursor/composer-outline-fixture-84b8`
- Tip: `7dd55690906da484efd1accdab603a3661c6e125`
- Gate: **exit 1**, ended 2026-12-06T01:12:02Z
- Evidence: `/tmp/zeus-development-951-7dd55690906d`

This tip does not add a portable group. The composer outline sources are not selected by `prepare.py`, so those new tests are **unmeasured** on Linux. Shared portable groups that this PR does not change passed (explain-showcase 1226, explanation 183, scribe 452, regressions 172, and the rest of the passing list). `portable-pointing` failed to compile. Darwin-only suites are Linux-host limitations, not passes. Not merged.

## #952 — measured at `a3209674`, not merged

https://github.com/mysticalsin/Zeus-native/pull/952

- Branch: `cursor/claude-code-full-card-86a7`
- Tip: `a3209674fb330d2644b8b823f599e7a5438815fc` (`fix(qa): move the Claude Code card regression to REG-1101`)
- Gate: **exit 1**, ended 2026-12-06T01:19:31Z
- Evidence: `/tmp/zeus-development-952-a3209674fb33`

No PR-owned portable group. `AgentPeekCardLayout` tests are not in the portable package, so they are **unmeasured** here. Passing shared groups match #951's counts (2441 tests in groups that passed). Pointing failed to compile. Darwin-only suites are Linux-host limitations, not passes. Not merged.

## #953 — measured, not merged

https://github.com/mysticalsin/Zeus-native/pull/953

- Tip: `0c750cd0796f79d1bf1a619f5d884a24e490337a`
- Gate: **exit 1**, ended 2026-12-06T01:27:11Z
- Evidence: `/tmp/zeus-development-953-0c750cd0796f`

**portable-assistant-delivery passed, 43 tests.** regressions on this tip passed 179 (the shared count on earlier tips was 172). Pointing failed to compile. Darwin-only suites are Linux-host limitations, not passes. Not merged.

## Current tips still to measure

These branch tips moved after the earlier runs. They are not counted as measured until a suite finishes on that SHA.

| PR | Current tip | Previous measured tip |
| --- | --- | --- |
| #947 | `37ed29bbbd4d96632014411d97fa325360916ca5` | `7d16d28d` |
| #948 | `f1f9c5fd426237c374c0eadbcbb75cd3d7f00c87` | `c8ea5baa` |
| #956 | `36d407daed0b9b3c7ace151e269d0eb504537a28` | not yet run |
| #957 | `55d77ae2859a23de0260cf9ca56d80b956ec707b` | not yet run |

## #954 — measured at `f42722c8`, not merged

https://github.com/mysticalsin/Zeus-native/pull/954

- Tip: `f42722c856386daed79e7ed96d28796fcb7f14a9` (`fix(whiteboard): drop empty text and return a cancelled drag`)
- This is the current tip and is newer than `45a632db`.
- Gate: **exit 1**, ended 2026-12-06T01:34:42Z
- Evidence: `/tmp/zeus-development-954-f42722c85638`

**portable-whiteboard-tools passed, 18 tests.** regressions passed 179.

`portable-wiki-export` is **not** a Darwin-only limit and is **not** a pass. The process exited with signal 11 while `MCPPipeIO.writeNow` was on a stack. Several export tests had already passed; the suite did not finish. Pointing failed to compile. Darwin-only suites remain Linux-host limitations. Not merged.

## #955 — measured at `8caec916`, not merged

https://github.com/mysticalsin/Zeus-native/pull/955

- Tip: `8caec916bdf91a46b09e23fca6c1edb3fc971654`
- Gate: **exit 1**, ended 2026-12-06T01:42:21Z
- Evidence: `/tmp/zeus-development-955-8caec916bdf9`

**portable-assistant-surface passed, 35 tests.** `portable-pointing` passed, 285 tests. `portable-wiki-export` passed, 35 tests. The gate still exits 1 because closed-loop selftests hit the strict log parser and the five Darwin-only suites are Linux-host limitations. Those Darwin results are not passes. Not merged.

## #956 — tip `36d407da` did not run suites

https://github.com/mysticalsin/Zeus-native/pull/956

- Tip: `36d407daed0b9b3c7ace151e269d0eb504537a28`
- Gate: **exit 1** in about one second, 2026-12-06T01:42:22Z, **0 tests**
- Evidence: `/tmp/zeus-development-956-36d407daed0b`
- Error: `orphan checker not used by feature map`

`portable-whiteboard-overlay` is declared as a check and is not referenced by any feature obligation, so the runner stops before any portable suite. This is not a Darwin-only limitation and it is not a pass. Not merged.

## Still running

#957 is in progress on `0530bdb3ec6b6aee8c451e566d5fce5868d65592` (`fix(voice-visual): refuse a wire user owner on whiteboard strokes`), which is the tip origin had when the queue fetched. It is not `55d77ae2`. After this queue, `55d77ae2`, #947 `37ed29bb`, and #948 `f1f9c5fd` are still scheduled, one suite at a time. Nothing is merged.

Report-branch CI on `252e56ea`: `extension` and `release-scripts` succeeded. `app` and `feature-map` were cancelled on the macOS runner. `required-checks` then failed. That aggregate was not rerun from this VM and is not a portable-suite pass.

## #754

**HOLD.** Not merged.

## Mac-only

Unmeasured: native fixtures, AppKit UI, `xcodebuild`, device proof, and the queued macOS CI jobs.
