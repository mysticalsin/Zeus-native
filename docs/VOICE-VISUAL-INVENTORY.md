# Voice and visual inventory (t89u)

Read from the sources in this checkout on 2026-12-06, starting at commit `f808aa66`. This file is a reading of those sources. It is not a test receipt, and it is not a PASS for that commit.

Evidence labels follow the spec. **Observed** is something read in this repo. **User-described** is a Tony requirement. **Proposed** is an implementation choice. **Unmeasured** has no authorized reference recording and no device number. Nothing here is a claim about HeyClicky’s private code, models, or providers, and nothing here is parity.

Zeus status is `in tree` (the named sources are in this checkout), `not in tree`, or `blocked`. `matched` is not used. `in tree` names files. It does not mean a suite was executed for `f808aa66`. F38 stays unmeasured until Totos compares recordings.

## Checkout

| Item | What this tree actually has | Evidence |
| --- | --- | --- |
| App | Swift package `Zeus`, macOS 14.2 (`Package.swift`). Native app target `Sources/Zeus`. | Observed |
| Speech packages | FluidAudio 0.18.0 and Argmax Swift 1.1.1 (`Package.resolved`). WhisperKit is selected by Scribe (`Sources/Zeus/Scribe/ScribeTranscriberBridge.swift`). `Nemotron3Diarizer` is constructed in `Sources/Zeus/Scribe/ScribeStreamingDiarizer.swift`. Settings and an explain card call `StreamingDiarizerModelController` from that file. WeSpeaker `DiarizerModels` are named only in `Sources/Zeus/Scribe/ScribeVoiceModel.swift`. FluidAudio is also the Parakeet ASR package in `Sources/Zeus/Dictation/SpeechEngines.swift`. Cloud Gemini transcription has its own `diarize` flag and is not that FluidAudio path. | Observed |
| TTS | `Sources/Zeus/Voice/Speaker.swift` queues lines and can use the system `AVSpeechSynthesizer` plus configured cloud engines. `onStart` fires when a line’s audio starts. That is not a sample playhead. | Observed |
| Older scene wire | `Sources/ZeusCore/Explanation/ExplanationProtocol.swift`, `ExplanationReducer.swift`, `ExplanationPlayback.swift`. Beat cues follow real playback observations. Different JSON from the t89u `generationId` / `visualCue` event. Left in place. | Observed |
| Explanation draw list | `VisualPrimitiveRenderer` builds `VisualDrawMark` values from an `ExplanationScene`. `ExplainScenePlayer` admits cues on `FixturePlaybackClock`. Neither type opens a window. | Observed |
| Overlay | `Sources/Zeus/Explanation/ExplanationOverlay.swift` is click-through (`ignoresMouseEvents = true`). The live explain path draws `TalkDraw` through `TalkVisualPresenter`, not a `VoiceVisualScene`. | Observed |
| Screen read | `Sources/Zeus/Pointing/ScreenTextFinder.swift` returns nothing unless Screen Recording is already granted. It does not prompt. | Observed |
| Point ring and 3s dismiss | `#946` point path and `TalkVisualPresenter.autoHideSeconds` (3). Not changed in the protocol slice. | Observed |
| Local Tesla sketch | `ExplainShowcase` speaks a short lift explanation and draws a pen, rings, an arrow, and cards on `ExplainBeatSchedule` (0.7 s between beats). It is not the t89u scene protocol and it is not a measured HeyClicky match. | Observed |
| Microphone copy | `Resources/Info.plist` has `NSMicrophoneUsageDescription`. | Observed |
| Reference recording | No authorized HeyClicky or Zeus comparison video is in this checkout. | Unmeasured |

## Surfaces

Two scene wires are in the tree. They do not share a clock, a reducer, or a JSON shape.

