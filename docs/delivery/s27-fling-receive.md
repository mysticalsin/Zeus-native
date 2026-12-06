# §27 Fling receive — final delivery report stub

Verdict: **stub**. A tip-exact PASS is unpaid. This note waits until the keepers below land on this same commit. It changes no product code, runs no suite, and authorizes no merge.

## Holds

- Soft Digests: **VOID · NEVER**. None were added.
- #754 Zeus Desk: **VOID · NEVER**. The open pull request stays unmerged. This note does not copy that program, link it into Zeus, or move it.
- Merge hold stands. Source on the tip is not acceptance.

## Tip

| Field | Value |
| --- | --- |
| Commit | `f808aa660e778c5aecc8c0e64328ca9e9a8651ea` |
| Subject | Add Roadster fixture A and speech-synced visual marks (#950) |
| Commit date | 2026-12-06 10:24:50 -0300 |
| Combined commit status | pending, zero statuses |
| Workflow | [run 47654838223](https://github.com/mysticalsin/Zeus-native/actions/runs/47654838223), still in progress when this stub was written. `app` had not finished. `extension` and `release-scripts` had succeeded. `feature-map` had failed. |

The tip commit is a Roadster visual change. It is not a receive change. A green job on another suite does not pay §27.

## What §27 is

`docs/STATE-MACHINES.md` item 27 and `docs/FLING-PLAN.md` section 3 name `FlingReceiveMachine` in `Sources/ZeusCore/Fling/FlingTransfer.swift`, driven by `Sources/ZeusFling/FlingReceiveSession.swift` and `FlingFileSink.swift`.

States in the tree: validating, prompting (60 s deadline), receiving, verifying, committing, done, declined, failed, cancelled. A rule-breaking offer is declined before a prompt. A prompt timeout is a decline. Bytes past the declared size fail the transfer. A file reaches the Shelf only after its SHA-256 matches. `deleteTemp` runs on every end state except done. The done path closes without that delete.

Those sentences describe the source text. They are not an execution result.

## Source identity at the tip

SHA-256 of the files as they sit on `f808aa66`. A hash of source is not a test receipt.

| File | SHA-256 |
| --- | --- |
| `Sources/ZeusCore/Fling/FlingTransfer.swift` | `c26e991afd9b901a79fa9fb7b69a45ba7ba1d29f8e9ad4577b8d21f35b0bca9c` |
| `Sources/ZeusFling/FlingReceiveSession.swift` | `39b4a77584c2a1d03d59670d6422ad9a36b5711418acfe03a47ce9a40ef9136f` |
| `Sources/ZeusFling/FlingFileSink.swift` | `258bf80a52823664455568cc1a56197322c0c09d15180751ce5b65e0ec4842e4` |
| `Tests/ZeusCoreTests/FlingTransferMachineTests.swift` | `5f9f18a8eaaf3e19ae35f2cfbb500b71daebc5e63ed1337b44f88c679b693ed1` |
| `docs/STATE-MACHINES.md` | `0a81c7dd542810adc3d6537035ee2bfc77ef0b1aea1136187cf3f8012dca4bd3` |
| `docs/FLING-PLAN.md` | `9b614c868989c40fdeb8b5049f45edcbfb572051b94538e71729947d90daed87` |
| `docs/FLING.md` | `acf87faa2a54917d9de4f9eec7e23e4e100308d17fb7322d799b048475063105` |
| `qa/feature-map.json` | `46482d704f53e3339f6e035e1371d19d053c0003c3318fdcd05932fbfa07b9ee` |
| `qa/regressions.json` | `eed65d50c565d71a95c77b54706242c77914ce836021acc4e4064d1bab555a0f` |

## Receipt read, not rerun

Feature-map job `146098763080` on that commit, full mode, finished 2026-12-06T14:56:02Z. `tested_sha` and `head_sha` are `f808aa660e778c5aecc8c0e64328ca9e9a8651ea`. `map_sha256` matches `qa/feature-map.json` above. `registry_sha256` matches `qa/regressions.json` above. Host `macOS-15.8.2-arm64`. Log line: `CLOSED_LOOP status=failed mode=full tests=3800`. `release_ready` is false. The 3800 count is the portable total in that receipt. It does not include a receive run.

Native build command `swift build --build-tests --jobs 4` exited 1. Build log SHA-256 `88989332615bca389927a43f3752e7a5d8ceec01a430d5a5d9d134e047f79d70`. The link line is `ld: library 'zeus_visual' not found` while linking Zeus, after `ld: warning: search path '.../Sources/CZeusVisual/lib' not found`.

That barrier blocked `native-ZeusCoreTests` (0 tests, empty `passed_functions`) and every native Fling check. These receive guards were named in the tree and were not executed:

| Keeper | Bound check | Receipt |
| --- | --- | --- |
| F15.1 pure receive rules | `native-ZeusCoreTests` | blocked. `bytesBeyondTheDeclaredSizeFailTheTransfer`, `aHashMismatchDeletesTheTempFileAndTellsTheSender`, `everyEndStateExceptDoneDeletesTheTempFolder`, `aBadOfferIsDeclinedBeforeAnyPrompt` are absent from `passed_functions`. |
| REG-669, REG-670, REG-671, REG-674 | same file, those functions | unmet, because the check did not run |
| REG-672 replay window | `native-ZeusCoreTests` / `aStackIdIsRememberedForTenMinutes` | unmet |
| F15.2 two-process arrival, cancel, corrupted byte | `native-FlingTwoProcessTests` | blocked. REG-685, REG-686, REG-687, REG-688 unmet |
| F15.3 Shelf arrival | `native-FlingArrivalTests` | blocked. REG-680 unmet |
| F15.4 Accept card and 60 s decline | `native-FlingShelfJourneyTests` | blocked |
| F15.11 Ask, Clipboard, `.webloc` | `native-FlingModesTests` | blocked |
| F15.12 link open and Clipboard copy | `native-FlingServiceModesTests` | blocked |
| F15.15 quarantine and closed-notch receive | `native-FlingSecurityAppTests` | blocked |
| F15.6 two real Macs | `missing-F15-device` | unimplemented. The receipt says no CI runner has two Macs, Wi-Fi, the Local Network prompt, or an iPhone. Owner checks in `docs/FLING.md` are still the keeper. |
| F15.7 portable contract | `missing-F15-contract` | unimplemented. The receipt says the rules use CryptoKit, so no Linux portable group runs them. |

`missing-F15-device` and `missing-F15-contract` are still empty of cases in `qa/feature-map.json`. Filling those names without the runs would invent a pass.

## Keepers still out

1. A native link of Zeus that finds `zeus_visual`, on this commit or a descendant that still contains this receive source, with the build log retained.
2. Executed `native-ZeusCoreTests` and the native Fling suites above, bound to that commit, with the named functions in the passing set.
3. Owner proof for F15.6 on two Macs, recorded against the same commit.
4. A separate reviewer of this stub and of those receipts. This author is not that reviewer.

Open pull request #1022 is titled for building `libzeus_visual` before the feature-map native compile. It had not landed on `f808aa66`. This stub does not treat that pull request as a fix or a pass.

When those keepers land, replace this file with a report that cites their commands, exit codes, artifact hashes, and the commit they actually ran. Until then the section stays a stub.
