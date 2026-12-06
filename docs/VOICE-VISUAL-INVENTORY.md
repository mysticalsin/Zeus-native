# Voice and visual inventory (t89u)

Read from the sources at commit `f808aa66` on 2026-12-06. This note is that reading. It is not a test receipt, and it is not a PASS for that commit.

Evidence labels follow the spec. **Observed** is something read in this repo. **User-described** is a Tony requirement. **Proposed** is an implementation choice. **Unmeasured** has no authorized reference recording and no device number. Nothing here is a claim about HeyClicky’s private code, models, or providers, and nothing here is parity.

Zeus status is `in tree` (the named sources are in this checkout) or `unmeasured`. `matched` is not used. `in tree` names files and counts read from them. It does not mean a suite was executed for `f808aa66`. F38 stays unmeasured until Totos compares recordings.

This host has no Swift toolchain. The portable voice-visual suite was not executed here. A Python recount of the explain-draw sources is a file reading, not a Swift result. Linux cannot play audio, draw an AppKit overlay, grant Screen Recording, or capture a display.

## Checkout

| Item | What this tree actually has | Evidence |
| --- | --- | --- |
| App | Swift package `Zeus`, macOS 14.2 (`Package.swift`). Native app target `Sources/Zeus`. | Observed |
| Speech packages | FluidAudio 0.18.0, Argmax Swift 1.1.1 (`Package.resolved`). WhisperKit is selected by Scribe (`Sources/Zeus/Scribe/ScribeTranscriberBridge.swift`). FluidAudio diarization is Scribe-only. | Observed |
| TTS | `Sources/Zeus/Voice/Speaker.swift` queues lines and can use the system `AVSpeechSynthesizer` plus configured cloud engines. `onStart` fires when a line’s audio starts. That is not a sample playhead. | Observed |
| Older scene wire | `Sources/ZeusCore/Explanation/ExplanationProtocol.swift`, `ExplanationReducer.swift`, `ExplanationPlayback.swift`. Beat cues follow real playback observations. Different JSON from the t89u `generationId` / `visualCue` event. Left in place. | Observed |
| Explanation draw list | `VisualPrimitiveRenderer` builds `VisualDrawMark` values from an `ExplanationScene`. `ExplainScenePlayer` admits cues on `FixturePlaybackClock`. Neither type opens a window. | Observed |
| Overlay | `Sources/Zeus/Explanation/ExplanationOverlay.swift` is click-through (`ignoresMouseEvents = true`). The live explain path draws `TalkDraw` through `TalkVisualPresenter`. | Observed |
| Screen read | `Sources/Zeus/Pointing/ScreenTextFinder.swift` returns nothing unless Screen Recording is already granted. It does not prompt. | Observed |
| Point ring and 3s dismiss | `#946` point path and `TalkVisualPresenter.autoHideSeconds` (3). | Observed |
| Local Tesla sketch | `ExplainShowcase` speaks a short lift explanation and draws a pen, rings, an arrow, and cards on `ExplainBeatSchedule`. It is not one of the explain-draw plans below, it is not the t89u scene protocol, and it is not a measured HeyClicky match. | Observed |
| Microphone copy | `Resources/Info.plist` has `NSMicrophoneUsageDescription`. | Observed |
| Reference recording | No authorized HeyClicky or Zeus comparison video is in this checkout. | Unmeasured |

## Live explain-draw

The talk turn draws specialized cards through `ExplainDrawPlan` in `Sources/Zeus/App/VoiceTurnExplainHost.swift`. Each plan exposes `draw: TalkDraw`, `schedule: ExplainBeatSchedule`, `guideBolt(at:)`, and `boltCaption(at:)`. The host presents any such plan with `showExplainPlan` and `deliverExplainPlan`. Beat steps sleep `ExplainBeatSchedule.gap` (0.7 seconds). That sleep is wall time.

Counted from this checkout:

