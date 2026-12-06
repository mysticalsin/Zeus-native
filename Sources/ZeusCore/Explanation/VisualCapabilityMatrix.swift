import Foundation

/// Checked-in traceability for the visual-capability slice (product spec sections 13 and 15).
///
/// Evidence is `proposed`: no authorized reference recording was compared. Status `tested` means
/// the named harness test passed on the fixture clock. It does not mean reference parity.
/// Zeus feature-map IDs are a different list; these rows use a `spec-` prefix so they are not
/// read as F09–F15 in `qa/feature-map.json`. The harness obligation is `F09.roadster-visuals`.
public struct VisualCapabilityRow: Equatable, Sendable {
    public var id: String
    public var capability: String
    public var evidence: String
    public var implementationPath: String
    public var protocolKind: String
    public var normalTest: String
    public var failureTest: String
    public var accessibilityTest: String
    public var measurement: String
    public var status: String

    public init(id: String, capability: String, evidence: String = "proposed", implementationPath: String,
                protocolKind: String, normalTest: String, failureTest: String, accessibilityTest: String,
                measurement: String, status: String) {
        self.id = id
        self.capability = capability
        self.evidence = evidence
        self.implementationPath = implementationPath
        self.protocolKind = protocolKind
        self.normalTest = normalTest
        self.failureTest = failureTest
        self.accessibilityTest = accessibilityTest
        self.measurement = measurement
        self.status = status
    }
}

public enum VisualCapabilityMatrix {
    /// Geometry kinds already on main. This slice adds none.
    public static let geometryKindsOnMain = [
        "group", "point", "ring", "roundedRectangle", "region", "arrow", "connector", "underline", "highlight",
        "badge", "label", "card", "chart", "timeline", "path", "image",
        "box", "sphere", "cylinder", "cone", "tube", "extrusion", "mesh",
    ]

    public static let protocolMergeNotes = [
        "No geometry kind was added. path, arrow, card, chart, highlight, badge, underline, roundedRectangle, box, sphere, cylinder, and cone already exist on ExplanationGeometry.Kind.",
        "A pill is a badge. A plane is a thin box, which is the Roadster ground. A callout is ExplanationModelOperation.callout, not a geometry kind.",
        "PR #947 (bc-4fb967bf) draws the short Tesla-fly overlay with TalkDraw kinds ring, arrow, ink, and card, capped at six marks. Fixture A does not fit that cap. Ink corresponds to path. This slice does not fork a second scene protocol and does not retarget TalkDraw.",
        "FixturePlaybackClock and ExplainCueScheduler are stubs. #947 schedules marks with ExplainBeatSchedule and sentence-start wall time. Speech CueScheduler from #948 is a different type and is not renamed here.",
        "Photos and generated images use in-memory approved records. A missing record or missing bytes draws a labeled fallback. Generated images also require consent and spending approval, and the caption says they are not documentary photos. No URL is fetched and no provider is called.",
        "Scroll, hover, and click guidance are visual badges only. VisualMarkPolicy.performsUserAction is false. Walkthrough advancement stays with the sibling that owns that policy.",
        "The Message Zeus outline uses caller bounds on highlight and badge. It does not copy a stored screenshot, send a message, or add a geometry kind. The live overlay and TalkDraw stay with the sibling slice.",
    ]

