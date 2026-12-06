# Glass whiteboard overlay

This is the Zeus host for a transparent drawing overlay. It is original native code.
The public whiteboard inventory (shapes, arrows, ink, text, notes, pan and zoom, undo,
stroke weight, color, dash, and a sketch stroke) was used only as a feature list.
No Quire, Excalidraw, rough.js, or REA source is included. Nothing here claims to
contain another product's private code.

The board fill is clear. The desktop shows through. A small translucent chip holds
the tools inside the screen area that is not covered by the menu bar or the Dock.
Clicks pass through empty glass, including while a tool is armed and while a text
field exists. The field is key only while the pointer is on that field, and it is
not the key window over empty glass. Highlight, note, label, badge, and pill fills
do not take a click while the glass is passive. Arming a tool does not capture the
desktop. A press on that empty glass is remembered from whichever monitor saw it,
this app or another, and drawing starts only after the pointer travels.
The panel is click-through before it is ordered front. Hiding the glass clears
the armed tool. The host clock runs only after the overlay is shown.

## What this host owns

| Piece | Path |
| --- | --- |
| Points, camera, display frames, callout placement | `Sources/ZeusCore/Whiteboard/WhiteboardOverlayGeometry.swift` |
| Arc-length reveal, easing, fade, move, pulse, sketch stroke | `Sources/ZeusCore/Whiteboard/WhiteboardOverlayMotion.swift` |
| Marks, chrome policy, scene projection | `Sources/ZeusCore/Whiteboard/WhiteboardOverlayModel.swift` |
| Session, hit testing, undo, persistence | `Sources/ZeusCore/Whiteboard/WhiteboardOverlaySession.swift` |
| Replaceable reference tools and the session harness | `Sources/ZeusCore/Whiteboard/WhiteboardHostTools.swift` |
| Explanation geometry draft | `Sources/ZeusCore/Whiteboard/WhiteboardExplanationDraft.swift` |
| Transparent `NSPanel` | `Sources/Zeus/Whiteboard/WhiteboardGlassOverlay.swift` |

The status-item menu item **Whiteboard Overlay** shows and hides the panel.
Quit hides it. The top bar is unchanged.

## Extension points

Sibling agents own tool replacement and explanation-protocol wiring. They should
not need to edit this host.

- `WhiteboardGlassOverlay.shared.registerTool` replaces a slot with the same id.
  Reference tools fill only ids that are still empty, and only when
  `usesReferenceTools` is true. Set that false before `show` to keep a sibling set.
- `projection()` returns `zeus.whiteboard.overlay` version 1. Space is
  `overlayLocalTopLeftYDown`: logical points, top-left origin, y down.
  `explanationKind` uses the existing scene kinds (`roundedRectangle`, `path`,
  `arrow`, `ring`, `label`, `card`, `highlight`, `connector`, and the rest of
  `WhiteboardMarkKind.explanationKind`). `hostKind` keeps the whiteboard kind.
  Build `ExplanationObject` values in the sibling and validate them with
  `ExplanationSceneReducer`. This host does not edit that protocol.
- `WhiteboardExplanationDraft` turns one host mark into the geometry fields that
  reducer already allows. Space is canvas. A size uses `z = 0`. A pill is a badge.
  Point, ring, and badge carry radius only. A rectangle, highlight, or card carries
  size and a corner radius when the mark has one. A label carries no geometry
  parameters. An arrow or underline carries exactly two points. An ellipse, diamond,
  line, ink, or freehand path carries two or more points. A connector carries
  `fromID` and `toID` only. A mark that cannot satisfy that shape is skipped.
  The draft does not call the reducer.
- `adopt(projection:)` and `adopt(_:)` put marks back on the glass. A user-locked
  mark rejects an assistant update.
- `externalPlayhead` replaces the local presentation clock. Until a voice sibling
  sets it, cue timing uses the host clock. That clock is not a speech alignment.

## Coordinate contract

Display-local points match the explanation canvas plane. Normalized points are
`u = x / width`, `v = y / height`, y down. AppKit global points are bottom-left.
The y flip matches `ExplanationCaptureGeometry.globalPoint`. Backing scale is
stored and is not used as a pixel size. Negative display origins round-trip.

## Callout placement

Labels, badges, and pills are placed around their anchor: above, below, left, right,
then the four diagonals, with an 8 point gap. The score keeps the frame inside the
display, then clear of other mark bounds, then the earlier candidate, so the same
scene does not hop. Above wins a tie. If none of those fit, the frame is clamped
inside the display, scaled down when it is larger than the display, and `compact`
is true. `WhiteboardLabelPlacement.place` is pure. It does not animate. Reduced
Motion snaps to that final frame.

## Merge notes

- **#947 scene kinds.** The projection names those kinds. It does not add a wire
  kind and does not decode model code.
