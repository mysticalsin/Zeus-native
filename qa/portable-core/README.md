# Portable synthetic validation

This harness makes isolated Swift 6 packages from selected Zeus source and test files. It provides regression evidence on a Linux host when the native macOS package cannot build. It does **not** make Zeus a Linux application or prove the native capture, permissions, UI, export, signing, or installation paths work.

For a gate with schema validation, named regression guards, fresh source manifests
and failure handling, use [the closed-loop runner](../closed-loop/README.md).
`prepare.py` is its lower-level package constructor, not a release acceptance gate.

## Run

Install an official Swift 6 toolchain and put `swift` on `PATH`, then run from the repository root:

```sh
swift --version
python3 qa/portable-core/prepare.py --run
```

The script creates a new temporary directory and prints it. Each package contains `test.log` and `validation-manifest.json`; the output root contains `results.json` with the commands and exit codes. Source files are copied byte for byte, so the test inputs remain stable if the checkout changes during the run. The manifests record the source SHA-256 hashes and every excerpt boundary.

For a narrower run:

```sh
python3 qa/portable-core/prepare.py --group polyglot --group regressions --run
```

Use `--output /path/to/new-directory` to retain artifacts at a chosen location. The path must not already exist. The script never changes the production manifest, downloads packages, starts Zeus, requests OS permissions, or installs an app. Tests use fake recognizers, synthetic samples, in-memory state, and temporary test directories.

## Coverage and limits

| Group | Inputs | What remains outside this check |
| --- | --- | --- |
| `dictation-insertion` | Actual cross-turn receipt/replacement transaction and injected-field tests, including secure/unknown field refusal and acknowledgement races | Native Accessibility readback, actual focused-field replacement and recognizer accuracy |
| `polyglot` | Complete Polyglot core files and tests: segmentation, captions, source-language isolation, Clear and target-change races | Actual microphone/system audio, Apple translation packs, native bar pin/dismiss behavior |
| `regressions` | Complete core files/tests for dictation correction and prompt recovery, voice signal processing, Recordly timestamps, interruptible typing and orb geometry | Native speech engines, TTS playback, video writer/export, Accessibility and CGEvent delivery |
| `scribe` | Complete capture/session/gate/notes/presentation, microphone ingress, end-workflow and shared recording-feedback files/tests, plus verbatim pure declarations and tests extracted from `ScribeLiveLogic` | Actual LiveCapture callbacks, permission timing on devices, host clock, Accelerate chunking/diarization, real meeting windows |
| `presentation` | Complete walkthrough, timeline and numeric-action files/tests; exact `PointTarget`, math layout and Accessibility value declarations | AppKit overlays, screen coordinate mapping, motion parity, real Accessibility snapshots |
| `recordly-geometry` | Complete cursor-follow/export-plan files and tests, with the exact `CompanionSpring` declaration | Native movie writing, video rendering, large-file persistence, real display coordinate evidence |
| `buddy` | Complete companion pointing/flight/coordinate files and tests, including display-change retargeting and reduced-motion label behavior | Native display events, controller/renderer integration and reference motion parity |
| `explanation` | Exact typed scene protocol, strict NDJSON/SSE, atomic reducer, media-clock scheduler/presentation, coordinates and bounded history/store source with deterministic fixtures | Native Chat/control/Canvas/SceneKit integration, real ASR/TTS/model requests, capture permissions, display cadence and device performance |
| `wiki-relationships` | Complete relationship/compiler/page and saved-recap navigation policy files/tests, plus the exact `ScribeMeetingRecord` declaration | Native related-page UI and actual source navigation; no filesystem persistence test is selected |
| `wiki-export` | Complete export selection/transaction/journal/confinement/MCP sources, actual app `MCPStdioClient` in a separate support target, a wrapper forwarding to production `WikiExportMCPCommand.run`, real-process transport tests and temporary-vault tests | Native selection UI, unified learning, graph usability and the user's configured MCP destination; never a personal vault |
| `face-presence` (darwin only, not a default group) | Complete face presence rules and tests: landmark math, face selection, spoof cues, face match, enrollment plan, sampler, vault seal and open, presence machine and status text | Apple Vision, the camera, the Keychain and the vault file, the lock call, the Settings card, and every owner check in `docs/FACE-PRESENCE-PLAN.md` |
| `biometric-approval` | The approval gate: Touch ID, Optic ID, or Apple Watch can clear a card, a miss or a camera reading cannot, five failures lock the session, and the audit line is a clock, an id, a result, and a method | The LocalAuthentication sheet, the Settings card, and a real Touch ID or Apple Watch prompt |
| `weather-agenda-bar` | Pass 2 layout rules for the weather fact band, night hour symbols, and the two-row Home agenda list | Forecast fetch, Calendar prompts, and the notch window |
| `equaliser` | Complete equaliser value types, band table, filter maths, app policy, lifecycle reducer and card rules with their tests, plus the Scribe and intent files the policy reads | Real taps, aggregates, listeners, render callbacks, the System Audio Recording prompt and the Settings card. Apple platform only: the filter maths takes its lock from the Apple SDK |
| `drawing-page` | The complete rules for a model-written drawing page: what its markup, style and script may hold, how a short model reply is put into the Zeus frame, its beats, and the faults its measured picture can show | A web view, the real picture, any model reply, and whether a motion is physically right |
| `sound-desk` | The Music-notch sound desk, the writer port, and the notch rows bound to the readout | A real device write, a process tap, the Mac notch view and the menu bar |
| `machine-glance` | CPU, memory and battery rows taken from a meter reading | A live sample, the Machine tab, graphs, GPU, fans and network |
| `display-desk` | The display desk and its tests: per-display hardware level, software shade, order, and one main display | Screen reads, display writes, the notch view, and the menu bar |
| `text-tools` | Snippet expansion, the snippet list, and tracking-parameter removal, with their tests | The pasteboard, the clock, the network, and the notch view |
| `color-words` | Hex, rgb, hsl and SwiftUI words for a supplied color | A screen sample, the magnifier, and the Recordly view |
| `wiki` (optional) | Complete Wiki files/tests and the exact `ScribeMeetingRecord` declaration | Native filesystem semantics and the app's learning integration |
| `keychain` | KeychainStore, the AI connection registry and its tests, with an in-memory backend | macOS Keychain API, the Settings card, and any live provider call |
| `assistant-delivery` | Master product matrix, proposed timing budgets, parity refusal, clock seam, and the ten-section delivery record | PR #947's landed voice-visual suite, PR #949's landed guidance suite, the other sibling protocol and overlay suites, live providers, permissions, device percentiles, and reference recordings |
| `windows-path` | `ZeusPaths.swift` and the Mac/Windows support-folder tests. The same group is the Windows validation package | The macOS app target, `Package.swift`'s Zeus executable, Apple-only transports, and every other portable group. See [Windows build](../../docs/WINDOWS-BUILD.md) |