| Piece | Path | What the source does |
| --- | --- | --- |
| Scene protocol, validator, reducer | `Sources/ZeusCore/VoiceVisual/VoiceVisualScene.swift` | Codable version-1 events. Every event type has a typed payload. Kinds are `point`, `ring`, `frame`, `highlight`, `path`, `underline`, `arrow`, `connector`, `label`, `badge`, `pill`, `card`, `chart`, `image`, `box`, `sphere`, `cylinder`, `cone`, `plane`. Operations are upsert, patch, remove, clearScope, reveal, fade, move, rotate, scale, and pulse. Unknown fields, nonfinite numbers, URL assets, sequence gaps, and assistant edits of user-owned objects do not change the previous scene. A wire upsert cannot mint owner `user`. Audio on the wire is `pcm-s16le-mono` behind an asset id. Unknown schema versions fail closed. Credentials are not in the event. Approval states are `proposed`, `awaitingApproval`, `denied`, `expired`, `failed`, and `outcomeUnknown`. `confirmed` is refused. An approval event does not add an object. |
| Reorder window | `VoiceVisualReorderWindow` in `VoiceVisualFixtures.swift` | Holds `VoiceVisualLimits.reorderCapacity` (4) out-of-order events. A wider gap returns `needsSnapshot` and does not apply a partial scene. It does not call `SceneSnapshotStore`. |
| Fake clock | `Sources/ZeusCore/VoiceVisual/VoiceVisualFakeClock.swift` | Playhead moves only by samples. Phrase spans are cumulative sample counts. Pause, seek, lateness, and a cancelled generation are pure functions. Sample rate must be 8 kHz through 96 kHz. Rate must be 0.5 through 2. No wall clock and no TTS. |
| Composer fixture B | `VoiceVisualComposerFixture` | Builds a frame and a “Message Zeus” pill from caller-supplied bounds. Stroke `#E34242`, offset 2 pt, `passiveClickThrough`, `sendsMessage == false`. No app caller. No live edge measurement. |
| Roadster protocol hook | `VoiceVisualRoadsterFixture` | Seven phrase cues on the fake clock at 16 kHz, 8 000 samples each. Ramp jump stays a separate object from the hypothetical-hover card. The follow-up scales only `up-thrust` by 1.6. The spoken lines say the drawing does not prove a Roadster hovers. |
| General explain path | `VoiceVisualExplainRouter` in `VoiceVisualExplain.swift`, called from `VoiceTurnController.presentProtocolExplain` | An explain-shaped ask becomes a ring, a label, ink, an arrow, and a card, plus three spoken lines. A bare “why …” question is not handled, so `AheadBrain` can revise it. “explain why …” still plans. A valid model JSON array can replace the local scene, and Zeus grounding replaces its target id and capture revision. The app call passes screen words only, when `ScreenTextFinder` already has them, and does not pass model JSON. The presenter draws the `TalkDraw` projection (`ring`, `arrow`, `ink`, `card`), capped at six marks, on `ExplainBeatSchedule.gap` wall sleeps. Chart, image, and 3D kinds are not projected. `Speaker.onStart` records a wall time. That path does not advance `VoiceVisualFakeClock`. |
| Explanation Roadster and builder | `RoadsterFixture`, `ExplainSceneBuilder`, `ExplainScenePlayer` | Golden fixture A is `ExplanationEvent` values, not the t89u hook. Seven beats. Phrase timing is `FixturePlaybackClock`. The follow-up sets the `thrust` transform scale to 1.75 and does not edit the ramp. `ExplainSceneBuilder` makes a different plan for a different request and plays it on the same player. `RoadsterAlignmentReport.liveProvider` is the string `not run`. |
| Fixture clock and cue scheduler | `PlaybackClock.swift`, `ExplainCueScheduler.swift` | This tree has no type named `PlaybackClock` or `CueScheduler`. It has `PlaybackClockStub` (`source` is `stub-pending-voice-clock`), `PlaybackClockSample`, and `FixturePlaybackClock`. The fixture clock moves only when a caller seeks or advances it. Pause and buffering hold the playhead. `ExplainCueScheduler` maps phrase chunks and supplied word marks onto explanation cue onsets. A word anchor without a mark uses the phrase start and is labeled `.phrase`. Neither type calls `VoiceVisualFakeClock`. Comments name a Speech clock from #948. That type is not in this checkout. |
| Talk overlay timing | `ExplainBeatSchedule`, `TalkVisualPresenter` | The six-mark Tesla sketch and the protocol explain path reveal beats 0.7 s apart, including when no voice engine starts. That is wall time, not the sample clock and not `FixturePlaybackClock`. |
| Walkthrough | `Sources/ZeusCore/Walkthrough/WalkthroughMachine.swift` | A step advances once after a verified action, or after the person confirms when observation is unavailable. A pointer position is not success. It does not invent a click receipt and does not send a message. The in-app click tour remains `Walkthrough` / `WalkthroughSession` and `Sources/Zeus/Mac/WalkthroughController.swift`. |
| Policy and approval | `PolicyEngine`, `ApprovalLedger` | A read does not authorize a send. Approval is bound to revision, target, and content hash. This is not the t89u `approvalState` payload. The ledger’s phases include `approved`, `executing`, `confirmed`, and `canceled`, which the scene wire rejects. |
| Scene snapshots | `Sources/ZeusCore/Persistence/SceneSnapshotStore.swift` | Schema 1 save and load by generation. A stale generation conflicts and leaves the file. A model patch keeps user-edited fields. Raw audio and screenshots stay out unless `retainRawMedia` is set. It does not replace `ExplanationHistory` and it does not store a `VoiceVisualScene`. |
| t89u scene renderer | — | Not in this tree. `presentProtocolExplain` draws the `TalkDraw` projection. It does not render `VoiceVisualObject` values. |

