# Voice and visual inventory (t89u)

Checked against this branch on 2026-12-05. Evidence labels follow the spec: **Observed** is something read in this repo or measured here. **User-described** is a Tony requirement. **Proposed** is an implementation choice. **Unmeasured** has no authorized reference recording and no device number. Nothing here is a claim about HeyClicky’s private code, models, or providers, and nothing here is parity.

## Checkout

| Item | What this tree actually has | Evidence |
| --- | --- | --- |
| App | Swift package `Zeus`, macOS 14.2 (`Package.swift`). Native app target `Sources/Zeus`. | Observed |
| Speech packages | FluidAudio 0.18.0, Argmax Swift 1.1.1 (`Package.resolved`). WhisperKit is selected by Scribe (`Sources/Zeus/Scribe/ScribeTranscriberBridge.swift`). FluidAudio diarization is Scribe-only. | Observed |
| TTS | `Sources/Zeus/Voice/Speaker.swift` queues lines and can use the system `AVSpeechSynthesizer` plus configured cloud engines. `onStart` fires when a line’s audio starts. That is not a sample playhead. | Observed |
| Older scene wire | `Sources/ZeusCore/Explanation/ExplanationProtocol.swift`, `ExplanationReducer.swift`, `ExplanationPlayback.swift`. Beat cues follow real playback observations. Different JSON from the t89u `generationId` / `visualCue` event. Left in place. | Observed |
| Overlay | `Sources/Zeus/Explanation/ExplanationOverlay.swift` is click-through (`ignoresMouseEvents = true`). | Observed |
| Screen read | `Sources/Zeus/Pointing/ScreenTextFinder.swift` returns nothing unless Screen Recording is already granted. It does not prompt. Each recognized word is its own box, and a longer line is kept for a phrase point. | Observed |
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
| Overlay, composer fixture B | Sibling slice | Not started here. |
| Playback clock for a general explain | `VoiceVisualExplainScheduler` in `VoiceVisualExplain.swift` calls `VoiceVisualFakeClock`. Cue `atMs` is the phrase start in samples. Overlay marks for that phrase use the same playhead. Live TTS and a player clock are not run here. |
| General explain path | `Sources/ZeusCore/VoiceVisual/VoiceVisualExplain.swift` | Any explain-shaped ask becomes rings, an arrow, ink, a label, and a card, plus spoken lines in the same turn. A valid model JSON array is the scene. Its target id and capture revision are replaced by Zeus's grounding. A single caller-supplied OCR word inside the display moves the ring, the arrow, and the underline onto that word. A longer line does not take the ring when that word box exists. A secret line is not a landing place. A draft that is only a ring still gains an arrow, ink, and a card. The scheduler places those marks on the sample clock. The Roadster, composer, and Tesla-fly fixtures stay examples, not the only content. Live model calls are not made here. |
| Walkthrough, policy, persistence | Sibling slice. Cancellation already drops turn-scoped assistant objects and keeps persistent ones and user-owned objects. | Not started here. |

## Matrix

Zeus status is `not started`, `tested` (portable contract only), or `blocked`. `matched` is not used. F38 stays unmeasured. `qa/parity-capture` does not capture the screen, the microphone, or system audio. Consent is not a recording. Named beats reach `qa/beat-compare` only after Tony supplies files. This checkout has no authorized recording, and the evidence does not invent a matched score.

| ID | Capability | Reference evidence | Zeus status |
| --- | --- | --- | --- |
| F01–F07 | Onboarding, home, talk, type, dictation | User-described | Existing Zeus modules. Not re-audited as passing in this slice. |
| F08 | Speech output | User-described | `Speaker` exists. Sample-clock sync unmeasured. |
| F09 | Barge-in | User-described | Protocol cancellation drops turn marks. Live barge-in unmeasured. |
| F10–F11 | Screen context and grounding | User-described | Screen Recording preflight exists. Live grounding unmeasured. |
| F12–F21 | Point through 3D | User-described | Kinds validate. No new renderer in this slice. |
| F22 | Roadster | User-described | Protocol hook tested: seven phrase cues, ramp jump kept separate from hypothetical hover, follow-up scales only the thrust arrow. No renderer and no recording. |
| F23 | Composer outline | User-described. The example event decodes. A screenshot is not geometry. | Hook tested from caller-supplied bounds. Live edge error unmeasured. |
| F24 | Speech/visual sync | Proposed budgets | A non-fixture explain schedules cues and overlay marks on the fake clock. Live sync unmeasured. |
| F25–F37 | Walkthrough through performance | User-described or proposed | Not started here, except user-edit rejection and scoped clear in the reducer. |
| F38 | Reference parity | Unmeasured | No capture and no authorized recording in this checkout. Evidence: `qa/parity-capture/f38-capture-posture.json`. |
