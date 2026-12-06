import Foundation

/// Overlay-clock picture for section 13 F21.
///
/// The clock is an input. This type does not advance it, and it does not own a
/// display link. SceneKit and RealityKit may draw only an admitted snapshot,
/// using stock primitives and the material numbers on that snapshot. A script,
/// a shader, a model mesh, or a camera outside the limits never becomes a snapshot.
///
/// The snapshot goes beyond a static primitive list. A child is placed in its
/// parent's yaw, a cutaway hides or dims the named parts, and flow markers and
/// part spin are posed at the clock's presentation time. Reduced Motion keeps
/// the solids and holds that motion at the rest pose. If the host fails, the
/// same snapshot is projected to flat marks. The clock is not moved.
///
/// Kinds are the ones already on the wire. A plane is a thin box. No geometry
/// kind is added. Nothing here executes JavaScript or a shader.
public enum OverlayClock3DLimits {
    public static let maxPrimitives = 48
    public static let maxMarkers = 48
    public static let maxLabels = 12
    public static let maxLabelBytes = 60
    public static let maxAccessibleBytes = 1024
    public static let lightCount = 2
    public static let minFieldOfView = 20.0
    public static let maxFieldOfView = 70.0
    public static let minCameraDistance = 0.25
    public static let maxCameraDistance = 40.0
    public static let maxExtent = 8.0
    public static let maxRadius = 4.0
    public static let maxPosition = 40.0
    /// A box no taller than this, and thinner than its other two sides, is a plane.
    public static let planeThickness = 0.15
    public static let ambientIntensity = 0.35
    public static let directionalIntensity = 0.9
    /// Fixed key light. Y-up, the same direction `VisualShade` uses.
    public static let keyDirection = ExplanationVector3(
        x: 0.2 / sqrt(0.2 * 0.2 + 0.9 * 0.9 + 0.4 * 0.4),
        y: 0.9 / sqrt(0.2 * 0.2 + 0.9 * 0.9 + 0.4 * 0.4),
        z: 0.4 / sqrt(0.2 * 0.2 + 0.9 * 0.9 + 0.4 * 0.4))
    public static let shapes = ["box", "sphere", "cylinder", "cone", "plane"]
}

public enum OverlayClock3DBackend: String, Equatable, Sendable {
    case sceneKit
    case realityKit
}

/// What the native host reported. The policy does not probe Metal or RealityKit.
public struct OverlayClock3DHost: Equatable, Sendable {
    public var sceneKitAvailable: Bool
    public var realityKitAvailable: Bool
    public var failed: Bool
    public var failureReason: String?

    public init(sceneKitAvailable: Bool, realityKitAvailable: Bool, failed: Bool = false, failureReason: String? = nil) {
        self.sceneKitAvailable = sceneKitAvailable
        self.realityKitAvailable = realityKitAvailable
        self.failed = failed
        self.failureReason = failureReason
    }

    public static let unavailable = Self(sceneKitAvailable: false, realityKitAvailable: false)

    public func failing(_ reason: String) -> Self {
        var copy = self
        copy.failed = true
        copy.failureReason = reason
        return copy
    }
}

/// Model-supplied code the overlay clock must refuse. Blank text is absent.
public struct OverlayClock3DProposal: Equatable, Sendable {
    public var script: String?
    public var shader: String?
    /// Lights beyond the fixed ambient and directional pair.
    public var extraLights: Int

    public init(script: String? = nil, shader: String? = nil, extraLights: Int = 0) {
        self.script = script
        self.shader = shader
        self.extraLights = extraLights
    }
}

public struct OverlayClock3DLight: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable { case ambient, directional }
    public var kind: Kind
    public var intensity: Double
    public var direction: ExplanationVector3

    public init(kind: Kind, intensity: Double, direction: ExplanationVector3) {
        self.kind = kind
        self.intensity = intensity
        self.direction = direction
    }
}

/// One stock solid. `rotation` is the grouped pose. `turn` is the clock's spin
/// about `turnAxis`, in radians, and is zero under Reduced Motion. The host adds
/// `turn` to that euler axis. It does not integrate a display link.
public struct OverlayClock3DPrimitive: Equatable, Sendable {
    public var id: String
    /// `box`, `sphere`, `cylinder`, `cone`, or `plane`.
    public var shape: String
    public var position: ExplanationVector3
    public var rotation: ExplanationVector3
    public var turn: Double
    /// `x`, `y`, or `z` when `turn` applies. Empty when the solid does not spin.
    public var turnAxis: String
    /// Box and plane extents. Sphere stores the radius in `x`. Cylinder and cone
    /// store radius, length, and the cone's top radius.
    public var size: ExplanationVector3
    /// `x`, `y`, or `z`. Cylinders and cones use it. Boxes stay `y`.
    public var axis: String
    public var color: String
    /// `VisualShade.factor` for this metalness. The host sets diffuse intensity to it.
    public var shade: Double
    public var metalness: Double
    public var roughness: Double
    public var opacity: Double
    public var accessibleDescription: String

