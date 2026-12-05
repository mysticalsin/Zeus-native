# Glass whiteboard overlay

This is the Zeus host for a transparent drawing overlay. It is original native code.
The public whiteboard inventory (shapes, arrows, ink, text, notes, pan and zoom, undo,
stroke weight, color, dash, and a sketch stroke) was used only as a feature list.
No Quire, Excalidraw, rough.js, or REA source is included. Nothing here claims to
contain another product's private code.

The board fill is clear. The desktop shows through. A small translucent chip holds
the tools. Clicks pass through empty glass. They land on the overlay only for a
stroke, a note, the chip, or while a drawing tool is explicitly armed.

## What this host owns

| Piece | Path |
| --- | --- |
| Points, camera, display frames | `Sources/ZeusCore/Whiteboard/WhiteboardOverlayGeometry.swift` |
| Arc-length reveal, easing, sketch stroke | `Sources/ZeusCore/Whiteboard/WhiteboardOverlayMotion.swift` |
| Marks, chrome policy, scene projection | `Sources/ZeusCore/Whiteboard/WhiteboardOverlayModel.swift` |
| Session, hit testing, undo, persistence | `Sources/ZeusCore/Whiteboard/WhiteboardOverlaySession.swift` |
| Replaceable reference tools | `Sources/ZeusCore/Whiteboard/WhiteboardHostTools.swift` |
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
- `adopt(projection:)` and `adopt(_:)` put marks back on the glass. A user-locked
  mark rejects an assistant update.
- `externalPlayhead` replaces the local presentation clock. Until a voice sibling
  sets it, cue timing uses the host clock. That clock is not a speech alignment.

## Coordinate contract

Display-local points match the explanation canvas plane. Normalized points are
`u = x / width`, `v = y / height`, y down. AppKit global points are bottom-left.
The y flip matches `ExplanationCaptureGeometry.globalPoint`. Backing scale is
stored and is not used as a pixel size. Negative display origins round-trip.

## Merge notes

- **#947 scene kinds.** The projection names those kinds. It does not add a wire
  kind and does not decode model code.
- **#950 Roadster and #951 composer outline.** Those fixtures and the explanation
  overlay / composer files are not edited here. The glass panel is a separate
  nonactivating panel at `.floating`. Agent marks and user marks share one session:
  `owner` is `assistant` or `user`, `scope` is `turn` or `persistent`. Clearing a
  turn removes turn marks and keeps persistent user marks.
- **Passive explain-draw** stays click-through. Arming Rect, Ellipse, Diamond,
  Arrow, Line, Ink, Text, Note, Eraser, or Hand is the explicit drawing mode and
  captures the glass until **Done**. Select does not capture empty glass.

## Traceability

| ID | Capability | Evidence | Status |
| --- | --- | --- | --- |
| W01 | Clear board, no paper fill | `WhiteboardChromePolicy.boardFillOpacity == 0`, panel `isOpaque == false` | Tested in `WhiteboardOverlayTests` on the portable host. Native window not executed here. |
| W02 | Click-through except ink, chip, and armed drawing | `policy(at:)` | Tested. 30 Hz pointer sample can miss a click in the same frame the cursor enters a stroke. |
| W03 | Select, rect, diamond, ellipse, arrow, line, ink, text, note, eraser, hand | Reference slots, harness | Tested as a session script. A sibling may replace any slot id. |
| W04 | Pan, zoom, undo, redo | Camera and undo stack | Zoom anchor and undo/redo tested. Pan is the Hand slot. |
| W05 | Stroke weight, color, dash, sketch | Style chip and `WhiteboardSketch` | Sketch determinism tested. Roughness 0 is the clean polyline. Chip actions are session methods. |
| W06 | Arc-length reveal, easeInOut, reduced motion | `WhiteboardMotion` | Tested. Reduced Motion snaps an in-progress cue to its end. Not a measured frame time. |
| W07 | Fade, move, pulse cues | `WhiteboardCueKind` | Implemented on the session clock. Not covered by the harness. Not audio sync. |
| W08 | Persist and clear | `encode` / `restore`, `clear(scope:)` | Round-trip and turn-vs-persistent clear tested. File is not written to a user vault. |
| W09 | User edit wins | `userLocked` | Tested against an assistant adopt. |
| W10 | Overlay coordinate contract | `WhiteboardCoordinates` | Negative-origin round trip tested. |
| W11 | Point, ring, frame, highlight, label, card, connector | Mark kinds and projection | Ring, frame, highlight, label, and card covered. A connector with missing ends draws nothing. |
| W12 | Badge, pill, underline | Kinds on the model | Renderer draws them. No harness step. |
| W13 | Charts, images, 3D | Existing explanation renderers | Not this host. Deferred to the scene-protocol sibling. |
| W14 | Voice clock, Roadster, composer outline | #950 / #951 | Not measured. `externalPlayhead` is the hook. Those files were not edited. |
| W15 | macOS panel, VoiceOver, Spaces, multi-display | `WhiteboardGlassOverlay` | Implemented as one panel on the main screen. Not executed on macOS in this run. Accessibility label follows the hit mark while the panel is accepting clicks; pass-through glass is hidden from accessibility so the desktop stays reachable. |

Portable check: `portable-whiteboard-overlay`.

```sh
python3 qa/portable-core/prepare.py --group whiteboard-overlay --run --jobs 2
```

That command does not show the panel, grant permissions, or install the app.