- **#950 Roadster and #951 composer outline.** Those fixtures and the explanation
  overlay / composer files are not edited here. The glass panel is a separate
  nonactivating panel at `.floating`. Zeus Desk (#754) is a separate program and
  is not linked into this host. Soft digests are not used. Agent marks and user
  marks share one session:
  `owner` is `assistant` or `user`, `scope` is `turn` or `persistent`. Clearing a
  turn removes turn marks and keeps persistent user marks.
- **Passive explain-draw** stays click-through, including a badge and a pill.
  Arming Rect, Ellipse, Diamond, Arrow, Line, Ink, Text, Note, Eraser, or Hand
  keeps empty glass click-through until the pointer travels into a stroke. A
  click that does not move does not capture. Select does not capture empty glass.
  **Done** disarms. The tool chip stays an accessibility target while empty glass
  does not.

## Traceability

| ID | Capability | Evidence | Status |
| --- | --- | --- | --- |
| W01 | Clear board, no paper fill | `WhiteboardChromePolicy.boardFillOpacity == 0`, every presented `fillOpacity` at most `WhiteboardLimits.maxFillOpacity` (0.4), chip frame under a quarter of the panel | Tested in `WhiteboardOverlayTests` on the portable host. Native window not executed here. |
| W02 | Click-through except ink, chip, and a stroke that has started to travel | `policy(at:)` and `WhiteboardGlassHost.tracksEmptyGlassPress` | Tested. Mouse-down on empty glass while a tool is armed stays click-through, whether the monitor is local or global. A click that does not move does not capture. A passive badge or pill does not capture. |
| W03 | Select, rect, diamond, ellipse, arrow, line, ink, text, note, eraser, hand | Reference slots, harness | Tested as a session script. A sibling may replace any slot id. |
| W04 | Pan, zoom, undo, redo | Camera and undo stack | Zoom anchor and undo/redo tested. Pan is the Hand slot. |
| W05 | Stroke weight, color, dash, sketch | Style chip and `WhiteboardSketch` | Sketch determinism tested. Roughness 0 is the clean polyline. Chip actions are session methods. |
| W06 | Arc-length reveal, easeInOut, reduced motion | `WhiteboardMotion` | Tested. Reduced Motion snaps an in-progress cue to its end. Not a measured frame time. |
| W07 | Fade, move, pulse cues | `WhiteboardCueKind` and `WhiteboardOverlayHarness.motion` | Fade multiplies opacity and omits a zero-opacity mark. Move is halfway from the cue's `from` to `to` at the midpoint; Reduced Motion snaps to the end once the cue has started. Pulse stays inside 0.75...1 and Reduced Motion leaves opacity unchanged. Arc-length reveal still passes. Tested on the host clock. Not audio sync. |
| W08 | Persist and clear | `encode` / `restore`, `clear(scope:)` | Round-trip and turn-vs-persistent clear tested. File is not written to a user vault. |
| W09 | User edit wins | `userLocked` | Tested against an assistant adopt. |
| W10 | Overlay coordinate contract | `WhiteboardCoordinates` | Negative-origin round trip tested. |
| W11 | Point, ring, frame, highlight, label, card, connector | Mark kinds and projection | Point, ring, highlight, label, and card are placed by the harness. Frame is placed in the projection test. A connector with missing ends draws nothing. |
| W12 | Badge, pill, underline | Kinds on the model and the harness | The harness places a badge, a pill, and an underline. Label, badge, and pill bounds come from callout placement. Tested on the portable host. Not a macOS window run. |
| W13 | Charts, images, 3D | Existing explanation renderers | Not this host. Deferred to the scene-protocol sibling. |
| W14 | Voice clock, Roadster, composer outline | #950 / #951 | Not measured. `externalPlayhead` is the hook. Those files were not edited. |
| W15 | macOS panel, VoiceOver, Spaces, multi-display | `WhiteboardGlassOverlay` | Implemented as one panel on the main screen. Not executed on macOS in this run. `WhiteboardGlassHost.accessibilityTarget` keeps the chip, a mark, and a live editor named. Empty glass is the desktop, including while the panel ignores the mouse. |
| W16 | Callout placement | `WhiteboardLabelPlacement` | Tested. Above wins a tie, then the rest of the candidate order. A miss sets `compact` and stays inside the display. Reduced Motion snaps; the placer does not travel. |
| W17 | Explanation geometry draft | `WhiteboardExplanationDraft` | Tested for a rectangle, arrow, label, connector, and ink. Only the reducer's keys for that kind. Canvas space. Size `z` is 0. This host does not call the reducer. |

Portable check: `portable-whiteboard-overlay`.

```sh
python3 qa/portable-core/prepare.py --group whiteboard-overlay --run --jobs 2
```

That command does not show the panel, grant permissions, or install the app.
