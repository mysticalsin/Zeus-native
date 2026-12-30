import Foundation

/// Declarative Live Lessons L3 authoring IR: beats, assembly ops, attachments, and cutaway transforms.
/// Compiles cleanly into canonical `VisualizeScene` + streaming NDJSON via `VisualizeLessonCompiler`.
public enum VisualizeLessonAttachFace: String, Codable, Equatable, Sendable, CaseIterable {
    case posX, negX, posY, negY, posZ, negZ
}

public struct VisualizeLessonAttachment: Equatable, Sendable {
    public let partID: String
    public let hostID: String
    public let face: VisualizeLessonAttachFace
    /// Desired gap (`<= 0` embeds slightly for flush seating; small positive stays within contactTolerance).
    public let clearance: Double

    public init(partID: String, hostID: String, face: VisualizeLessonAttachFace, clearance: Double = 0.01) {
        self.partID = partID
        self.hostID = hostID
        self.face = face
        self.clearance = clearance.isFinite ? clearance : 0.01
    }
}

public enum VisualizeLessonOp: Equatable, Sendable {
    /// Adds a single part revealed at `beat` (0-indexed).
    case addPart(VisualizePartSpec, beat: Int)
    /// Adds every part and rig binding from a parametric kit sub-assembly at `beat`.
    case addKit(VisualizeLessonKit.SubAssembly, beat: Int)
    /// Positions `partID` flush against `face` of `hostID` during layout solving so it never floats.
    case attach(VisualizeLessonAttachment)
    /// Adds a rig motion/intensity binding.
    case bind(VisualizeBindingSpec)
    /// Applies or refines a cutaway opening on an existing housing part (enforcing opaque finish).
    case cutaway(partID: String, angleDeg: Double)
}

public struct VisualizeLessonBeatSpec: Equatable, Sendable {
    public let id: String
    public let label: String
    public let narration: String
    public let duration: Double
    public let camera: VisualizeCameraPose?
    public let focus: [String]
    public let accent: [String]
    public let callouts: [VisualizeCalloutSpec]

    public init(
        id: String,
        label: String,
        narration: String,
        duration: Double = 6.5,
        camera: VisualizeCameraPose? = nil,
        focus: [String] = [],
        accent: [String] = [],
        callouts: [VisualizeCalloutSpec] = []
    ) {
        self.id = id
        self.label = label
        self.narration = narration
        self.duration = duration
        self.camera = camera
        self.focus = focus
        self.accent = accent
        self.callouts = Array(callouts.prefix(2))
    }

    public func toStepSpec() -> VisualizeStepSpec {
        VisualizeStepSpec(
            id: id,
            label: label,
            narration: narration,
            duration: duration,
            camera: camera,
            focus: focus,
            accent: accent,
            callouts: callouts
        )
    }
}

public struct VisualizeLessonSpec: Equatable, Sendable {
    public let slug: String
    public let title: String
    public let subtitle: String
    public let topic: String
    public let theme: VisualizeTheme
    public let presentation: VisualizePresentation
    public let camera: VisualizeCameraPose?
    public let beats: [VisualizeLessonBeatSpec]
    public let ops: [VisualizeLessonOp]
    public let sim: [VisualizeSimEquation]

    public init(
        slug: String,
        title: String,
        subtitle: String = "",
        topic: String,
        theme: VisualizeTheme = .light,
        presentation: VisualizePresentation = .hologram,
        camera: VisualizeCameraPose? = nil,
        beats: [VisualizeLessonBeatSpec],
        ops: [VisualizeLessonOp],
        sim: [VisualizeSimEquation] = []
    ) {
        self.slug = slug
        self.title = title
        self.subtitle = subtitle
        self.topic = topic
        self.theme = theme
        self.presentation = presentation
        self.camera = camera
        self.beats = beats
        self.ops = ops
        self.sim = sim
    }
}