    public init(id: String, shape: String, position: ExplanationVector3, rotation: ExplanationVector3,
                turn: Double, turnAxis: String, size: ExplanationVector3, axis: String, color: String,
                shade: Double, metalness: Double, roughness: Double, opacity: Double,
                accessibleDescription: String) {
        self.id = id
        self.shape = shape
        self.position = position
        self.rotation = rotation
        self.turn = turn
        self.turnAxis = turnAxis
        self.size = size
        self.axis = axis
        self.color = color
        self.shade = shade
        self.metalness = metalness
        self.roughness = roughness
        self.opacity = opacity
        self.accessibleDescription = accessibleDescription
    }
}

/// A flow marker posed at the clock sample. The host draws a stock sphere.
public struct OverlayClock3DMarker: Equatable, Sendable {
    public var id: String
    public var position: ExplanationVector3
    public var tangent: ExplanationVector3
    public var radius: Double
    public var color: String
    public var shade: Double
    public var metalness: Double
    public var roughness: Double

    public init(id: String, position: ExplanationVector3, tangent: ExplanationVector3, radius: Double,
                color: String, shade: Double, metalness: Double, roughness: Double) {
        self.id = id
        self.position = position
        self.tangent = tangent
        self.radius = radius
        self.color = color
        self.shade = shade
        self.metalness = metalness
        self.roughness = roughness
    }
}

public struct OverlayClock3DLabel: Equatable, Sendable {
    public var id: String
    public var text: String
    public var anchor: ExplanationVector3
    public var accessibleDescription: String

    public init(id: String, text: String, anchor: ExplanationVector3, accessibleDescription: String) {
        self.id = id
        self.text = text
        self.anchor = anchor
        self.accessibleDescription = accessibleDescription
    }
}

public struct OverlayClock3DSnapshot: Equatable, Sendable {
    public var presentationTime: Double
    public var reduceMotion: Bool
    public var camera: ExplanationCamera
    public var lights: [OverlayClock3DLight]
    public var primitives: [OverlayClock3DPrimitive]
    public var markers: [OverlayClock3DMarker]
    public var labels: [OverlayClock3DLabel]
    public var backend: OverlayClock3DBackend

    public init(presentationTime: Double, reduceMotion: Bool, camera: ExplanationCamera,
                lights: [OverlayClock3DLight], primitives: [OverlayClock3DPrimitive],
                markers: [OverlayClock3DMarker], labels: [OverlayClock3DLabel], backend: OverlayClock3DBackend) {
        self.presentationTime = presentationTime
        self.reduceMotion = reduceMotion
        self.camera = camera
        self.lights = lights
        self.primitives = primitives
        self.markers = markers
        self.labels = labels
        self.backend = backend
    }
}

public enum OverlayClock3DDecision: Equatable, Sendable {
    case absent
    case admit(OverlayClock3DSnapshot)
    case reject(String)
    case fallback(reason: String, presentationTime: Double, marks: [VisualDrawMark])

    /// True when the overlay has a picture to show for this clock sample.
    public var draws: Bool {
        switch self {
        case .admit, .fallback: return true
        case .absent, .reject: return false
        }
    }

    public var snapshot: OverlayClock3DSnapshot? {
        if case .admit(let snapshot) = self { return snapshot }
        return nil
    }
}

/// Numbers a SceneKit or RealityKit host writes onto a stock material.
/// Diffuse intensity is `shade`. There is no shader modifier and no model mesh.
public enum OverlayClock3DHostContract {
    public static func diffuseIntensity(_ shade: Double) -> Double { shade }
    public static func metalness(_ value: Double) -> Double { value }
    public static func roughness(_ value: Double) -> Double { value }
}

