# Voice and visual inventory (t89u)

Checked against this branch on 2026-12-06. Evidence labels follow the spec: **Observed** is something read in this repo or measured here. **User-described** is a Tony requirement. **Proposed** is an implementation choice. **Unmeasured** has no authorized reference recording and no device number. Nothing here is a claim about HeyClicky’s private code, models, or providers, and nothing here is parity.

## Checkout

| Item | What this tree actually has | Evidence |
| --- | --- | --- |
| App | Swift package `Zeus`, macOS 14.2 (`Package.swift`). Native app target `Sources/Zeus`. | Observed |
| Speech packages | FluidAudio 0.18.0, Argmax Swift 1.1.1 (`Package.resolved`). WhisperKit is selected by Scribe (`Sources/Zeus/Scribe/ScribeTranscriberBridge.swift`). FluidAudio diarization is Scribe-only. | Observed |
| TTS | `Sources/Zeus/Voice/Speaker.swift` queues lines and can use the system `AVSpeechSynthesizer` plus configured cloud engines. `onStart` fires when a line’s audio starts. That is not a sample playhead. | Observed |
| Older scene wire | `Sources/ZeusCore/Explanation/ExplanationProtocol.swift`, `ExplanationReducer.swift`, `ExplanationPlayback.swift`. Beat cues follow real playback observations. Different JSON from the t89u `generationId` / `visualCue` event. Left in place. | Observed |
| Overlay | `Sources/Zeus/Explanation/ExplanationOverlay.swift` is click-through (`ignoresMouseEvents = true`). | Observed |
| Screen read | `Sources/Zeus/Pointing/ScreenTextFinder.swift` returns nothing unless Screen Recording is already granted. It does not prompt. | Observed |
| Point ring and 3s dismiss | `#946` point path and `TalkVisualPresenter.autoHideSeconds` (3). Not changed in the protocol slice. | Observed |
| Local Tesla sketch | `ExplainShowcase` on this branch speaks a short lift explanation and draws a pen, rings, an arrow, and cards. It is not the t89u scene protocol and it is not a measured HeyClicky match. | Observed |
| Microphone copy | `Resources/Info.plist` has `NSMicrophoneUsageDescription`. | Observed |
| Reference recording | No authorized HeyClicky or Zeus comparison video is in this checkout. | Unmeasured |

Linux ran the portable voice-visual tests. It did not play audio, draw an AppKit overlay, grant Screen Recording, or capture a display.

## This slice

| Piece | Path | Status |
| --- | --- | --- |
| Scene protocol, validator, reducer | `Sources/ZeusCore/VoiceVisual/VoiceVisualScene.swift` | Codable version-1 events. Every event type has a typed payload. Kinds and operations are the spec list. Unknown fields, nonfinite numbers, URL assets, sequence gaps, and assistant edits of user-owned objects do not change the previous scene. Audio on the wire is `pcm-s16le-mono` behind an asset id. Unknown schema versions fail closed. Credentials are not in the event. |
| Fake clock foundation | `Sources/ZeusCore/VoiceVisual/VoiceVisualFakeClock.swift` | Implemented and tested. Playhead moves only by samples. Phrase spans are cumulative sample counts. Pause, seek, lateness, and a cancelled generation are pure functions. No wall clock and no TTS. |
| Overlay, composer fixture B | `VoiceVisualComposerFixture` plus `HeyClickyParityHarness` | Protocol hook only. The outline uses caller bounds, refuses to send, and sits inside the proposed point budgets below. The live overlay is not drawn here. |
| PlaybackClock, CueScheduler, live TTS sync | `VoiceVisualFakeClock` and `HeyClickyBudgets` | Fixture clock and proposed onset budget are scored. Live playback sync is unmeasured. |
| General explain path | `Sources/ZeusCore/VoiceVisual/VoiceVisualExplain.swift` | Any explain-shaped ask becomes rings, an arrow, ink, a label, and a card, plus spoken lines in the same turn. A valid model JSON array is the scene. Its target id and capture revision are replaced by Zeus's grounding. The Roadster and composer fixtures stay regression hooks, not the only content. Live model calls are not made here. |
| Walkthrough, policy, persistence | `qa/assistant-guidance-matrix.json` | Portable contracts for the rows that exist. Not reference parity, and not part of this voice-visual file set. |

## Matrix

The executable rows are `HeyClickyMasterMatrix` and `HeyClickyParityHarness`. Zeus status below is `not started`, `tested` (portable contract or fixture clock only), or `blocked`. `matched` is not used. F38 stays unmeasured. `measuredPass` on the harness stays false.

Proposed budgets, fixture clock only:

| Budget | Proposal | What it is not |
| --- | --- | --- |
| Cue onset | 80 ms at the phrase-start sample | A device p95 or a HeyClicky latency |
| Composer outline | Declared offset median 3 pt, max 6 pt, corner radius within 4 pt of the caller | A live edge measurement |
| Short overlay | `TalkDraw.maxMarks` is 6. The Roadster hook keeps 7 phrase cues and is not clipped | A frame-time budget |

| ID | Capability | Reference evidence | Zeus status |
| --- | --- | --- | --- |
| F01–F07 | Onboarding, home, talk, type, dictation | User-described | Existing Zeus modules. Not re-audited as passing in this slice. |
| F08 | Speech output | User-described | `Speaker` exists. Sample-clock sync unmeasured. |
| F09 | Barge-in | User-described | Protocol cancellation drops turn marks. Live barge-in unmeasured. |
| F10–F11 | Screen context and grounding | User-described | Screen Recording preflight exists. Live grounding unmeasured. |
| F12–F21 | Point through 3D | User-described | Kinds validate. Section 13 rules live in `VisualCapabilityMatrix`. No new renderer in this slice. |
| F22 | Roadster | User-described | Protocol hook tested: seven phrase cues, ramp jump kept separate from hypothetical hover, follow-up scales only the thrust arrow. The parity harness refuses to clip those cues to the six-mark overlay. No renderer and no recording. |
| F23 | Composer outline | User-described. The example event decodes. A screenshot is not geometry. | Hook tested from caller-supplied bounds against the proposed point budgets. Live edge error unmeasured. `spec-F23` in `VisualCapabilityMatrix` stays not started. |
| F24 | Speech/visual sync | Proposed 80 ms onset on the fixture clock | Phrase starts score inside that budget. A later sample stays late. Cancel drops the cue. Live sync unmeasured. |
| F25–F37 | Walkthrough through performance | User-described or proposed | Portable rows that exist are in `qa/assistant-guidance-matrix.json`. They are not reference parity. Live performance is unmeasured. |
| F38 | Reference parity | Unmeasured | No authorized recording in this checkout. A supplied recording id does not become a measured pass. |

Holds kept by the harness: Soft Digests off, menu-bar toolkit item 754 unimplemented, Cap3 not restored, Metis unchanged, invent remasure parked.
