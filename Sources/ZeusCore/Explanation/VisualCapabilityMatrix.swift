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
        "PlaybackClock and CueScheduler are stubs. #947 schedules marks with ExplainBeatSchedule and sentence-start wall time. The voice-clock sibling can replace FixturePlaybackClock without a new wire format.",
        "Photos and generated images stay fail-closed: the explanation registry has no retrieval or generation service. The renderer labels a missing image instead of fetching a URL.",
        "Composer Fixture B, the live overlay, walkthrough policy, and the base protocol belong to other slices.",
    ]

    public static let rows: [VisualCapabilityRow] = [
        row("spec-F12", "Point and ring, click-through identity", "VisualPrimitiveRenderer ring and point",
            "point, ring", "galleryRendersPathsArrowsCardsChartsHighlightsCalloutsAndPrimitives",
            "aMissingConnectorAnchorFallsBackWithoutAPoint", "gallery accessible descriptions",
            "not a placement budget; reference parity unmeasured", "tested"),
        row("spec-F13", "Rounded frame and highlight hugging bounds", "Roadster launch highlight and gallery frame",
            "roundedRectangle, highlight", "roadsterBeatsStayInSpeechOrderOnTheFixtureClock",
            "theBuildEventsRoundTripAndRejectABrokenPath", "launch highlight description",
            "highlight outset is 8 points in the fixture; not a live control measurement", "tested"),
        row("spec-F14", "Underline and path revealed by arc length", "VisualPathMath and Roadster ramp",
            "underline, path", "roadsterBeatsStayInSpeechOrderOnTheFixtureClock",
            "theBuildEventsRoundTripAndRejectABrokenPath", "ramp description",
            "fixture reveal fraction; not a 60 Hz frame time", "tested"),
        row("spec-F15", "Arrow and connector with a missing-anchor fallback", "Roadster airflow and thrust; gallery connector",
            "arrow, connector", "theUpwardArrowWaitsForItsWordAndALargerPatchKeepsTheRamp",
            "aMissingConnectorAnchorFallsBackWithoutAPoint", "thrust description",
            "arrow direction is the rendered tip, canvas y down", "tested"),
        row("spec-F16", "Pill placed off the car", "badge rendered as pill",
            "badge; no pill kind", "roadsterBeatsStayInSpeechOrderOnTheFixtureClock",
            "theBuildEventsRoundTripAndRejectABrokenPath", "pill text sketch",
            "gap from the car is fixture geometry, not a screen-edge solver", "tested"),
        row("spec-F17", "Cards for ramp jump and hypothetical hover", "Explanation card kind",
            "card", "roadsterBeatsStayInSpeechOrderOnTheFixtureClock",
            "theBuildEventsRoundTripAndRejectABrokenPath", "card accessible descriptions",
            "not a text-scaling measurement", "tested"),
        row("spec-F18", "Chart of supplied example values only", "ExplanationChartMath via VisualPrimitiveRenderer",
            "chart", "galleryRendersPathsArrowsCardsChartsHighlightsCalloutsAndPrimitives",
            "aNonFiniteChartIsRefusedAndDrawsNoInventedBars", "example-data note",
            "Roadster fixture has no chart, so it cannot invent vehicle numbers", "tested"),
        row("spec-F19", "Licensed or user photo with a failed-fetch label", "image kind, empty registry",
            "image", "none in this slice", "unapproved asset IDs already fail in ExplanationSceneReducer",
            "renderer text Image unavailable", "not run; no photo bytes", "unsupported"),
        row("spec-F20", "Generated image labeled as generated", "provenance generatedImage, no provider",
            "image", "none in this slice", "no generation service is attached",
            "not run", "not run; no spend or consent path", "unsupported"),
        row("spec-F21", "3D primitives with a flat fallback", "recipe carShell, box ground, gallery cone",
            "box, sphere, cylinder, cone; plane is a thin box",
            "galleryRendersPathsArrowsCardsChartsHighlightsCalloutsAndPrimitives",
            "gallery back-cone projection failure", "illustrative car callout",
            "SceneKit not run on Linux; projection is ExplanationProjection", "tested"),
        row("spec-F22", "Roadster ramp jump versus hypothetical hover", "RoadsterFixture + RoadsterPlayer",
            "existing kinds and model callout", "roadsterBeatsStayInSpeechOrderOnTheFixtureClock",
            "theBuildEventsRoundTripAndRejectABrokenPath", "both labels stay in accessible text",
            "live provider not run; alignment is phrase chunks plus fixture word marks", "tested"),
        row("spec-F23", "Message Zeus composer outline", "not this slice",
            "TalkDraw ring on the sibling overlay", "none", "sibling owns Fixture B",
            "not this slice", "not measured here", "notStarted"),
        row("spec-F24", "Pause, seek, buffering, and cue onset on the shared clock", "FixturePlaybackClock + CueScheduler",
            "cue anchor start, end, word", "pauseSeekAndBufferingDoNotAdvanceTheFixtureClock",
            "staticFallbackLabelsEveryCueAndShowsTheFinalDiagram", "order of labels follows speech",
            "fixture absolute cue error is computed against phrase starts; not a hardware p95", "tested"),
        row("spec-F26", "Follow-up enlarges the upward arrow only", "ExplanationObjectPatch scale",
            "update transform", "theUpwardArrowWaitsForItsWordAndALargerPatchKeepsTheRamp",
            "stale follow-up revision", "thrust description unchanged aside from scale",
            "length ratio 1.75 in the fixture", "tested"),
        row("spec-guidance", "Scroll, hover, and click guidance", "not this slice",
            "sibling walkthrough", "none", "a mark is not a click",
            "not this slice", "not measured here", "notStarted"),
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