public enum OverlayClock3DPolicy {
    /// Reads `clock` and leaves the caller's value unchanged. The parameter is
    /// not `inout`. The same scene, clock, host, proposal, and motion flag
    /// produce the same decision.
    public static func decide(scene: ExplanationScene, clock: FixturePlaybackClock,
                              host: OverlayClock3DHost, proposal: OverlayClock3DProposal = .init(),
                              reduceMotion: Bool = false) -> OverlayClock3DDecision {
        let time = clock.sample.presentationTime
        if supplied(proposal.script) { return .reject("script") }
        if supplied(proposal.shader) { return .reject("shader") }
        if proposal.extraLights != 0 { return .reject("lights") }
        guard time.isFinite, time >= 0 else { return .reject("clock") }
        if let rate = scene.model?.animationRate, !rate.isFinite { return .reject("clock") }

        let gathered: Gathered
        switch gather(scene, time: time, reduceMotion: reduceMotion) {
        case .failure(let reason): return .reject(reason)
        case .value(let value): gathered = value
        }
        guard !gathered.primitives.isEmpty || !gathered.markers.isEmpty else { return .absent }
        guard let camera = boundedCamera(scene.camera) else { return .reject("camera") }

        let backend: OverlayClock3DBackend = host.realityKitAvailable ? .realityKit : .sceneKit
        let snapshot = OverlayClock3DSnapshot(
            presentationTime: time, reduceMotion: reduceMotion, camera: camera, lights: fixedLights(),
            primitives: gathered.primitives, markers: gathered.markers, labels: gathered.labels, backend: backend)
        if host.failed || (!host.sceneKitAvailable && !host.realityKitAvailable) {
            let reason = host.failureReason?.isEmpty == false ? host.failureReason! : "renderer unavailable"
            return .fallback(reason: reason, presentationTime: time, marks: project(snapshot, viewport: scene.canvasSize))
        }
        return .admit(snapshot)
    }

    public static func fixedLights() -> [OverlayClock3DLight] {
        [
            .init(kind: .ambient, intensity: OverlayClock3DLimits.ambientIntensity, direction: .zero),
            .init(kind: .directional, intensity: OverlayClock3DLimits.directionalIntensity,
                  direction: OverlayClock3DLimits.keyDirection),
        ]
    }

    /// Projects the admitted snapshot into a y-down viewport. A point behind the
    /// camera stays labeled and has no pixel. Label slots use the same right,
    /// left, above, below order as the canvas.
    public static func project(_ snapshot: OverlayClock3DSnapshot, viewport: ExplanationSize2) -> [VisualDrawMark] {
        var marks: [VisualDrawMark] = []
        for primitive in snapshot.primitives {
            marks.append(solidMark(id: primitive.id, shape: primitive.shape, description: primitive.accessibleDescription,
                                   world: primitive.position, shade: primitive.shade, camera: snapshot.camera, viewport: viewport))
        }
        for marker in snapshot.markers {
            var mark = solidMark(id: marker.id, shape: "flow", description: "Flow marker \(marker.id).",
                                 world: marker.position, shade: marker.shade, camera: snapshot.camera, viewport: viewport)
            if let origin = mark.points.first,
               let ahead = ExplanationProjection.project(ExplanationV3.add(marker.position, ExplanationV3.scale(marker.tangent, marker.radius * 3)),
                                                        camera: snapshot.camera, viewport: viewport) {
                mark = VisualDrawMark(id: mark.id, kind: .primitive, points: [origin, .init(x: ahead.x, y: ahead.y, z: 0)],
                                      text: mark.text, accessibleDescription: mark.accessibleDescription, shade: mark.shade)
            }
            marks.append(mark)
        }
        let frames = labelFrames(snapshot: snapshot, viewport: viewport)
        for label in snapshot.labels {
            let projected = ExplanationProjection.project(label.anchor, camera: snapshot.camera, viewport: viewport)
            let placed = frames.frames[label.id]
            let point = projected.map { ExplanationVector3(x: $0.x, y: $0.y, z: 0) }
            let labelPoint = placed.map { ExplanationVector3(x: $0.x, y: $0.y, z: 0) }
            marks.append(VisualDrawMark(id: label.id, kind: .callout,
                                        points: point.map { [$0] } ?? [],
                                        text: label.text, accessibleDescription: label.accessibleDescription,
                                        flatFallback: point == nil, labelPoint: labelPoint))
        }
        return marks.sorted { $0.id < $1.id }
    }

    public static func labelFrames(snapshot: OverlayClock3DSnapshot, viewport: ExplanationSize2,
                                  previousSlots: [String: Int] = [:]) -> (frames: [String: ExplanationScreenRect], slots: [String: Int], hidden: [String]) {
        guard viewport.width >= 1, viewport.height >= 1 else { return ([:], [:], snapshot.labels.map(\.id)) }
        var requests: [ExplanationLabelRequest] = []
        for label in snapshot.labels {
            guard let projected = ExplanationProjection.project(label.anchor, camera: snapshot.camera, viewport: viewport) else { continue }
            let size = labelSize(label.text)
            requests.append(.init(id: label.id, anchorX: projected.x, anchorY: projected.y, width: size.width, height: size.height))
        }
        let placed = ExplanationLabelLayout.place(requests, bounds: .init(x: 0, y: 0, width: viewport.width, height: viewport.height),
                                                  previousSlots: previousSlots)
        return (placed.placed, placed.slots, placed.hidden)
    }

