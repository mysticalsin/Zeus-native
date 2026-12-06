# Guidance coordinate contract and Fixture B

This slice covers product-spec sections 8, 9, and 16 for the native Zeus app.
The behavior is a Zeus implementation of the requested experience. It is not a
claim about another product's private code, models, or measurements.

Scene protocol, playback clock, Roadster visuals, and walkthrough persistence
are owned elsewhere. Fixture B draws a rounded frame and a pill directly.
`ComposerOutlinePlan.sceneMark` records those same ids (`composer-frame`,
`composer-pill`). It is not a voice-visual protocol event. The 2 pt wire
sample in `VoiceVisualComposerFixture` stays a separate hook. This slice does
not add a protocol version.

## Spaces

Do not mix these. `GuidanceCoordinates.convert` returns nil when a conversion
is not defined.

| Space | Origin | Y | Unit |
| --- | --- | --- | --- |
| `imagePixel` | Top-left of the stored bitmap | Down | Pixels of that bitmap |
| `normalized` | Top-left of the crop the model sees | Down | `u = x / contentWidth`, `v = y / contentHeight` |
| `displayLogical` | Bottom-left of one display | Up | Points |
| `desktop` | Bottom-left of the main display | Up | AppKit global points. Left and below can be negative. |
| `windowLocal` | Bottom-left of one window | Up | Points |
| `overlay` | Top-left of one display's panel | Down | Points drawn by the overlay |
| `accessibility` | Top-left of the main display | Down | Quartz points, the AX frame space |
| `scene` | `GuidanceSceneProjection.overlayOrigin` | Up in the scene, flipped into overlay | Scene units |

`backingScale` is recorded on the display and on the capture. Image mapping uses
the capture's pixel grid and `sourceBounds`. A 1280×720 shot of a 1920×1080
display is not treated as `points × scale`.

Letterbox bars are outside `contentRect`. Normalized coordinates are relative
to that rect, and the crop-to-source transform is `crop` plus the resize into
`contentRect`. Orientation `.up` is identity. `.down`, `.left`, and `.right`
rotate the stored bitmap before that map. ScreenCaptureKit images that are
already upright stay `.up`.

A mark that crosses displays is split. Each slice uses that display's frame and
scale. Mirrored displays that share a frame each get a slice. Refresh rate is
stored and does not move geometry. Z in a scene point does not move the 2D overlay.

A cursor sample is a `GuidanceCursorHint`. `isProof` is always false. It never
moves the grounded rectangle. A mark is never permission to click or send.

## Capture record

Every sample carries revision, timestamp, source kind and id, display id,
optional window id, source bounds, crop, full and delivered pixel sizes,
content rect, orientation, color space name, layout revision, backing scale,
and whether the overlay should be excluded from capture.

Fixture B usually has no screenshot. That sample is `boundsOnly`: the fields
are present, `imageBacked` is false, and an image-pixel conversion returns nil.
The outline then comes from the control's bounds or from accessibility.

## Overlay

`GuidanceOverlayPolicy.passive` is the Fixture B mode. The full-screen panel is
borderless, non-activating, not key, not main, and `ignoresMouseEvents` is true.
It follows the active Space with the chat window, rather than painting every
Space. Joining every Space is available for other desktop guidance and is not
what this fixture uses.

An approval or close control uses `bounded` mode. The full-screen panel stays
click-through. Each control is its own panel, sized to the part of the hit rect
that lies on that display. A rect that runs past the display is cut back, so
the panel does not cover the next display. A point on the far edge is not a
hit. Two hits that share an id take no pointer. Clicks outside the remaining
rects are not delivered to Zeus.

`windowChrome` is what the panel applies. The composer outline uses Active
Space: the panel moves with the chat window and does not join every Space.
Every Space joins all Spaces, stays put, and does not also move to the active
Space. The full-screen panel's accessibility hit test returns nothing. A hit
panel does not swallow that test.

Accessibility conversion needs a display whose desktop origin is `(0, 0)`, the
Quartz origin. A layout with no such display returns nil. Other conversions on
that layout still run. Duplicate display ids return nil and produce no slices.
A `.right` bitmap round-trips through desktop points.

Turn marks clear without removing user marks. A missing display, a missing
target, or an accessibility frame that disagrees with the control clears the
outline instead of leaving it in the old place. A moved window with a new
confident sample is reacquired.

