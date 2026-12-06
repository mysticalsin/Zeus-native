# HeyClicky-like product delivery

This record covers sections 22–27 of the product specification. It is the checklist for this branch. It is not a device acceptance receipt and not a reference-parity claim.

General explain anything is required. The path is `ExplainShowcase.plan`, which builds a local explanation for an explain subject. The Roadster scene and the Message Zeus composer outline are golden fixtures. A fixture pass does not replace explain anything. Soft Digests are void. Pull #754 is hold forever. Totos and Mac hosts are not proof for this record.

Pull #947 landed on main at 634a75d1. Pull #949 landed on main at c5f5263e. Sibling pull requests #948, #950, #951, and #952 stay on their own branches. This branch does not rewrite their files. The clock adapter in `AssistantClockBridge` is the seam those branches can call.

## 1. Architecture reused

Zeus already has onboarding, a notch and a notchless layout, chat, dictation, pointing, explanation playback, routines, user memory, and permission gates. The scene protocol landed with #947. Walkthrough, approval, and snapshot records landed with #949. The open sibling work adds a speech clock (#948), the Roadster fixture (#950), the composer outline (#951), and the Claude Code card (#952). This branch adds the master matrix, the budget math, the parity harness, and the delivery record.

## 2. Files

- `Sources/ZeusCore/Assistant/`
- `Tests/ZeusCoreTests/AssistantDeliveryHarnessTests.swift`
- `qa/heyclicky-product-matrix.json`
- `docs/HEYCLICKY-PARITY-STUDY.md`
- `docs/HEYCLICKY-BUILDING-BLOCKS.md`
- `docs/HEYCLICKY-PHASED-TESTS.md`

No migration is required. Feature flags default to off. `#754` stays held forever. `#944` and `#946` are untouched.

## 3. Selected paths

Talk, type, and dictate stay on the existing voice, chat, and dictation code. Speech output stays on the existing speaker. The clock linked on this checkout is `adapter-fixture-clock`. PR #947's fake clock is on main and is not this delivery clock. PR #948 is the preferred clock when it is linked. PR #950's `stub-pending-voice-clock` is not a delivery clock. Live TTS, ScreenCaptureKit, and SceneKit were not run.

## 4. Event schema

Versioned scene events landed with PR #947 on main (`VoiceVisualScene.swift` at 634a75d1). This branch does not publish a second schema. The composer-outline JSON in the specification is an example contract.

## 5. Permissions and environment

Microphone, screen capture, and accessibility stay opt-in. Camera capture is not a screen-assistance path. No provider key is stored in this record. Signing and notarization were not run.

## 6. Commands

Portable contract:

```sh
python3 qa/portable-core/prepare.py --group assistant-delivery --output /tmp/zeus-assistant-delivery-NEW --run --jobs 4
```

An earlier tip recorded `Test run with 43 tests in 1 suite passed` (`/tmp/zeus-assistant-delivery-8`, Swift 6.2.1, Linux). That count is not this commit. Swift is not on this host, so this commit was not executed as a suite. This host is not Totos and not a Mac. This agent does not merge the pull request. A renamed fixture is not a device percentile. Ten attested takes with no beats stay unmeasured. On this checkout, `contracts.validate_map` and `contracts.validate_registry` accepted the feature map and `REG-1300` beside the guidance regressions.

The Zeus app target does not build on Linux. A passing portable suite does not prove a permission prompt, a live provider, or reference parity.

## 7. Matrix

`qa/heyclicky-product-matrix.json` is the master matrix. Columns are the ones the specification names, plus execution and blocker so a sibling report cannot be read as a test this branch ran. `tested` is only used when `execution` starts with `this-branch`. F38 stays blocked and unmeasured.

## 8. Measurements

Proposed budgets live in `AssistantTimingBudget`. Numbers from this suite are synthetic distributions with hardware `not a device`. A sample under 10 is preliminary. The 60 Hz frame target is 16.7 ms. A higher refresh rate reports misses against its own frame time and does not rewrite that target.

## 9. Recordings

No authorized comparison recording was created. Section 9 of the harness stays `unmeasured` until both an authorized reference path and a Zeus path are supplied. `exactClone` and `claimParity` stay false even then.

## 10. Limitations and next work

PR #947 is on main at 634a75d1. PR #949 is on main at c5f5263e. Link PRs #948, #950, and #951 without duplicating their types. Point the Roadster stub at `AssistantClockBridge` instead of treating `stub-pending-voice-clock` as a result. Run the Mac permission, VoiceOver, and recording checks. PR #952 is the Claude card, not this protocol. There is no whiteboard module. Soft Digests stay void. Pull #754 stays held forever.

Entry point: `AssistantDeliveryHarness.report`. `AssistantSpecChecklist` checks that sections 22–27 each have an artifact and that none of them is marked device-proven. `AssistantMeasurementHook` is the timing hook: it scores proposed budgets from supplied samples and keeps a fixture off the device percentile. It is not a `Zeus --` flag, because `DebugCommands.swift` belongs to PR #951.