    public static func labelSize(_ text: String) -> (width: Double, height: Double) {
        (min(180, 16 + Double(text.count) * 7), 18)
    }

    /// Euler the host applies: authored rotation, plus `turn` on `turnAxis`.
    public static func posedRotation(_ primitive: OverlayClock3DPrimitive) -> ExplanationVector3 {
        var rotation = primitive.rotation
        switch primitive.turnAxis {
        case "x": rotation.x += primitive.turn
        case "y": rotation.y += primitive.turn
        case "z": rotation.z += primitive.turn
        default: break
        }
        return rotation
    }

    /// Space, tab, line feed, carriage return, and non-breaking space are blank.
    /// A zero-width space is content.
    private static let blankScalars: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r", "\u{00A0}"]

    private static func supplied(_ text: String?) -> Bool {
        guard let text else { return false }
        return text.unicodeScalars.contains { !blankScalars.contains($0) }
    }

    private struct Gathered {
        var primitives: [OverlayClock3DPrimitive]
        var markers: [OverlayClock3DMarker]
        var labels: [OverlayClock3DLabel]
    }

    private enum GatherResult {
        case value(Gathered)
        case failure(String)
    }

    private static func gather(_ scene: ExplanationScene, time: Double, reduceMotion: Bool) -> GatherResult {
        var primitives: [OverlayClock3DPrimitive] = []
        var labels: [OverlayClock3DLabel] = []
        var seen: Set<String> = []

        for object in scene.objects.values.sorted(by: { $0.id < $1.id }) where object.space == .world {
            switch object.geometry.kind {
            case .tube, .extrusion, .mesh:
                return .failure("mesh")
            case .box, .sphere, .cylinder, .cone:
                if object.geometry.vertices != nil || object.geometry.indices != nil { return .failure("mesh") }
                if object.style.opacity <= 0 || object.reveal <= 0 { continue }
                switch worldPrimitive(object, scene: scene) {
                case .failure(let reason): return .failure(reason)
                case .skip: break
                case .value(let built):
                    if !seen.insert(built.primitive.id).inserted { return .failure("primitive") }
                    primitives.append(built.primitive)
                    if let label = built.label { labels.append(label) }
                }
            default:
                break
            }
        }

        if let model = scene.model {
            let rate = min(max(model.animationRate, 0), ExplanationModelLimits.animationRate)
            for part in model.parts.values.sorted(by: { $0.id < $1.id }) {
                switch partSolids(part, model: model, time: time, rate: rate, reduceMotion: reduceMotion) {
                case .failure(let reason): return .failure(reason)
                case .value(let list):
                    for solid in list {
                        if !seen.insert(solid.id).inserted { return .failure("primitive") }
                        primitives.append(solid)
                    }
                }
            }
            for callout in model.callouts.values.sorted(by: { $0.id < $1.id }) where callout.visible {
                let anchor = calloutAnchor(callout, model: model)
                switch label(id: callout.id, text: callout.text, anchor: anchor, accessible: callout.text) {
                case .failure(let reason): return .failure(reason)
                case .skip: break
                case .value(let value): labels.append(value)
                }
            }
            switch flowMarkers(model, time: time, rate: rate, reduceMotion: reduceMotion) {
            case .failure(let reason): return .failure(reason)
            case .value(let markers):
                if primitives.count > OverlayClock3DLimits.maxPrimitives { return .failure("primitive") }
                if labels.count > OverlayClock3DLimits.maxLabels { return .failure("label") }
                return .value(Gathered(primitives: primitives.sorted { $0.id < $1.id },
                                       markers: markers, labels: labels.sorted { $0.id < $1.id }))
            }
        }

        if primitives.count > OverlayClock3DLimits.maxPrimitives { return .failure("primitive") }
        if labels.count > OverlayClock3DLimits.maxLabels { return .failure("label") }
        return .value(Gathered(primitives: primitives.sorted { $0.id < $1.id }, markers: [],
                               labels: labels.sorted { $0.id < $1.id }))
    }

    private struct Built {
        var primitive: OverlayClock3DPrimitive
        var label: OverlayClock3DLabel?
    }