The full-screen surface is clear: the panel background is clear, the hosting view is not opaque, and its hit test returns nothing. `ignoresMouseEvents` stays on, so the Message Zeus field receives clicks and keys. The panel's sharing type is `.none`. `GuidanceCaptureFilter` also refuses to except an overlay window back into a capture, so the transparent marks are not photographed into the next frame. The existing display capture still excludes the Zeus process. A capture API that ignores both `sharingType` and the window list is not separately measured here. Spaces, full-screen apps, protected content, and screen sharing were not executed on a device in this change.

## Fixture B

`Zeus --composer-outline` opens the chat window and draws the outline. The
field keeps the placeholder "Message" and the accessibility label "Message Zeus".
The identifier remains `chat.message`.

Grounding order:

1. The composer's own view reports its outer screen bounds. That is the rounded control.
2. The chat window's accessibility tree is searched for `chat.message`. When that frame lies on the control, the source is `accessibility` and the outline still hugs the outer bounds.
3. If accessibility permission or the element is missing, the source is `appProvided` and the note says so.
4. If both are missing, a vision sample from the same capture revision is used when its confidence is at least 0.75. A weaker or stale sample is not drawn. The clarification is "Point at the Message Zeus field so it can be outlined."
5. If none of those exist after a short layout wait, the source is `mock`. The receipt and the pill's accessibility label include "MOCK". The outline is not `confident`, and its uncertainty is unmeasured.

The stroke uses the configured pointer fill when System Settings has one, otherwise #E34242. It is 2 pt wide and 3 pt outside the control. The corner radius is the control radius plus that offset (12 + 3 for the current composer). Proposed budgets: median edge error ≤ 3 pt, maximum ≤ 6 pt, radius difference ≤ 4 pt. The 3 pt offset meets them. A 7 pt offset fails. Each display stores `GuidanceOverlayTransform` (`x' = x - frame.minX`, `y' = frame.maxY - y`).

A covered window, a different window id, a scroll of more than 6 pt, or a changed display layout clears the mark. `authorizeClick` is always false. A follow-up clears the outline unless retention is `retainForFollowUp`. App termination and session cancel remove the panels.

The pill reads "Message Zeus" and is placed above the field when it fits, otherwise below or beside it, with an 8 pt gap. Overlap means a positive area. A shared edge does not cover the field, on every Foundation build. If nothing fits, the pill is not drawn and the accessible text remains. With `--phrase-onset`, the stroke is path-length trim, smoothstep, 400 ms from that onset, starting at the top midpoint and traveling clockwise. Without a phrase clock the timing source is `staticFallback`: the outline is shown complete and is not claimed to match speech. The live panel applies `ComposerOutlinePlayback.sample` with the same Reduce Motion flag the harness read from the system setting. Reduce Motion still waits for the onset, then shows the finished stroke. It does not smoothstep. The sample's time base is seconds since the panel appeared. `speechSynced` on the scene mark is false. A moved window that is reacquired keeps the phrase cue, the pointer color, and the retention policy. The scene mark uses the overlay's frame and pill ids and does not authorize a send. The visual does not send the message. A bounded hit control is an accessibility button. The full-screen mark is not.

## Traceability

