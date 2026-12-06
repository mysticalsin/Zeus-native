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

## #951 — running

https://github.com/mysticalsin/Zeus-native/pull/951

- Branch: `cursor/composer-outline-fixture-84b8`
- Tip under test: `7dd55690906da484efd1accdab603a3661c6e125` (`fix(guidance): keep the clear overlay host on the main actor`)
- Started: 2026-12-06T01:04:31Z
- The queue then runs #952, #953, #954, #955, **#956**, #957, #959, fetching each tip at start.

## #952–#957 and #959

Not started yet.

| PR | Branch | Last seen tip |
| --- | --- | --- |
| #952 | `cursor/claude-code-full-card-86a7` | `49d312003373` |
| #953 | `cursor/heyclicky-delivery-matrix-04bd` | `db22ec350b93` |
| #954 | `cursor/whiteboard-tools-ink-dc51` | `3737a119740d` |
| #955 | `cursor/assistant-surfaces-state-4af3` | `8aed32383be2` |
| #956 | `cursor/transparent-whiteboard-overlay-cc77` | `0fdc55441647` (included; refetched at start) |
| #957 | `cursor/whiteboard-scene-protocol-226a` | `9c6d6e7c0f13` |
| #959 | `cursor/topbar-icon-spacing-8bd7` | `c55316ea3539` |

## #754

**HOLD.** Not merged.

## Mac-only

Unmeasured: native fixtures, AppKit UI, `xcodebuild`, device proof, and the queued macOS CI jobs.