    private enum OneResult {
        case value(Built)
        case skip
        case failure(String)
    }

    private static func worldPrimitive(_ object: ExplanationObject, scene: ExplanationScene) -> OneResult {
        guard let pose = composedObject(object, scene: scene) else { return .failure("primitive") }
        if ancestorHidden(object, scene: scene) { return .skip }
        let finish = worldFinish(object.style)
        switch solid(id: object.id, kind: object.geometry.kind, size: object.geometry.size, radius: object.geometry.radius,
                     depth: object.geometry.depth, secondary: object.geometry.secondaryRadius, pose: pose,
                     color: finish.color, metalness: finish.metalness, roughness: finish.roughness,
                     opacity: finish.opacity, turn: 0, turnAxis: "", accessible: object.accessibleDescription) {
        case .failure(let reason): return .failure(reason)
        case .value(let primitive):
            switch label(id: object.id + "#label", text: object.text ?? "", anchor: pose.position, accessible: primitive.accessibleDescription) {
            case .failure(let reason): return .failure(reason)
            case .skip: return .value(Built(primitive: primitive, label: nil))
            case .value(let value): return .value(Built(primitive: primitive, label: value))
            }
        }
    }

    private struct Finish {
        var color: String
        var metalness: Double
        var roughness: Double
        var opacity: Double
    }

    private static func worldFinish(_ style: ExplanationStyle) -> Finish {
        let mapped: (metal: Double, rough: Double, opacity: Double)
        switch style.material {
        case .matte: mapped = (0.05, 0.8, style.opacity)
        case .metal: mapped = (0.85, 0.3, style.opacity)
        case .glass: mapped = (0.05, 0.08, style.opacity * 0.45)
        case .emissive: mapped = (0, 0.9, style.opacity)
        }
        return .init(color: style.fill.rawValue, metalness: clampUnit(mapped.metal),
                     roughness: clampUnit(mapped.rough), opacity: clampUnit(mapped.opacity))
    }

    private enum SolidResult {
        case value(OverlayClock3DPrimitive)
        case failure(String)
    }

    private static func solid(id: String, kind: ExplanationGeometry.Kind, size rawSize: ExplanationVector3?,
                              radius: Double?, depth: Double?, secondary: Double?, pose: ExplanationTransform,
                              color: String, metalness: Double, roughness: Double, opacity: Double,
                              turn: Double, turnAxis: String, accessible: String,
                              axis overrideAxis: ExplanationAxis? = nil, roll: Double = 0) -> SolidResult {
        guard positiveScale(pose.scale), finite(pose.rotation), positioned(pose.position), turn.isFinite, roll.isFinite else {
            return .failure("primitive")
        }
        guard let accessibleText = boundedAccessible(accessible) else { return .failure("label") }
        let shape: String
        let size: ExplanationVector3
        let axis: String
        switch kind {
        case .box:
            guard let raw = rawSize else { return .failure("primitive") }
            let baked = bake(raw, pose.scale)
            guard extent(baked) else { return .failure("primitive") }
            shape = (baked.y <= OverlayClock3DLimits.planeThickness && baked.y < baked.x && baked.y < baked.z) ? "plane" : "box"
            size = baked
            axis = "y"
        case .sphere:
            guard let radius else { return .failure("primitive") }
            let baked = radius * max(pose.scale.x, pose.scale.y, pose.scale.z)
            guard baked.isFinite, baked > 0, baked <= OverlayClock3DLimits.maxRadius else { return .failure("primitive") }
            shape = "sphere"
            size = .init(x: baked, y: baked, z: baked)
            axis = "y"
        case .cylinder, .cone:
            guard let radius, let length = depth else { return .failure("primitive") }
            let along = overrideAxis ?? .y
            let radial = along == .y ? max(pose.scale.x, pose.scale.z) : max(pose.scale.y, along == .x ? pose.scale.z : pose.scale.x)
            let span = along == .x ? pose.scale.x : along == .z ? pose.scale.z : pose.scale.y
            let bakedRadius = radius * radial
            let bakedLength = length * span
            guard bakedRadius.isFinite, bakedLength.isFinite, bakedRadius > 0, bakedLength > 0,
                  bakedRadius <= OverlayClock3DLimits.maxRadius, bakedLength <= OverlayClock3DLimits.maxExtent else {
                return .failure("primitive")
            }
            let top = kind == .cone ? (secondary ?? 0) * radial : bakedRadius
            guard top.isFinite, top >= 0, top <= max(bakedRadius, OverlayClock3DLimits.maxRadius) else { return .failure("primitive") }
            if kind == .cone, top > bakedRadius { return .failure("primitive") }
            shape = kind == .cone ? "cone" : "cylinder"
            size = .init(x: bakedRadius, y: bakedLength, z: kind == .cone ? top : bakedRadius)
            axis = along == .x ? "x" : along == .z ? "z" : "y"
        default:
            return .failure("primitive")
        }
        var rotation = pose.rotation
        rotation.z += roll
        guard finite(rotation), ["", "x", "y", "z"].contains(turnAxis) else { return .failure("primitive") }
        let metal = clampUnit(metalness)
        let rough = clampUnit(roughness)
        return .value(OverlayClock3DPrimitive(
            id: id, shape: shape, position: pose.position, rotation: rotation, turn: turn, turnAxis: turnAxis,
            size: size, axis: axis, color: color, shade: VisualShade.factor(metalness: metal),
            metalness: metal, roughness: rough, opacity: clampUnit(opacity), accessibleDescription: accessibleText))
    }