| Count | What was counted |
| --- | --- |
| 585 | `extension …: ExplainDrawPlan {}` lines in `VoiceTurnExplainHost.swift`. The file comment says the same number. |
| 585 | `public struct …Draw` types in `Sources/ZeusCore/Present` that declare all four plan members. The two sets are the same names. |
| 2 omitted | `LocalAnswerDraw` and `TalkDraw` are `*Draw` structs and are not plans. `ExplainShowcase` is a separate sketch and is not a plan. |
| 458 | `ExplainAskRoute` entries. Groups are `explainAskRoutesGroup1` (4), `Group3` (19), `Group4` (5), `Group5` (4), and `Group6` (426). There is no group 2. |

`TalkDraw.Shape` is `ring`, `arrow`, `ink`, and `card`. `TalkDraw.maxMarks` is 6. Those four shapes are the live overlay vocabulary. `VoiceVisualKind` still validates `point` through `plane` on the t89u wire. `VoiceVisualExplainRouter.mark` projects a cue onto the overlay as follows. Speech-while-drawing is a separate flag: it is true only when the cue’s kinds include `ring`, `arrow`, `path`, `label`, or `card`. A projected `point` draws a ring and does not set that flag.

| VoiceVisual kinds | TalkDraw mark |
| --- | --- |
| `point`, `ring`, `frame`, `highlight` | `ring` |
| `arrow`, `connector` | `arrow` (exactly two points) |
| `path`, `underline` | `ink` (at least two points) |
| `label`, `badge`, `pill`, `card` | `card` |
| `chart`, `image`, `box`, `sphere`, `cylinder`, `cone`, `plane` | no mark |

When every cue mark is dropped, `talkDraw` appends one card whose text is `Question`. `presentProtocolExplain` queues spoken lines only when `speaksWhileDrawing` is true. It records `Speaker.onStart` as wall time. It does not advance `VoiceVisualFakeClock`.

The block below is the machine reading. `qa/closed-loop/tests/test_voice_visual_inventory.py` recounts the sources and requires this block to match.

<!-- explain-draw-sync
plans: 585
routes: 458
groups: 1,3,4,5,6
shapes: ring,arrow,ink,card
max-marks: 6
gap-seconds: 0.7
speech-kinds: ring,arrow,path,card,label
project-ring: ring,point,frame,highlight
project-arrow: arrow,connector
project-ink: path,underline
project-card: label,badge,pill,card
undrawn: chart,image,box,sphere,cylinder,cone,plane
fallback: Question
omit: LocalAnswerDraw,TalkDraw
-->

## Surfaces

| Piece | Path | What the source does |
| --- | --- | --- |
| Scene protocol, validator, reducer | `Sources/ZeusCore/VoiceVisual/VoiceVisualScene.swift` | Codable version-1 events. Every event type has a typed payload. Kinds are the `VoiceVisualKind` list above. Operations are upsert, patch, remove, clearScope, reveal, fade, move, rotate, scale, and pulse. Unknown fields, nonfinite numbers, URL assets, sequence gaps, and assistant edits of user-owned objects do not change the previous scene. A wire upsert cannot mint owner `user`. Audio on the wire is `pcm-s16le-mono` behind an asset id. Unknown schema versions fail closed. Credentials are not in the event. |
| Fake clock | `Sources/ZeusCore/VoiceVisual/VoiceVisualFakeClock.swift` | Playhead moves only by samples. Phrase spans are cumulative sample counts. Pause, seek, lateness, and a cancelled generation are pure functions. No wall clock and no TTS. `ExplainCueScheduler` does not call it. |
| Composer fixture B | `VoiceVisualComposerFixture` | Builds a frame and a “Message Zeus” pill from caller-supplied bounds. |
| Roadster protocol hook | `VoiceVisualRoadsterFixture` | Phrase cues on the fake clock. The follow-up scales `up-thrust`. The spoken lines say the drawing does not prove a Roadster hovers. |
| General explain path | `VoiceVisualExplainRouter` in `VoiceVisualExplain.swift`, called from `VoiceTurnController.presentProtocolExplain` | An explain-shaped ask becomes a ring, a label, ink, an arrow, and a card, plus three spoken lines. A bare “why …” question is not handled. “explain why …” still plans. A valid model JSON array can replace the local scene, and Zeus grounding replaces its target id and capture revision. The presenter draws the `TalkDraw` projection on `ExplainBeatSchedule.gap`. |
| Explanation Roadster and builder | `RoadsterFixture`, `ExplainSceneBuilder`, `ExplainScenePlayer` | Golden fixture A is `ExplanationEvent` values. Phrase timing is `FixturePlaybackClock`. `ExplainSceneBuilder` makes a different plan and plays it on the same player. These types are not `ExplainDrawPlan`. |
| Fixture clock and cue scheduler | `PlaybackClock.swift`, `ExplainCueScheduler.swift` | This tree has `PlaybackClockStub` (`source` is `stub-pending-voice-clock`), `PlaybackClockSample`, and `FixturePlaybackClock`. There is no type named `PlaybackClock`. The fixture clock moves only when a caller seeks or advances it. `ExplainCueScheduler` maps phrase chunks and supplied word marks onto explanation cue onsets. |
| Talk overlay timing | `ExplainBeatSchedule`, `TalkVisualPresenter` | The Tesla sketch, the 585 plans, and the protocol explain path reveal beats 0.7 s apart. That is wall time, not the sample clock and not `FixturePlaybackClock`. |
| Walkthrough, policy, snapshots | `WalkthroughMachine`, `PolicyEngine`, `SceneSnapshotStore` | The types are in the tree. This reading does not execute them. `VoiceVisualScene` cancellation still drops turn-scoped assistant objects and keeps persistent objects and user-owned objects. |
| t89u scene renderer | — | `presentProtocolExplain` draws the `TalkDraw` projection. It does not render `VoiceVisualObject` values in AppKit. |

