# Whiteboard scene matrix

Whiteboard strokes join the existing t89u scene protocol (`VoiceVisualKind` in `Sources/ZeusCore/VoiceVisual/VoiceVisualScene.swift`, pull request #947). Freehand, sticky, and shape are cases on that enum. They are not a second schema.

Agent explain-draw marks and user whiteboard strokes are objects in one `VoiceVisualScene`. This change also contains the transparent glass host. It does not open that panel. The tool-slot UI that would replace the reference tools is still a sibling (ZEU-43) and is assumed to call `WhiteboardStrokes`. Pull request #754 is not part of this change. Soft digests are not evidence.

`WhiteboardCueBridge` resolves phrase starts with `VoiceVisualFakeClock`, the sample clock #947 told `CueScheduler` to call. `deliver(to:)` passes media time in seconds, duration in seconds, persistence `turn` or `persistent`, and kind `reveal`, `hold`, or `pulse`. Those are the arguments of `SpeechCueSession.scheduleCue` from #948. This branch does not link that type. A passing bridge test is not a live speaker measurement and not HeyClicky parity.

Evidence categories: `proposed` means a Zeus engineering choice from the product spec. `user-described` means the requested shared transparent overlay. Nothing in this table is an observed reference recording.

| ID | Capability | Evidence | Implementation path | Normal test | Failure test | Accessibility | Measurement | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| WB1 | Freehand stroke kind | proposed | `VoiceVisualKind.freehand`, `WhiteboardStrokes.freehand` | `freehandStickyAndShapeShareOneSceneWithAnExplainDrawFrame` | `malformedWhiteboardStrokesAreRejected` | `accessibleDescription` is required | not a placement budget | tested on the decoder |
| WB2 | Sticky note kind | proposed | `VoiceVisualKind.sticky` | same shared-scene test | URL text is `executableContent` | description defaults to the note id | not a layout measurement | tested on the decoder |
| WB3 | Shape strokes: rectangle, ellipse, triangle, line | proposed | `VoiceVisualKind.shape` plus `VoiceVisualShape` | ellipse builds; rectangle shares the scene | missing size, zero-length line, collinear triangle | description required | not a geometry budget | tested on the decoder |
| WB4 | One scene for explain-draw and whiteboard | user-described | `VoiceVisualScene.objects` and `WhiteboardSceneLink` | frame, ink, sticky, and shape together; a local explain plan adopts onto the glass | turn clear keeps the user sticky and the persistent shape | text of the sticky remains | unmeasured on a display | guards are in this change; the NSPanel was not opened |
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
| ZEU-42 | Transparent overlay host | user-described | `WhiteboardSceneLink` adopts the glass session included in this change. Callouts and the harness report stay on that session. Empty glass is not key while text is edited | `whiteboardStrokesAdoptOntoTheGlassOverlay`, `glassHostKeepsCalloutsPassThroughAndHarnessMeasures`, `aLocalExplainDrawAdoptsOntoTheClearGlass` | a locked user note rejects an assistant copy; empty glass ignores the pointer; a future cue stays off the glass | descriptions travel with the marks; labels, badges, and pills use `WhiteboardLabelPlacement` | clear fill, chip area, and motion fields on the harness report; no window opened | the macOS panel was not opened |
| ZEU-43 | Whiteboard tool UI | proposed | sibling calls `WhiteboardStrokes` | not this slice | not this slice | not this slice | not this slice | not started here |

This branch starts at main `f808aa660e778c5aecc8c0e64328ca9e9a8651ea` (#950). Roadster fixture files from that commit stay. The glass host files are in this change. They match the reviewed host that assigns panel opacity. `NSWindow.isOpaque` is not overridden. `WhiteboardOverlaySession.resolve` sets reveal to 0 when a cue has not started. Labels, badges, and pills use `WhiteboardLabelPlacement`. Empty glass passes the click while text is editing, and that empty glass is not key. The harness report keeps fill, chip area, and motion.

Counts recorded against any earlier host, including `36d407da`, are not a result for this tip. Soft digests are not evidence.

On this checkout, Swift 6.0.3 (`swift-6.0.3-RELEASE`, `x86_64-unknown-linux-gnu`) ran the portable packages. The logs printed:

- `python3 qa/portable-core/prepare.py --group voice-visual --run --jobs 2` — `✔ Test run with 25 tests passed after 0.013 seconds.`
- `python3 qa/portable-core/prepare.py --group whiteboard-overlay --run --jobs 2` — `✔ Test run with 16 tests passed after 0.009 seconds.`
- `python3 qa/portable-core/prepare.py --group roadster-visuals --run --jobs 2` — `✔ Test run with 11 tests passed after 0.119 seconds.`

Those commands did not build the Zeus app, open a window, play speech, or grant Screen Recording. The macOS panel was not opened. `python3 -m unittest` accepted the feature map and the regression registry on this tree. That acceptance is not a Swift result.