    private enum PartResult {
        case value([OverlayClock3DPrimitive])
        case failure(String)
    }

    private static func partSolids(_ part: ExplanationPart, model: ExplanationModel3D, time: Double,
                                  rate: Double, reduceMotion: Bool) -> PartResult {
        guard let appearance = ExplanationModelAppearance.appearance(of: part.id, in: model) else { return .failure("primitive") }
        guard appearance.visible, appearance.opacity > 0 else { return .value([]) }
        if part.kind == .group { return .value([]) }
        guard let copies = repeatCount(part.repeats) else { return .failure("primitive") }
        guard let root = composedPart(part, model: model) else { return .failure("primitive") }
        let offset = part.repeats?.offset ?? .zero
        guard finite(offset) else { return .failure("primitive") }
        var list: [OverlayClock3DPrimitive] = []
        for index in 0..<copies {
            let shifted = compose(root, .init(position: ExplanationV3.scale(offset, Double(index))))
            let suffix = copies > 1 ? "#\(index)" : ""
            switch part.kind {
            case .group:
                break
            case .box, .sphere, .cylinder:
                let geometryKind: ExplanationGeometry.Kind = part.kind == .box ? .box : part.kind == .sphere ? .sphere : .cylinder
                let turn = spinTurn(part.spin, factor: 1, rate: rate, time: time, reduceMotion: reduceMotion)
                guard turn.angle.isFinite else { return .failure("primitive") }
                switch solid(id: part.id + suffix, kind: geometryKind, size: part.size, radius: part.radius, depth: part.depth,
                             secondary: nil, pose: shifted, color: (part.material.color ?? .secondary).rawValue,
                             metalness: part.material.metalness ?? 0.2, roughness: part.material.roughness ?? 0.6,
                             opacity: appearance.opacity, turn: turn.angle, turnAxis: turn.axis,
                             accessible: part.accessibleDescription) {
                case .failure(let reason): return .failure(reason)
                case .value(let primitive): list.append(primitive)
                }
            case .recipe:
                guard let recipe = part.recipe else { return .failure("primitive") }
                for item in ExplanationRecipes.primitives(recipe) {
                    let local = compose(shifted, .init(position: item.position))
                    let itemTurn = item.spin == nil ? (angle: 0.0, axis: "") : spinTurn(part.spin, factor: item.spin?.factor ?? 1,
                                                                                       rate: rate, time: time, reduceMotion: reduceMotion)
                    guard itemTurn.angle.isFinite else { return .failure("primitive") }
                    let kind: ExplanationGeometry.Kind
                    let size: ExplanationVector3?
                    let radius: Double?
                    let depth: Double?
                    let axis: ExplanationAxis?
                    switch item.shape {
                    case .box(let raw):
                        kind = .box; size = raw; radius = nil; depth = nil; axis = nil
                    case .sphere(let value):
                        kind = .sphere; size = nil; radius = value; depth = nil; axis = nil
                    case .cylinder(let value, let length, let itemAxis):
                        kind = .cylinder; size = nil; radius = value; depth = length; axis = itemAxis
                    }
                    switch solid(id: "\(part.id)\(suffix).\(item.name)", kind: kind, size: size, radius: radius, depth: depth,
                                 secondary: nil, pose: local, color: (part.material.color ?? item.color).rawValue,
                                 metalness: part.material.metalness ?? item.metalness,
                                 roughness: part.material.roughness ?? item.roughness,
                                 opacity: appearance.opacity * item.opacity, turn: itemTurn.angle, turnAxis: itemTurn.axis,
                                 accessible: part.accessibleDescription, axis: axis, roll: item.roll) {
                    case .failure(let reason): return .failure(reason)
                    case .value(let primitive): list.append(primitive)
                    }
                }
            }
        }
        return .value(list)
    }