## Matrix

| ID | Capability | Reference evidence | Zeus status |
| --- | --- | --- | --- |
| F01–F07 | Onboarding, home, talk, type, dictation | User-described | Existing Zeus modules. Not re-audited in this reading. |
| F08 | Speech output | User-described | `Speaker` is in the tree. Sample-clock sync is unmeasured. |
| F09 | Barge-in | User-described | Protocol cancellation drops turn marks. Live barge-in is unmeasured. |
| F10–F11 | Screen context and grounding | User-described | Screen Recording preflight is in the tree. Live grounding is unmeasured. |
| F12–F21 | Point through 3D | User-described | `VoiceVisualKind` validates every kind. The live overlay draws the four `TalkDraw` shapes in the table above. Chart, image, and the five 3D kinds become the `Question` card. `VisualCapabilityMatrix` rows `spec-F12` through `spec-F21` store the status string `tested`. That string is not an execution result for `f808aa66`. |
| F22 | Roadster | User-described | `VoiceVisualRoadsterFixture` and `RoadsterFixture` are both in the tree. They are different wires. No recording. |
| F23 | Composer outline | User-described. A screenshot is not geometry. | `VoiceVisualComposerFixture` is in the tree and uses caller-supplied bounds. `VisualCapabilityMatrix` row `spec-F23` stores `notStarted`. Live edge error is unmeasured. |
| F24 | Speech/visual sync | Proposed budgets | `VoiceVisualFakeClock` and `FixturePlaybackClock` are both in the tree. The live TalkDraw path uses `ExplainBeatSchedule` at 0.7 s. Live sync is unmeasured. |
| F25 | Walkthrough verification | User-described | `WalkthroughMachine` is in the tree. An on-screen journey is unmeasured. |
| F26 | Edits | User-described | The t89u reducer refuses an assistant patch of a user-owned object. `RoadsterFixture` follow-up edits the thrust arrow on the explanation wire. |
| F27 | Approval and policy | User-described | `PolicyEngine` is in the tree. The t89u approval payload is a separate closed set. |
| F28 | Scene persistence | User-described | `SceneSnapshotStore` is in the tree. It does not store a `VoiceVisualScene`. |
| F29–F37 | Remaining guidance and performance | User-described or proposed | `VisualGuidance` marks scroll, hover, and click. `VisualMarkPolicy.performsUserAction` returns false. No performance number is in this checkout. |
| F38 | Reference parity | Unmeasured | No recording in this checkout. |

Harness files named by `qa/feature-map.json`, still without an execution result in this note: `Tests/ZeusCoreTests/VoiceVisualSceneTests.swift`, `VoiceVisualFixtureTests.swift`, and `VoiceVisualExplainTests.swift`.