The `face-presence` group needs CoreGraphics transforms and CryptoKit, so it runs on macOS only (`python3 qa/portable-core/prepare.py --group face-presence --run`), is left out of the default run, and is not one of the feature map's portable checks. The same cases run in `native-ZeusCoreTests`.

`windows-path` is a default group, so Mac and Linux closed-loop runs execute it with the production macOS deployment floor in the generated manifest. A Windows host prepares only that group, and its generated manifest omits `platforms` because SwiftPM has no Windows platform enum. Passing any other group on Windows raises. That package is not the macOS app. [Windows build](../../docs/WINDOWS-BUILD.md) lists what the two packages share.

The declaration excerpts are listed explicitly in `prepare.py`. No business implementation is replaced with a fake in these packages. On Linux, `recordly-geometry` and `buddy` supply a module named `CoreGraphics` that only reexports Foundation's `CGPoint`, `CGSize` and `CGRect` value types. They exercise real planning math; they do not validate Apple's CoreGraphics implementation. On macOS that compatibility module is not generated. The manifest records the explicit recipe platform for cross-job verification. The omitted platform imports and surrounding code are still unvalidated. The separate ad hoc Brain app-model and Chrome socket-stub checks from the November review are not part of this harness and must not be counted as a native build.

## Wiki filesystem diagnostic

The optional Wiki suite includes filesystem tests that fail with Swift 6.2.1 Foundation on this Debian Linux host. `FileManager.replaceItemAt` throws Cocoa error 4 for two existing temporary files and removes the original. The same failure reproduces without Zeus code:

```sh
swift qa/portable-core/reproduce-foundation-replace.swift
python3 qa/portable-core/prepare.py --group wiki --run
```

The November 9 run passed 66 of 76 Wiki tests; ten overwrite/state tests reported twelve issues. Keep those failures in the receipt. They require macOS validation; do not weaken atomic persistence or skip them in the native suite to obtain a green result.

## Native gate remains required

Run the real package on a supported Mac:

```sh
swift build
swift test --filter "$(python3 qa/closed-loop/gate.py native-filter)"
python3 qa/closed-loop/run.py --mode full --output /tmp/zeus-native-full-NEW
```

The native filter selects only reviewed synthetic suites; it is not the whole app suite. The November 9 Linux attempts at `swift build` and `swift test` both stopped in FluidAudio's `MachTaskSelf.c` because `mach/mach.h` is unavailable. Portable passes do not clear that gate. Full mode stays red until every required automated native/device obligation is implemented and executed. Any real capture still needs the owner's OS consent, and every installation needs a rollback copy. Signing, notarization and Gatekeeper verification need their own native receipts.