    private enum MarkerResult {
        case value([OverlayClock3DMarker])
        case failure(String)
    }

    private static func flowMarkers(_ model: ExplanationModel3D, time: Double, rate: Double, reduceMotion: Bool) -> MarkerResult {
        var markers: [OverlayClock3DMarker] = []
        for flow in model.flows.values.sorted(by: { $0.id < $1.id }) where flow.active {
            guard let path = model.paths[flow.pathID] else { return .failure("marker") }
            guard path.points.count >= 2, path.points.count <= ExplanationModelLimits.pathPoints,
                  path.points.allSatisfy({ positioned($0) }),
                  flow.speed.isFinite, flow.speed >= 0, flow.speed <= ExplanationModelLimits.flowSpeed,
                  flow.count > 0, flow.count <= ExplanationModelLimits.markersPerFlow,
                  flow.markerSize.isFinite, flow.markerSize > 0, flow.markerSize <= OverlayClock3DLimits.maxRadius else {
                return .failure("marker")
            }
            let distance = reduceMotion ? 0 : flow.direction.sign * flow.speed * rate * time
            guard distance.isFinite else { return .failure("marker") }
            let poses = ExplanationFlowMath.markers(for: flow, path: path, progress: distance)
            if poses.count != flow.count { return .failure("marker") }
            let metal = 0.05
            for (index, pose) in poses.enumerated() {
                markers.append(.init(id: "\(flow.id)#\(index)", position: pose.position, tangent: pose.tangent,
                                     radius: flow.markerSize, color: flow.color.rawValue,
                                     shade: VisualShade.factor(metalness: metal), metalness: metal, roughness: 0.4))
            }
        }
        if markers.count > OverlayClock3DLimits.maxMarkers { return .failure("marker") }
        return .value(markers.sorted { $0.id < $1.id })
    }

    private static func spinTurn(_ spin: ExplanationPartSpin?, factor: Double, rate: Double, time: Double,
                                reduceMotion: Bool) -> (angle: Double, axis: String) {
        guard let spin else { return (0, "") }
        let axis = spin.axis.rawValue
        guard !reduceMotion else { return (0, axis) }
        guard spin.radiansPerSecond.isFinite, abs(spin.radiansPerSecond) <= ExplanationModelLimits.spinRate, factor.isFinite else {
            return (.nan, "")
        }
        let angle = ExplanationV3.positiveModulo(spin.radiansPerSecond * factor * rate * time, 2 * Double.pi)
        return (angle, axis)
    }

    private static func repeatCount(_ repeats: ExplanationPartRepeat?) -> Int? {
        guard let repeats else { return 1 }
        guard repeats.count >= 1, repeats.count <= ExplanationModelLimits.repeatCount else { return nil }
        return repeats.count
    }

    private enum LabelResult {
        case value(OverlayClock3DLabel)
        case skip
        case failure(String)
    }

    private static func label(id: String, text: String, anchor: ExplanationVector3, accessible: String) -> LabelResult {
        guard supplied(text) else { return .skip }
        guard text.utf8.count <= OverlayClock3DLimits.maxLabelBytes, positioned(anchor) else { return .failure("label") }
        return .value(.init(id: id, text: text, anchor: anchor, accessibleDescription: accessible))
    }

    private static func boundedAccessible(_ text: String) -> String? {
        text.utf8.count <= OverlayClock3DLimits.maxAccessibleBytes ? text : nil
    }

    private static func calloutAnchor(_ callout: ExplanationCallout, model: ExplanationModel3D) -> ExplanationVector3 {
        let origin = callout.partID.flatMap { model.parts[$0] }.flatMap { composedPart($0, model: model)?.position } ?? .zero
        return ExplanationV3.add(origin, callout.anchor)
    }

    private static func boundedCamera(_ camera: ExplanationCamera) -> ExplanationCamera? {
        guard finite(camera.position), finite(camera.target), camera.fieldOfView.isFinite,
              (OverlayClock3DLimits.minFieldOfView...OverlayClock3DLimits.maxFieldOfView).contains(camera.fieldOfView),
              positioned(camera.position), positioned(camera.target, limit: OverlayClock3DLimits.maxCameraDistance * 2) else {
            return nil
        }
        let distance = ExplanationV3.length(ExplanationV3.sub(camera.position, camera.target))
        guard distance.isFinite, distance >= OverlayClock3DLimits.minCameraDistance,
              distance <= OverlayClock3DLimits.maxCameraDistance else { return nil }
        return camera
    }