    /// A keeper is one test function name. Prose, a blank, and a row that has not started are unpaid.
    /// `tested` means that function passed on the fixture clock. Evidence stays `proposed`.
    public static func isKeeperName(_ name: String) -> Bool {
        guard let first = name.first, first.isLetter || first == "_" else { return false }
        return name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    public static func rowNamesKeepers(_ row: VisualCapabilityRow) -> Bool {
        row.evidence == "proposed" && row.status == "tested"
            && [row.normalTest, row.failureTest, row.accessibilityTest].allSatisfy(isKeeperName)
    }

    public static let rows: [VisualCapabilityRow] = [
        row("spec-F12", "Point and ring stay centered and click-through, and clear without the other marks",
            "VisualPrimitiveRenderer; remove by id",
            "point, ring", "section13CapabilitiesAreGeneralSceneRules",
            "aMissingConnectorAnchorFallsBackWithoutAPoint", "ringAccessibleDescriptionNamesTheRing",
            "clickThrough is true and performsAction is false; reference parity unmeasured", "tested"),
        row("spec-F13", "Rounded frame and highlight hug bounds with offset and corner radius",
            "VisualBoundHug",
            "roundedRectangle, highlight", "section13CapabilitiesAreGeneralSceneRules",
            "theBuildEventsRoundTripAndRejectABrokenPath", "textRectStaysInsideTheControl",
            "fixture offset 8 points; corner radius clamped to half the shorter side; not a live control measurement", "tested"),
        row("spec-F14", "Underline and path revealed by arc length and stable when resized",
            "VisualPathMath and VisualResize",
            "underline, path", "section13CapabilitiesAreGeneralSceneRules",
            "theBuildEventsRoundTripAndRejectABrokenPath", "aResizeLeavesTheNormalizedPathUnchanged",
            "normalized path is unchanged when canvas and points scale together; a prefix that lands on a vertex does not duplicate it", "tested"),
        row("spec-F15", "Straight and curved arrows, arrowheads, labels, and anchored connectors",
            "VisualArrowhead; path text is a curved arrow; connector endpoints",
            "arrow, path, connector", "section13CapabilitiesAreGeneralSceneRules",
            "aMissingConnectorAnchorFallsBackWithoutAPoint", "thrustAndReactionForceStayLabeled",
            "arrowhead tip matches the stroke end; canvas y down", "tested"),
        row("spec-F16", "Pill avoids the target, obstacles, and the canvas edge",
            "VisualPillPlacement; badge kind",
            "badge; no pill kind", "section13CapabilitiesAreGeneralSceneRules",
            "theBuildEventsRoundTripAndRejectABrokenPath", "compactFallbackStaysLabeled",
            "first free slot in right, left, above, below order; compact when none fit", "tested"),
        row("spec-F17", "Cards with a heading, wrapped body, and incremental reveal",
            "VisualCardText",
            "card", "section13CapabilitiesAreGeneralSceneRules",
            "theBuildEventsRoundTripAndRejectABrokenPath", "headingRemainsWhenTheBodyIsStillHidden",
            "partial reveal shows the heading; full reveal wraps the body", "tested"),
        row("spec-F18", "Chart of supplied values with units, baseline, and provenance",
            "VisualChartReadout and ExplanationChartMath",
            "chart", "section13CapabilitiesAreGeneralSceneRules",
            "aNonFiniteChartIsRefusedAndDrawsNoInventedBars", "accessibleSentenceIncludesProvenanceAndUnits",
            "Roadster fixture has no chart, so it cannot invent vehicle numbers", "tested"),
        row("spec-F19", "Licensed or user photo with attribution, aspect, and a failure label",
            "VisualAssetPolicy; image kind; in-memory registry",
            "image", "section13CapabilitiesAreGeneralSceneRules",
            "missingBytesDrawImageUnavailable", "captionIncludesTheAttribution",
            "no URL fetch; aspect is the approved pixel size", "tested"),
        row("spec-F20", "Generated image labeled as generated, with consent and spending approval",
            "VisualAssetPolicy",
            "image, generatedImage provenance", "section13CapabilitiesAreGeneralSceneRules",
            "blockedWithoutConsentOrSpendingApproval", "captionSaysNotADocumentaryPhoto",
            "no provider call and no spend", "tested"),
        row("spec-F21", "3D primitives with rotation, material shade, and a flat fallback",
            "VisualShade, yaw on recipe parts, ExplanationProjection",
            "box, sphere, cylinder, cone; plane is a thin box",
            "section13CapabilitiesAreGeneralSceneRules",
            "galleryBackConeIsAFlatFallback", "illustrativeCarCalloutStaysLabeled",
            "SceneKit not run on Linux; shade is a fixed light on a Y-up normal", "tested"),
        row("spec-builder", "Any explanation request becomes path, arrow, card, and highlight marks",
            "ExplainSceneBuilder and ExplainScenePlayer",
            "highlight, path, arrow, card", "anArbitraryRequestBuildsTheSamePrimitivesAsTheRoadsterFixture",
            "aCommandOrABareExplainReturnsNoPlan", "subjectCardNamesTheRequest",
            "RoadsterFixture events stay the golden script and are not the builder output", "tested"),
        row("spec-F22", "Roadster ramp jump versus hypothetical hover", "RoadsterFixture played by ExplainScenePlayer",
            "existing kinds and model callout", "roadsterBeatsStayInSpeechOrderOnTheFixtureClock",
            "theBuildEventsRoundTripAndRejectABrokenPath", "bothLabelsStayInAccessibleText",
            "RoadsterAlignmentReport records phrase-plus-fixture-word-marks; live provider not run", "tested"),
        row("spec-F23", "Message Zeus composer outline from caller bounds, click-through, and it does not send",
            "VisualComposerFixture; highlight and badge",
            "highlight, badge", "theMessageZeusOutlineHugsCallerBoundsAndDoesNotSend",
            "aStoredScreenshotIsNotComposerGrounding", "theComposerPillNamesMessageZeus",
            "offset is 2 points on every edge; no stored screenshot; reference parity unmeasured", "tested"),
        row("spec-F24", "Pause, seek, buffering, and cue onset on the shared clock", "FixturePlaybackClock + ExplainCueScheduler",
            "cue anchor start, end, word", "pauseSeekAndBufferingDoNotAdvanceTheFixtureClock",
            "staticFallbackLabelsEveryCueAndShowsTheFinalDiagram", "orderOfLabelsFollowsSpeech",
            "pause and buffering hold the playhead; interrupt cancels later cues; fixture cue error is 0; not a hardware p95", "tested"),
        row("spec-F26", "Move, recolor, relabel, hide, add, and the larger-arrow follow-up",
            "ExplanationSceneReducer operations",
            "move, recolor, label, update, remove, create", "section13CapabilitiesAreGeneralSceneRules",
            "aUserHideRejectsAStaleModelPatch", "aHiddenObjectStaysInTheSceneAndLeavesTheDrawList",
            "thrust length ratio 1.75; unrelated ids stay equal", "tested"),
        row("spec-guidance", "Scroll, hover, and click guidance that does not perform the action",
            "VisualGuidance and VisualMarkPolicy",
            "badge text; no new wire kind", "section13CapabilitiesAreGeneralSceneRules",
            "performsUserActionIsFalse", "theWordsNameTheGesture",
            "not a walkthrough advancement test", "tested"),
    ]

    private static func row(_ id: String, _ capability: String, _ path: String, _ kind: String,
                            _ normal: String, _ failure: String, _ access: String,
                            _ measurement: String, _ status: String) -> VisualCapabilityRow {
        VisualCapabilityRow(id: id, capability: capability, implementationPath: path, protocolKind: kind,
                            normalTest: normal, failureTest: failure, accessibilityTest: access,
                            measurement: measurement, status: status)
    }
}

/// One scene that exercises the kinds Fixture A does not need for its story, including a cone
/// behind the camera so the flat fallback is visible.
public enum VisualKindGallery {
    public static let sessionID = UUID(uuidString: "10000000-0000-4000-8000-0000000000b1")!
    public static let sceneID = UUID(uuidString: "20000000-0000-4000-8000-0000000000b1")!
    public static let turnID = UUID(uuidString: "30000000-0000-4000-8000-0000000000b1")!

