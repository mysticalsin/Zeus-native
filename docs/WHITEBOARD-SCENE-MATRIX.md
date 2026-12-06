# Whiteboard scene matrix

Whiteboard strokes join the existing t89u scene protocol (`VoiceVisualKind` in `Sources/ZeusCore/VoiceVisual/VoiceVisualScene.swift`, pull request #947). Freehand, sticky, and shape are cases on that enum. They are not a second schema.

Agent explain-draw marks and user whiteboard strokes are objects in one `VoiceVisualScene`. The transparent overlay host is a sibling (ZEU-42) and is assumed here: this slice does not open a panel. The tool surface is a sibling (ZEU-43) and is assumed to call `WhiteboardStrokes`. Pull request #754 is not part of this change. Soft digests are not evidence.

`WhiteboardCueBridge` resolves phrase starts with `VoiceVisualFakeClock`, the sample clock #947 told `CueScheduler` to call. `deliver(to:)` passes media time in seconds, duration in seconds, persistence `turn` or `persistent`, and kind `reveal`, `hold`, or `pulse`. Those are the arguments of `SpeechCueSession.scheduleCue` from #948. This branch does not link that type. A passing bridge test is not a live speaker measurement and not HeyClicky parity.

Evidence categories: `proposed` means a Zeus engineering choice from the product spec. `user-described` means the requested shared transparent overlay. Nothing in this table is an observed reference recording.

| ID | Capability | Evidence | Implementation path | Normal test | Failure test | Accessibility | Measurement | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| WB1 | Freehand stroke kind | proposed | `VoiceVisualKind.freehand`, `WhiteboardStrokes.freehand` | `freehandStickyAndShapeShareOneSceneWithAnExplainDrawFrame` | `malformedWhiteboardStrokesAreRejected` | `accessibleDescription` is required | not a placement budget | tested on the decoder |
| WB2 | Sticky note kind | proposed | `VoiceVisualKind.sticky` | same shared-scene test | URL text is `executableContent` | description defaults to the note id | not a layout measurement | tested on the decoder |
| WB3 | Shape strokes: rectangle, ellipse, triangle, line | proposed | `VoiceVisualKind.shape` plus `VoiceVisualShape` | ellipse builds; rectangle shares the scene | missing size, zero-length line, collinear triangle | description required | not a geometry budget | tested on the decoder |
| WB4 | One scene for explain-draw and whiteboard | user-described | `VoiceVisualScene.objects` | frame, ink, sticky, and shape together | turn clear keeps the user sticky and the persistent shape | text of the sticky remains | unmeasured on a display | tested in memory; overlay host not this slice |
| WB5 | Reducer hook, user edit wins | proposed | `VoiceVisualSceneReducer.applyUserStroke` | `aUserStrokeSurvivesAnAssistantPatch` | assistant patch throws `userEditKept` and the scene is unchanged | user text is kept | revision only | tested |
| WB6 | CueScheduler handoff | proposed | `WhiteboardCueBridge.handoffs` and `deliver` | phrase starts are 0 s and 1 s, kinds `reveal` | unresolved phrase stays `pending` until `useStaticFallback` | order of handoffs follows schedule order | fake-clock milliseconds, not a device p95 | tested against a recorder; `CueScheduler` type is on #948 and is not linked |
| WB7 | Voice and draw on one sample clock | proposed | `VoiceVisualFakeClock` plus `apply` | `voiceAndDrawStayOnOneSampleClock` | the later phrase's stroke stays at reveal 0 while the first is moving | reduced motion covered by WB8 | 100 ms into a 400 ms stroke is ease(0.25) = 0.15625 | tested on the fake clock |
| WB8 | Pause, seek, barge-in, late pulse | proposed | `WhiteboardCueBridge` | pause holds reveal; seek back restores the prefix | a pulse past its window has reveal 0 and `obsolete` | persistent and user marks remain after barge-in | not a hardware latency | tested on the fake clock |
| WB9 | Reduced motion | proposed | `reducedMotion` on the bridge | finished stroke at the cue sample | a cancelled clock does not clear a persistent reveal | immediate state, no travel | not a display frame time | tested |
| WB10 | Snapshot persistence | proposed | `WhiteboardSceneStore` | `aWhiteboardSceneRoundTripsAndABadFileDoesNot` | unknown version, oversized bytes, symlink | user sticky text round-trips | byte cap 262144 | tested with a temp file; no user vault |
| WB11 | Stroke duration clamp 300–500 ms | proposed | `WhiteboardCueTiming.clampedRevealMs` | 400 ms stays 400 | 100 ms becomes 300; 900 ms becomes 500 | clamp does not drop the stroke | the bounds are the proposed window | tested |
| WB12 | Static fallback label | proposed | `useStaticFallback` | quality string is `staticFallback`, time 0 | it is not reported as word alignment | the stroke can still show | unmeasured against speech | tested |
| F14 | Path reveal by arc length | proposed | `reveal` on freehand and shape | prefix follows playhead | malformed paths rejected in WB3 | description kept | not 60 Hz frame time | tested as a fraction, not as pixels |
| F24 | Speech and visual sync | proposed | same bridge | pause, seek, phrase order | late pulse skipped; buffering is the fake clock's pause and audible limit, which this clock does not model as audio | reduced motion keeps order | fake clock only | tested; live p95 not run |
| F26 | Edit one object | proposed | user stroke revision | one freehand gains a point | conflicting assistant patch refused | unrelated sticky is a different id | revision 2 | tested |
| F35 | Accessibility | proposed | `accessibleDescription` | descriptions are stored on each stroke | a visual-only mark is not accepted without one from the decoder default | VoiceOver, contrast, and keyboard were not run | unmeasured | implemented for the description field; device path not run |
| F36 | Reject executable stroke text | proposed | decoder `executableContent` | a normal note is stored | `https://` in a sticky is rejected | no script runs | not a fuzz corpus | tested for the URL case |
| F38 | Reference parity | unmeasured | none | none | none | none | no authorized recording | unmeasured |
| ZEU-42 | Transparent overlay host | user-described | `WhiteboardSceneLink` adopts the #956 session at `36d407da`. Callouts and the harness report stay there. Empty glass is not key while text is edited | `whiteboardStrokesAdoptOntoTheGlassOverlay`, `glassHostKeepsCalloutsPassThroughAndHarnessMeasures` | a locked user note rejects an assistant copy; empty glass ignores the pointer; a future cue stays off the glass | descriptions travel with the marks; labels, badges, and pills use `WhiteboardLabelPlacement` | clear fill, chip area, and motion fields on the harness report; no window opened | tested on that session; the macOS panel was not opened |
| ZEU-43 | Whiteboard tool UI | proposed | sibling calls `WhiteboardStrokes` | not this slice | not this slice | not this slice | not this slice | not started here |

Command and observed result on Linux, Swift 6.0.3:

```sh
PATH="$HOME/swift-6/usr/bin:$PATH" python3 qa/portable-core/prepare.py --group voice-visual --group whiteboard-overlay --output /tmp/zeus-whiteboard-voice-visual-16 --run --jobs 4
```

Result: voice-visual `Test run with 22 tests passed`; whiteboard-overlay `Test run with 15 tests passed`. The host is #956 tip `36d407da` except one line in `resolve`: a cue that has not started sets reveal to 0. Labels, badges, and pills still use `WhiteboardLabelPlacement`. Empty glass still passes the click while text is editing, and that empty glass is not key. The harness report keeps fill, chip area, and motion. That run did not build the Zeus app, open a window, play speech, or grant Screen Recording. The macOS panel was not opened.