    private static func solidMark(id: String, shape: String, description: String, world: ExplanationVector3,
                                 shade: Double, camera: ExplanationCamera, viewport: ExplanationSize2) -> VisualDrawMark {
        if let projected = ExplanationProjection.project(world, camera: camera, viewport: viewport) {
            return VisualDrawMark(id: id, kind: .primitive, points: [.init(x: projected.x, y: projected.y, z: 0)],
                                  text: shape, accessibleDescription: description, shade: shade)
        }
        return VisualDrawMark(id: id, kind: .primitive, text: shape, accessibleDescription: description,
                              flatFallback: true, shade: shade)
    }

    private static func composedObject(_ object: ExplanationObject, scene: ExplanationScene) -> ExplanationTransform? {
        var chain: [ExplanationObject] = []
        var cursor: String? = object.id
        var seen = Set<String>()
        var hops = 0
        while let id = cursor {
            if hops > ExplanationModelLimits.hierarchyDepth + 1 || !seen.insert(id).inserted { return nil }
            guard let current = scene.objects[id], current.space == .world else { return nil }
            chain.append(current)
            cursor = current.parentID
            hops += 1
        }
        return chain.reversed().reduce(ExplanationTransform.identity) { compose($0, $1.transform) }
    }

    private static func ancestorHidden(_ object: ExplanationObject, scene: ExplanationScene) -> Bool {
        var cursor: String? = object.parentID
        var hops = 0
        while let id = cursor, hops <= ExplanationModelLimits.hierarchyDepth + 1 {
            guard let parent = scene.objects[id] else { return true }
            if parent.style.opacity <= 0 || parent.reveal <= 0 { return true }
            cursor = parent.parentID
            hops += 1
        }
        return false
    }

    private static func composedPart(_ part: ExplanationPart, model: ExplanationModel3D) -> ExplanationTransform? {
        var chain: [ExplanationPart] = []
        var cursor: String? = part.id
        var seen = Set<String>()
        var hops = 0
        while let id = cursor {
            if hops > ExplanationModelLimits.hierarchyDepth + 1 || !seen.insert(id).inserted { return nil }
            guard let current = model.parts[id] else { return nil }
            chain.append(current)
            cursor = current.parentID
            hops += 1
        }
        return chain.reversed().reduce(ExplanationTransform.identity) { compose($0, $1.transform) }
    }

    /// Yaw around Y, then scale, then translate. Local pitch and roll stay on the child.
    private static func compose(_ parent: ExplanationTransform, _ local: ExplanationTransform) -> ExplanationTransform {
        .init(position: worldPoint(local.position, parent),
              rotation: .init(x: local.rotation.x, y: parent.rotation.y + local.rotation.y, z: local.rotation.z),
              scale: .init(x: parent.scale.x * local.scale.x, y: parent.scale.y * local.scale.y,
                           z: parent.scale.z * local.scale.z))
    }

    private static func worldPoint(_ local: ExplanationVector3, _ transform: ExplanationTransform) -> ExplanationVector3 {
        let yaw = transform.rotation.y
        let cosine = cos(yaw), sine = sin(yaw)
        let x = local.x * cosine + local.z * sine
        let z = -local.x * sine + local.z * cosine
        return .init(x: transform.position.x + x * transform.scale.x,
                     y: transform.position.y + local.y * transform.scale.y,
                     z: transform.position.z + z * transform.scale.z)
    }

    private static func bake(_ size: ExplanationVector3, _ scale: ExplanationVector3) -> ExplanationVector3 {
        .init(x: size.x * scale.x, y: size.y * scale.y, z: size.z * scale.z)
    }

    private static func extent(_ size: ExplanationVector3) -> Bool {
        [size.x, size.y, size.z].allSatisfy { $0.isFinite && $0 > 0 && $0 <= OverlayClock3DLimits.maxExtent }
    }

    private static func positiveScale(_ scale: ExplanationVector3) -> Bool {
        [scale.x, scale.y, scale.z].allSatisfy { $0.isFinite && $0 > 0 && $0 <= 4 }
    }

    private static func finite(_ value: ExplanationVector3) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite && abs(value.x) <= 100 && abs(value.y) <= 100 && abs(value.z) <= 100
    }

    private static func positioned(_ value: ExplanationVector3, limit: Double = OverlayClock3DLimits.maxPosition) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
            && abs(value.x) <= limit && abs(value.y) <= limit && abs(value.z) <= limit
    }

    private static func clampUnit(_ value: Double) -> Double { min(max(value, 0), 1) }
}