`VoiceVisualScene` cancellation still drops turn-scoped assistant objects and keeps persistent objects and user-owned objects. That reducer behavior is separate from `WalkthroughMachine` and `SceneSnapshotStore`.

## Matrix

| ID | Capability | Reference evidence | Zeus status |
| --- | --- | --- | --- |
| F01–F07 | Onboarding, home, talk, type, dictation | User-described | Existing Zeus modules. Not re-audited in this reading. |
| F08 | Speech output | User-described | `Speaker` is in the tree. Sample-clock sync is unmeasured. |
| F09 | Barge-in | User-described | Protocol cancellation drops turn marks. Live barge-in is unmeasured. |
| F10–F11 | Screen context and grounding | User-described | Screen Recording preflight is in the tree. The explain route can pass already-read words. Live grounding is unmeasured. |
| F12–F21 | Point through 3D | User-described | `VoiceVisualKind` validates every kind. `VisualCapabilityMatrix` rows `spec-F12` through `spec-F21` point at `VisualPrimitiveRenderer` and mark those rows `tested` in source. That string is not an execution result. No new AppKit renderer of the t89u scene is in this tree. |
| F22 | Roadster | User-described | Two hooks are in the tree. `VoiceVisualRoadsterFixture` is seven t89u cues and a 1.6 scale on `up-thrust`. `RoadsterFixture` is the explanation golden script, played by `ExplainScenePlayer`, with thrust scale 1.75. No recording. |
| F23 | Composer outline | User-described. A screenshot is not geometry. | `VoiceVisualComposerFixture` is in the tree and uses caller-supplied bounds. `VisualCapabilityMatrix` row `spec-F23` stays `notStarted` because that matrix does not own the fixture. Live edge error is unmeasured. |
| F24 | Speech/visual sync | Proposed budgets | `VoiceVisualFakeClock` and `FixturePlaybackClock` are both in the tree. They do not call each other. The live TalkDraw path uses `ExplainBeatSchedule`. Live sync is unmeasured. |
| F25 | Walkthrough verification | User-described | `WalkthroughMachine` is in the tree. An on-screen journey is unmeasured. |
| F26 | Edits | User-described | The t89u reducer refuses an assistant patch of a user-owned object. `SceneSnapshotStore` keeps user-edited fields. `RoadsterFixture.followUp` edits only `thrust`. |
| F27 | Approval and policy | User-described | `PolicyEngine` and `ApprovalLedger` are in the tree. The t89u approval payload is a separate closed set and does not draw. |
| F28 | Scene persistence | User-described | `SceneSnapshotStore` is in the tree. `VoiceVisualReorderWindow` only reports `needsSnapshot`. |
| F29–F37 | Remaining guidance and performance | User-described or proposed | `VisualGuidance` marks scroll, hover, and click, and `VisualMarkPolicy.performsUserAction` is false. No performance number is in this checkout. |
| F38 | Reference parity | Unmeasured | No recording in this checkout. |

Harness files named by `qa/feature-map.json`, still without an execution result in this note: `Tests/ZeusCoreTests/VoiceVisualSceneTests.swift`, `VoiceVisualFixtureTests.swift`, `VoiceVisualExplainTests.swift`, `RoadsterFixtureTests.swift`, `VisualPrimitiveRendererTests.swift`, `ExplainSceneBuilderTests.swift`, `WalkthroughMachineTests.swift`, `PolicyEngineTests.swift`, and `SceneSnapshotStoreTests.swift`.
