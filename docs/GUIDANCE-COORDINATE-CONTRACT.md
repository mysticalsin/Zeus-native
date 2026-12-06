# Guidance coordinate contract and Fixture B

This slice covers product-spec sections 8, 9, and 16 for the native Zeus app.
The behavior is a Zeus implementation of the requested experience. It is not a
claim about another product's private code, models, or measurements.

Scene protocol, playback clock, Roadster visuals, and walkthrough persistence
are owned elsewhere. Fixture B draws a rounded frame and a pill directly.
Those are the same two kinds a later scene event would upsert (`composer-frame`,
`composer-pill`). This slice does not add a protocol version.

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
click-through. Each control is its own panel, sized to the hit rect. Clicks
outside those rects are not delivered to Zeus.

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

The pill reads "Message Zeus" and is placed above the field when it fits, otherwise below or beside it, with an 8 pt gap. It does not intersect the field. If nothing fits, the pill is not drawn and the accessible text remains. With `--phrase-onset`, the stroke is path-length trim, smoothstep, 400 ms from that onset, starting at the top midpoint and traveling clockwise. Without a phrase clock the timing source is `staticFallback`: the outline is shown complete and is not claimed to match speech. Reduce Motion shows the finished stroke immediately. The visual does not send the message. A bounded hit control is an accessibility button. The full-screen mark is not.

## Traceability

| ID | Capability | Evidence | Path | Normal test | Failure test | Accessibility | Measurement | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| C1 | Capture record and named spaces | Proposed | `GuidanceCoordinateContract.swift` | `layoutRevisionIgnoresOrderAndTracksScaleRefreshAndMirroring` | `cursorHintIsNotProofAndNonfiniteValuesFail` | Not a control | Layout revision changes when scale, refresh, or mirroring changes | Implemented, tests written, not run on this Linux agent |
| C2 | Normalized crop, letterbox, orientation | Proposed | same | `normalizedCoordinatesFollowTheCropTheModelSees`, `letterboxBarsAreOutsideTheModelCrop`, `orientationDownFlipsTheStoredBitmapAndRoundTrips` | Crop outside the full image is rejected | n/a | Pixel map ignores backing scale | Implemented, tests written, not run here |
| C3 | Negative origins, mixed scales, split marks, mirrors | Proposed | same | `negativeOriginWindowAndDisplayAboveRoundTrip`, `aMarkThatCrossesDisplaysIsSplitByEachScale`, `mirroredDisplaysEachReceiveTheSameLogicalSlice` | Off-screen image points return nil | n/a | Each slice uses its own scale | Implemented, tests written, not run here |
| C4 | Cursor is a hint | Proposed | `GuidanceCursorHint` | `mockCoordinatesAreLabeledAndTheCursorDoesNotMoveTheField` | Non-finite cursor is dropped | n/a | `isProof == false` | Implemented, tests written, not run here |
| O1 | Click-through full-screen panel | User-described | `GuidanceOverlayPolicy`, `GuidanceOverlayController` | `passiveModeDoesNotHitTheComposer`, `theFullScreenPanelIsClickThroughAndTheHitPanelIsOnlyItsRect` | Passive policy has no hit panels | Panel is hidden from the AX hit test; a label is posted | `ignoresMouseEvents`, not key | Implemented. Window policy test is macOS-only and was not run here |
| O2 | Bounded hit panels | Proposed | same | `boundedHitsOwnOnlyTheirRect` | A point outside the rect is not a hit | Hit label is the control's label | Hit frame matches the desktop conversion | Implemented, core test written, not run here |
| O3 | Turn clear, stale clear, reacquire | Proposed | `GuidanceMarkStore`, `ComposerOutlineFixture.reconcile` | `clearingATurnKeepsAUserMark`, `negativeOriginAndMovedWindowReacquire` | `staleDisplayLossAndDisagreementClearInsteadOfLingering` | Cleared mark is not left as a confident target | Movement above 6 pt reacquires | Implemented, tests written, not run here |
| B1 | Red composer outline | User-described | `ComposerOutlineFixture`, chat probe | `outlineHugsTheComposerInsideTheBudgetAndDoesNotSend` | `aSevenPointOffsetFailsTheBudget` | "Red outline around the Message Zeus field. Typing still reaches the field." | Median 3 pt, max 3 pt, radius delta 3 pt in the controlled fixture | Implemented, tests written, not run here. Live device error is unmeasured |
| B2 | Pill does not cover the field | User-described | same | `outlineHugsTheComposerInsideTheBudgetAndDoesNotSend`, `aControlNearTheTopPutsThePillBelowAndAFullScreenControlDropsThePill` | Full-screen control leaves the pill unplaced | Fallback text "Message Zeus"; mock adds "Mock coordinates" | 8 pt gap | Implemented, tests written, not run here |
| B3 | Path trim, phrase onset, Reduce Motion | Proposed | `ComposerOutlinePath`, `ComposerOutlineMotion`, `ComposerOutlinePlayback` | `theStrokeWaitsForTheSpokenPhraseAndAMissingClockIsAStaticFallback`, `theOverlayClockKeepsReducedMotionThroughAPhraseOnset` | Trim stays 0 before the phrase onset | The overlay clock passes the requested Reduce Motion flag. The stroke is whole at the onset and does not smoothstep the 400 ms | 400 ms after onset when motion is allowed; static fallback is immediate | Implemented, tests written. Live speech sync is unmeasured |
| B4 | AX, app bounds, and vision grounding | User-described | `ComposerFieldProbe`, `ComposerAXGrounding`, `ComposerGrounding` | Vision confidence 0.9 is used | Confidence 0.4, a stale capture, and disagreement do not draw | Low confidence asks for the field | Uncertainty is the AX edge delta, or unmeasured for a mock | Implemented. AX, OCR, and a live window were not available here |
| B6 | Revalidate scroll, occlusion, and window | Proposed | `ComposerOutlineFixture.revalidate` | An unchanged check keeps the mark | Covered, scrolled, or a new window clears it | A cleared mark is not a target | Scroll budget is 6 pt | Implemented, tests written, not run here |
| B7 | Follow-up retention and no click | User-described | `followUp`, `authorizeClick` | Retain keeps the mark | The default follow-up clears it, and a click is refused | Typing still reaches the field | n/a | Implemented, tests written, not run here |
| B5 | In-app trigger | User-described | `Zeus --composer-outline` | Opens chat, prints a receipt, draws when bounds exist | Instance guard stays up when Zeus is already running | Announcement says the field stays editable, or that the outline is mock | Receipt line | Implemented. Not launched on this agent |

Reference parity against a HeyClicky recording is unmeasured. No reference
recording was available. The budgets above are the proposed fixture budgets,
not observed timings from another product.

Run on a Mac with Swift 6:

```sh
swift test --filter 'GuidanceCoordinateContractTests|GuidanceOverlayPolicyTests|ComposerOutlineFixtureTests'
swift test --filter 'ComposerOutlineOverlayTests|DebugForwardTests'
```

The monitor preview stage uses `GuidanceCoordinates.letterboxedStage` for the
display's point size. A finite screen rect, including one whose origin is left
of the main display, produces the frame without a Screen Recording preflight.
Pixels stay off until a still already exists and recording is already granted.

`guidance-overlay` (31 tests) and `recordly-geometry` (40 tests) passed under
Swift 6.2.1 on Linux for this change. That run is not a tip-exact CI pass and
not a native macOS build. Live Spaces, capture, and speech sync were not run.