| ID | Capability | Evidence | Path | Normal test | Failure test | Accessibility | Measurement | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| C1 | Capture record and named spaces | Proposed | `GuidanceCoordinateContract.swift` | `layoutRevisionIgnoresOrderAndTracksScaleRefreshAndMirroring` | `cursorHintIsNotProofAndNonfiniteValuesFail` | Not a control | Layout revision changes when scale, refresh, or mirroring changes | Implemented, tests written, not run on this Linux agent |
| C2 | Normalized crop, letterbox, orientation | Proposed | same | `normalizedCoordinatesFollowTheCropTheModelSees`, `letterboxBarsAreOutsideTheModelCrop`, `orientationDownFlipsTheStoredBitmapAndRoundTrips` | Crop outside the full image is rejected | n/a | Pixel map ignores backing scale | Implemented, tests written, not run here |
| C3 | Negative origins, mixed scales, split marks, mirrors | Proposed | same | `negativeOriginWindowAndDisplayAboveRoundTrip`, `aMarkThatCrossesDisplaysIsSplitByEachScale`, `mirroredDisplaysEachReceiveTheSameLogicalSlice` | Off-screen image points return nil | n/a | Each slice uses its own scale | Implemented, tests written, not run here |
| C4 | Cursor is a hint | Proposed | `GuidanceCursorHint` | `mockCoordinatesAreLabeledAndTheCursorDoesNotMoveTheField` | Non-finite cursor is dropped | n/a | `isProof == false` | Implemented, tests written, not run here |
| O1 | Click-through full-screen panel | User-described | `GuidanceOverlayPolicy`, `GuidanceOverlayController` | `passiveModeDoesNotHitTheComposer`, `allSpacesStaysPutInsteadOfFollowingTheActiveSpace`, `theFullScreenPanelIsClickThroughAndTheHitPanelIsOnlyItsRect` | Passive policy has no hit panels | The full-screen panel is hidden from the AX hit test; a hit panel is not | `ignoresMouseEvents`, not key. Active Space and every Space are separate flags | Chrome rule ran in the portable group. The macOS window was not launched |
| O2 | Bounded hit panels | Proposed | same | `boundedHitsOwnOnlyTheirRect`, `aHitThatRunsPastTheDisplayDoesNotCoverTheNextOne` | A point outside the rect, on the next display, or a repeated id is not a hit | Hit label is the control's label | The desktop frame stays on its display | Portable group executed on Linux. The macOS window was not launched |
| O3 | Turn clear, stale clear, reacquire | Proposed | `GuidanceMarkStore`, `ComposerOutlineFixture.reconcile` | `clearingATurnKeepsAUserMark`, `negativeOriginAndMovedWindowReacquire` | `staleDisplayLossAndDisagreementClearInsteadOfLingering` | Cleared mark is not left as a confident target | Movement above 6 pt reacquires | Implemented, tests written, not run here |
| B1 | Red composer outline | User-described | `ComposerOutlineFixture`, chat probe | `outlineHugsTheComposerInsideTheBudgetAndDoesNotSend` | `aSevenPointOffsetFailsTheBudget` | "Red outline around the Message Zeus field. Typing still reaches the field." | Median 3 pt, max 3 pt, radius delta 3 pt in the controlled fixture | Implemented, tests written, not run here. Live device error is unmeasured |
| B2 | Pill does not cover the field | User-described | same | `outlineHugsTheComposerInsideTheBudgetAndDoesNotSend`, `aControlNearTheTopPutsThePillBelowAndAFullScreenControlDropsThePill` | Full-screen control leaves the pill unplaced | Fallback text "Message Zeus"; mock adds "Mock coordinates" | 8 pt gap | Implemented, tests written, not run here |
| B3 | Path trim, phrase onset, Reduce Motion | Proposed | `ComposerOutlinePath`, `ComposerOutlinePlayback` | `reducedMotionSnapsAtThePhraseInsteadOfSmoothstepping` | Trim stays 0 before the phrase onset | Reduce Motion snaps to the whole stroke at onset | 400 ms after onset when motion is allowed; static fallback is immediate; speechSynced is false | Implemented. Live speech sync is unmeasured |
| B4 | AX, app bounds, and vision grounding | User-described | `ComposerFieldProbe`, `ComposerAXGrounding`, `ComposerGrounding` | Vision confidence 0.9 is used | Confidence 0.4, a stale capture, and disagreement do not draw | Low confidence asks for the field | Uncertainty is the AX edge delta, or unmeasured for a mock | Implemented. AX, OCR, and a live window were not available here |
| B6 | Revalidate scroll, occlusion, and window | Proposed | `ComposerOutlineFixture.revalidate` | An unchanged check keeps the mark | Covered, scrolled, or a new window clears it | A cleared mark is not a target | Scroll budget is 6 pt | Implemented, tests written, not run here |
| B7 | Follow-up retention and no click | User-described | `followUp`, `authorizeClick` | Retain keeps the mark | The default follow-up clears it, and a click is refused | Typing still reaches the field | n/a | Implemented, tests written, not run here |
| B5 | In-app trigger | User-described | `Zeus --composer-outline` | Opens chat, prints a receipt, draws when bounds exist | Instance guard stays up when Zeus is already running | Announcement says the field stays editable, or that the outline is mock | Receipt line | Implemented. Not launched on this agent |

Reference parity against a HeyClicky recording is unmeasured. No reference
recording was available. The budgets above are the proposed fixture budgets,
not observed timings from another product.

The portable contract is group `composer-outline` (`portable-composer-outline`).
Prepare it with a new output directory:

```sh
python3 qa/portable-core/prepare.py --group composer-outline --output /tmp/zeus-composer-outline-NEW
```

On a Mac with Swift 6, the native suites are:

```sh
swift test --filter 'GuidanceCoordinateContractTests|GuidanceOverlayPolicyTests|ComposerOutlineFixtureTests'
swift test --filter 'ComposerOutlineOverlayTests|DebugForwardTests'
```

A prepared Linux package can run the portable group. That run is not a GitHub
check on a pull-request tip, and it is not device acceptance. The AppKit
overlay was not launched here. Live Spaces, full-screen apps, protected
content, screen sharing, OCR, and device placement error were not executed.