    public static func event() -> ExplanationEvent {
        let canvas = ExplanationSpace.canvas
        func at(_ x: Double, _ y: Double, _ z: Double = 0) -> ExplanationTransform {
            .init(position: .init(x: x, y: y, z: z))
        }
        func make(_ id: String, _ geometry: ExplanationGeometry, _ transform: ExplanationTransform = .identity,
                  space: ExplanationSpace = canvas, text: String? = nil, description: String) -> ExplanationOperation {
            .create(ExplanationObject(id: id, space: space, geometry: geometry, transform: transform,
                                     text: text, accessibleDescription: description))
        }
        let operations: [ExplanationOperation] = [
            .camera(.init(position: .init(x: 0, y: 3, z: 8), target: .zero, fieldOfView: 45)),
            .model(.settings(.init(caption: "Gallery primitives. Example shapes, not a measurement."))),
            .model(.part(.init(id: "block", kind: .box, size: .init(x: 0.8, y: 0.4, z: 0.6),
                               transform: at(0, 0.2, 0),
                               accessibleDescription: "Example box."))),
            .model(.part(.init(id: "ball", kind: .sphere, radius: 0.25, transform: at(-1.4, 0.25, 0),
                               accessibleDescription: "Example sphere."))),
            .model(.part(.init(id: "tube", kind: .cylinder, radius: 0.15, depth: 0.7, transform: at(1.4, 0.35, 0),
                               accessibleDescription: "Example cylinder."))),
            .model(.callout(.init(id: "block-note", text: "box", partID: "block", anchor: .init(x: 0, y: 0.5, z: 0)))),
            make("dot", .init(kind: .point, radius: 6), at(40, 40), description: "Point."),
            make("spot", .init(kind: .ring, radius: 18), at(100, 80), description: "Ring."),
            make("frame", .init(kind: .roundedRectangle, size: .init(x: 80, y: 40, z: 0), radius: 8), at(200, 60),
                 description: "Rounded frame."),
            make("hi", .init(kind: .highlight, size: .init(x: 96, y: 56, z: 0), radius: 10), at(192, 52),
                 description: "Highlight around the frame."),
            make("stroke", .init(kind: .path, points: [pt(300, 100), pt(360, 150), pt(430, 90)]),
                 description: "Open path."),
            make("pointer", .init(kind: .arrow, points: [pt(500, 80), pt(560, 150)]),
                 description: "Arrow."),
            make("rule", .init(kind: .underline, points: [pt(40, 200), pt(240, 200)]),
                 description: "Underline."),
            make("card-a", .init(kind: .card, size: .init(x: 120, y: 48, z: 0)), at(40, 240),
                 text: "From", description: "Card from."),
            make("card-b", .init(kind: .card, size: .init(x: 120, y: 48, z: 0)), at(220, 240),
                 text: "To", description: "Card to."),
            .connect(ExplanationObject(id: "link", geometry: .init(kind: .connector, fromID: "card-a", toID: "card-b"),
                                      accessibleDescription: "Connector from card A to card B.")),
            make("pill", .init(kind: .badge, radius: 16), at(400, 250), text: "note", description: "Pill."),
            make("bars", .init(kind: .chart, size: .init(x: 200, y: 120, z: 0), values: [2, 5], labels: ["alpha", "beta"]),
                 at(40, 320), description: "Example chart. The values are the supplied series."),
            make("nozzle", .init(kind: .cone, radius: 0.25, depth: 0.6), at(0, 0.8, -1), space: .world,
                 description: "Example cone."),
            make("back-cone", .init(kind: .cone, radius: 0.2, depth: 0.4), at(0, 0.5, 30), space: .world,
                 description: "Cone behind the camera, drawn as a flat fallback."),
        ]
        return ExplanationEvent(sessionID: sessionID, turnID: turnID, sceneID: sceneID, sequence: 0,
                               baseRevision: 0, revision: 1, beatID: "gallery",
                               speech: .init(chunkID: "gallery-speech", text: "Example shapes for the visual matrix. These numbers are not a measurement."),
                               cues: [.init(id: "gallery-show", operations: operations)], isFinal: true)
    }

    public static func scene() throws -> ExplanationScene {
        let event = event()
        let start = ExplanationScene(sessionID: sessionID, sceneID: sceneID, canvasSize: .init(width: 1280, height: 720))
        return try ExplanationSceneReducer.applying(event, to: start, activeTurn: turnID)
    }

    private static func pt(_ x: Double, _ y: Double) -> ExplanationVector3 { .init(x: x, y: y, z: 0) }
}
