import Foundation

/// Which host draws the 3D scene for one overlay sample.
///
/// SceneKit is the host when it can run: it already draws tubes, callouts and the window
/// background. RealityKit is the host when the caller has that runtime and SceneKit cannot.
/// Flat is the projected drawing, including when a point sits behind the camera.
public enum OverlayWorldBackend: String, Equatable, Sendable {
    case sceneKit
    case realityKit
    case flat
}

/// What the running Mac can host. The portable clock does not ask the GPU itself.
public struct OverlayWorldAvailability: Equatable, Sendable {
    public var sceneKit: Bool
    public var realityKit: Bool
    public init(sceneKit: Bool, realityKit: Bool) {
        self.sceneKit = sceneKit
        self.realityKit = realityKit
    }
}

/// One sample of the overlay clock: the speech presentation time, the host that should draw,
/// and the flat marks for that same pose. The marks stay present when a 3D host draws, so a
/// missing renderer and a point behind the camera still have a label.
public struct OverlayWorldFrame: Equatable, Sendable {
    public var backend: OverlayWorldBackend
    public var presentationTime: Double
    public var reduceMotion: Bool
    public var clock: ExplanationModelClock
    public var marks: VisualDrawFrame
    public var hasWorld: Bool
    public var viewport: ExplanationSize2

    public init(backend: OverlayWorldBackend, presentationTime: Double, reduceMotion: Bool,
                clock: ExplanationModelClock, marks: VisualDrawFrame, hasWorld: Bool,
                viewport: ExplanationSize2) {
        self.backend = backend
        self.presentationTime = presentationTime
        self.reduceMotion = reduceMotion
        self.clock = clock
        self.marks = marks
        self.hasWorld = hasWorld
        self.viewport = viewport
    }
}

/// Poses explanation 3D at the overlay's presentation time and chooses a host.
/// It does not read a display link, start SceneKit, or start RealityKit.
public enum OverlayWorldClock {
    public static let solidKinds: Set<ExplanationGeometry.Kind> = [
        .box, .sphere, .cylinder, .cone, .tube, .extrusion, .mesh,
    ]

    public static func hasWorld(_ scene: ExplanationScene) -> Bool {
        if scene.hasModel3D { return true }
        return scene.objects.values.contains { $0.space == .world && solidKinds.contains($0.geometry.kind) }
    }

    public static func backend(hasWorld: Bool, availability: OverlayWorldAvailability) -> OverlayWorldBackend {
        guard hasWorld else { return .flat }
        if availability.sceneKit { return .sceneKit }
        if availability.realityKit { return .realityKit }
        return .flat
    }

    public static func sample(_ scene: ExplanationScene, presentationTime: Double, reduceMotion: Bool,
                              availability: OverlayWorldAvailability) -> OverlayWorldFrame {
        let model = scene.model ?? .empty
        let clock = ExplanationModelClock.at(presentationTime: presentationTime, model: model, reduceMotion: reduceMotion)
        let world = hasWorld(scene)
        return OverlayWorldFrame(
            backend: backend(hasWorld: world, availability: availability),
            presentationTime: presentationTime.isFinite ? presentationTime : 0,
            reduceMotion: reduceMotion,
            clock: clock,
            marks: VisualPrimitiveRenderer.render(scene, reduceMotion: reduceMotion, clock: clock),
            hasWorld: world,
            viewport: scene.canvasSize)
    }
}
