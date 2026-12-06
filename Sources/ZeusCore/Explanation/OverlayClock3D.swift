import Foundation

/// Bounded F21 decision for the overlay clock.
///
/// The clock is an input. This type does not advance it, and it does not own a
/// display link. SceneKit and RealityKit hosts may draw only an admitted
/// snapshot. A host that cannot render, or that reports a failure, produces
/// the flat marks instead. A script, a shader, a mesh, or a camera outside
/// the limits never becomes a snapshot.
///
/// Kinds are the ones already on the wire. `box`, `sphere`, `cylinder`, and
/// `cone` are `ExplanationGeometry.Kind`. A plane is a thin box, which is also
/// the `plane` kind on the voice-visual wire. No geometry kind is added.
/// Nothing here executes JavaScript or a shader.
public enum OverlayClock3DLimits {
    public static let maxPrimitives = 48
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
/// The other fields of a scene are not read as a program.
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

public struct OverlayClock3DPrimitive: Equatable, Sendable {
    public var id: String
    /// `box`, `sphere`, `cylinder`, `cone`, or `plane`.
    public var shape: String
    public var position: ExplanationVector3
    /// Euler radians. Yaw is `y`. The host applies this pose; it does not integrate spin.
    public var rotation: ExplanationVector3
    /// Box and plane extents. Sphere stores the radius in `x`. Cylinder and cone store
    /// radius, length, and the cone's top radius.
    public var size: ExplanationVector3
    /// `x`, `y`, or `z`. Cylinders and cones use it. Boxes stay `y`.
    public var axis: String
    public var color: String
    public var shade: Double
    public var opacity: Double
    public var accessibleDescription: String

    public init(id: String, shape: String, position: ExplanationVector3, rotation: ExplanationVector3,
                size: ExplanationVector3, axis: String, color: String, shade: Double, opacity: Double,
                accessibleDescription: String) {
        self.id = id
        self.shape = shape
        self.position = position
        self.rotation = rotation
        self.size = size
        self.axis = axis
        self.color = color
        self.shade = shade
        self.opacity = opacity
        self.accessibleDescription = accessibleDescription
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
    public var camera: ExplanationCamera
    public var lights: [OverlayClock3DLight]
    public var primitives: [OverlayClock3DPrimitive]
    public var labels: [OverlayClock3DLabel]
    public var backend: OverlayClock3DBackend

    public init(presentationTime: Double, camera: ExplanationCamera, lights: [OverlayClock3DLight],
                primitives: [OverlayClock3DPrimitive], labels: [OverlayClock3DLabel], backend: OverlayClock3DBackend) {
        self.presentationTime = presentationTime
        self.camera = camera
        self.lights = lights
        self.primitives = primitives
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
}

public enum OverlayClock3DPolicy {
    /// Samples `clock` and leaves it unchanged. The same scene, clock, host, and
    /// proposal produce the same decision.
    public static func decide(scene: ExplanationScene, clock: FixturePlaybackClock,
                              host: OverlayClock3DHost, proposal: OverlayClock3DProposal = .init()) -> OverlayClock3DDecision {
        let time = clock.sample.presentationTime
        if supplied(proposal.script) { return .reject("script") }
        if supplied(proposal.shader) { return .reject("shader") }
        if proposal.extraLights != 0 { return .reject("lights") }
        guard time.isFinite, time >= 0 else { return .reject("clock") }

        let gathered: Gathered
        switch gather(scene) {
        case .failure(let reason): return .reject(reason)
        case .value(let value): gathered = value
        }
        guard !gathered.primitives.isEmpty else { return .absent }
        guard let camera = boundedCamera(scene.camera) else { return .reject("camera") }

        if host.failed || (!host.sceneKitAvailable && !host.realityKitAvailable) {
            let reason = host.failureReason?.isEmpty == false ? host.failureReason! : "renderer unavailable"
            return .fallback(reason: reason, presentationTime: time, marks: flatMarks(scene, gathered))
        }
        let backend: OverlayClock3DBackend = host.realityKitAvailable ? .realityKit : .sceneKit
        let snapshot = OverlayClock3DSnapshot(
            presentationTime: time, camera: camera, lights: fixedLights(),
            primitives: gathered.primitives, labels: gathered.labels, backend: backend)
        return .admit(snapshot)
    }

    public static func fixedLights() -> [OverlayClock3DLight] {
        [
            .init(kind: .ambient, intensity: OverlayClock3DLimits.ambientIntensity, direction: .zero),
            .init(kind: .directional, intensity: OverlayClock3DLimits.directionalIntensity,
                  direction: OverlayClock3DLimits.keyDirection),
        ]
    }

    /// Space, tab, line feed, carriage return, and non-breaking space are blank.
    /// A zero-width space is content. The set is written out so a platform
    /// character set cannot treat a format mark as blank.
    private static let blankScalars: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r", "\u{00A0}"]

    private static func supplied(_ text: String?) -> Bool {
        guard let text else { return false }
        return text.unicodeScalars.contains { !blankScalars.contains($0) }
    }

    private struct Gathered {
        var primitives: [OverlayClock3DPrimitive]
        var labels: [OverlayClock3DLabel]
    }

    private enum GatherResult {
        case value(Gathered)
        case failure(String)
    }

    private static func gather(_ scene: ExplanationScene) -> GatherResult {
        var primitives: [OverlayClock3DPrimitive] = []
        var labels: [OverlayClock3DLabel] = []

        for object in scene.objects.values.sorted(by: { $0.id < $1.id }) where object.space == .world {
            if object.style.opacity <= 0 || object.reveal <= 0 { continue }
            switch object.geometry.kind {
            case .tube, .extrusion, .mesh:
                return .failure("mesh")
            case .box, .sphere, .cylinder, .cone:
                if object.geometry.vertices != nil || object.geometry.indices != nil { return .failure("mesh") }
                switch primitive(object) {
                case .failure(let reason): return .failure(reason)
                case .value(let value):
                    primitives.append(value.primitive)
                    if let label = value.label { labels.append(label) }
                }
            default:
                break
            }
        }

        if let model = scene.model {
            let hidden = model.cutaway.style == .hide ? Set(model.cutaway.partIDs) : []
            for part in model.parts.values.sorted(by: { $0.id < $1.id }) where part.visible && !hidden.contains(part.id) {
                switch partPrimitives(part) {
                case .failure(let reason): return .failure(reason)
                case .value(let list): primitives.append(contentsOf: list)
                }
            }
            for callout in model.callouts.values.sorted(by: { $0.id < $1.id }) where callout.visible {
                switch label(id: callout.id, text: callout.text, anchor: calloutAnchor(callout, model: model),
                             accessible: callout.text) {
                case .failure(let reason): return .failure(reason)
                case .skip: break
                case .value(let value): labels.append(value)
                }
            }
        }

        if primitives.count > OverlayClock3DLimits.maxPrimitives { return .failure("primitive") }
        if labels.count > OverlayClock3DLimits.maxLabels { return .failure("label") }
        return .value(Gathered(primitives: primitives.sorted { $0.id < $1.id },
                               labels: labels.sorted { $0.id < $1.id }))
    }

    private struct Built {
        var primitive: OverlayClock3DPrimitive
        var label: OverlayClock3DLabel?
    }

    private enum BuiltResult {
        case value(Built)
        case failure(String)
    }

    private static func primitive(_ object: ExplanationObject) -> BuiltResult {
        let scale = object.transform.scale
        guard positiveScale(scale), finite(object.transform.rotation), positioned(object.transform.position) else {
            return .failure("primitive")
        }
        let geometry = object.geometry
        let shape: String
        let size: ExplanationVector3
        let axis: String
        switch geometry.kind {
        case .box:
            guard let raw = geometry.size else { return .failure("primitive") }
            let baked = bake(raw, scale)
            guard extent(baked) else { return .failure("primitive") }
            if baked.y <= OverlayClock3DLimits.planeThickness, baked.y < baked.x, baked.y < baked.z {
                shape = "plane"
            } else {
                shape = "box"
            }
            size = baked
            axis = "y"
        case .sphere:
            guard let radius = geometry.radius else { return .failure("primitive") }
            let baked = radius * max(scale.x, scale.y, scale.z)
            guard baked.isFinite, baked > 0, baked <= OverlayClock3DLimits.maxRadius else { return .failure("primitive") }
            shape = "sphere"
            size = .init(x: baked, y: baked, z: baked)
            axis = "y"
        case .cylinder, .cone:
            guard let radius = geometry.radius, let length = geometry.depth else { return .failure("primitive") }
            let bakedRadius = radius * max(scale.x, scale.z)
            let bakedLength = length * scale.y
            guard bakedRadius.isFinite, bakedLength.isFinite, bakedRadius > 0, bakedLength > 0,
                  bakedRadius <= OverlayClock3DLimits.maxRadius, bakedLength <= OverlayClock3DLimits.maxExtent else {
                return .failure("primitive")
            }
            let top = geometry.kind == .cone ? (geometry.secondaryRadius ?? 0) * max(scale.x, scale.z) : 0
            guard top.isFinite, top >= 0, top <= bakedRadius else { return .failure("primitive") }
            shape = geometry.kind == .cone ? "cone" : "cylinder"
            size = .init(x: bakedRadius, y: bakedLength, z: top)
            axis = "y"
        default:
            return .failure("primitive")
        }
        guard let accessible = accessibleText(object.accessibleDescription) else { return .failure("label") }
        let labelResult = label(id: object.id, text: object.text ?? "", anchor: object.transform.position, accessible: accessible)
        let builtLabel: OverlayClock3DLabel?
        switch labelResult {
        case .failure(let reason): return .failure(reason)
        case .skip: builtLabel = nil
        case .value(let value): builtLabel = value
        }
        let primitive = OverlayClock3DPrimitive(
            id: object.id, shape: shape, position: object.transform.position, rotation: object.transform.rotation,
            size: size, axis: axis, color: object.style.fill.rawValue,
            shade: VisualShade.factor(metalness: nil), opacity: object.style.opacity,
            accessibleDescription: accessible)
        return .value(Built(primitive: primitive, label: builtLabel))
    }

    private enum PartResult {
        case value([OverlayClock3DPrimitive])
        case failure(String)
    }

    private static func partPrimitives(_ part: ExplanationPart) -> PartResult {
        guard part.repeats == nil else { return .failure("primitive") }
        guard positiveScale(part.transform.scale), finite(part.transform.rotation), positioned(part.transform.position) else {
            return .failure("primitive")
        }
        guard let accessible = accessibleText(part.accessibleDescription) else { return .failure("label") }
        switch part.kind {
        case .group:
            return .value([])
        case .box:
            guard let raw = part.size else { return .failure("primitive") }
            return one(box: raw, id: part.id, part: part, accessible: accessible, roll: 0)
        case .sphere:
            guard let radius = part.radius else { return .failure("primitive") }
            return one(sphere: radius, id: part.id, part: part, accessible: accessible)
        case .cylinder:
            guard let radius = part.radius, let length = part.depth else { return .failure("primitive") }
            return one(cylinder: radius, length: length, axis: .y, id: part.id, part: part, accessible: accessible, roll: 0)
        case .recipe:
            guard let recipe = part.recipe else { return .failure("primitive") }
            var list: [OverlayClock3DPrimitive] = []
            for item in ExplanationRecipes.primitives(recipe) {
                let id = "\(part.id).\(item.name)"
                let local = worldPoint(item.position, part.transform)
                guard positioned(local) else { return .failure("primitive") }
                let metal = item.metalness
                switch item.shape {
                case .box(let raw):
                    switch one(box: raw, id: id, part: part, accessible: accessible, roll: item.roll, position: local, metalness: metal, opacity: item.opacity) {
                    case .failure(let reason): return .failure(reason)
                    case .value(let values): list.append(contentsOf: values)
                    }
                case .sphere(let radius):
                    switch one(sphere: radius, id: id, part: part, accessible: accessible, position: local, metalness: metal, opacity: item.opacity) {
                    case .failure(let reason): return .failure(reason)
                    case .value(let values): list.append(contentsOf: values)
                    }
                case .cylinder(let radius, let length, let axis):
                    switch one(cylinder: radius, length: length, axis: axis, id: id, part: part, accessible: accessible,
                               roll: item.roll, position: local, metalness: metal, opacity: item.opacity) {
                    case .failure(let reason): return .failure(reason)
                    case .value(let values): list.append(contentsOf: values)
                    }
                }
            }
            return .value(list)
        }
    }

    private static func one(box raw: ExplanationVector3, id: String, part: ExplanationPart, accessible: String,
                            roll: Double, position: ExplanationVector3? = nil, metalness: Double? = nil,
                            opacity: Double? = nil) -> PartResult {
        let baked = bake(raw, part.transform.scale)
        guard extent(baked), roll.isFinite else { return .failure("primitive") }
        let shape = (baked.y <= OverlayClock3DLimits.planeThickness && baked.y < baked.x && baked.y < baked.z) ? "plane" : "box"
        var rotation = part.transform.rotation
        rotation.z += roll
        guard finite(rotation) else { return .failure("primitive") }
        return .value([make(id: id, shape: shape, position: position ?? part.transform.position, rotation: rotation,
                            size: baked, axis: "y", part: part, accessible: accessible, metalness: metalness, opacity: opacity)])
    }

    private static func one(sphere radius: Double, id: String, part: ExplanationPart, accessible: String,
                            position: ExplanationVector3? = nil, metalness: Double? = nil, opacity: Double? = nil) -> PartResult {
        let baked = radius * max(part.transform.scale.x, part.transform.scale.y, part.transform.scale.z)
        guard baked.isFinite, baked > 0, baked <= OverlayClock3DLimits.maxRadius else { return .failure("primitive") }
        return .value([make(id: id, shape: "sphere", position: position ?? part.transform.position,
                            rotation: part.transform.rotation, size: .init(x: baked, y: baked, z: baked), axis: "y",
                            part: part, accessible: accessible, metalness: metalness, opacity: opacity)])
    }

    private static func one(cylinder radius: Double, length: Double, axis: ExplanationAxis, id: String, part: ExplanationPart,
                            accessible: String, roll: Double = 0, position: ExplanationVector3? = nil,
                            metalness: Double? = nil, opacity: Double? = nil) -> PartResult {
        let scale = part.transform.scale
        let radial = axis == .y ? max(scale.x, scale.z) : max(scale.y, axis == .x ? scale.z : scale.x)
        let along = axis == .x ? scale.x : axis == .z ? scale.z : scale.y
        let bakedRadius = radius * radial
        let bakedLength = length * along
        guard bakedRadius.isFinite, bakedLength.isFinite, roll.isFinite, bakedRadius > 0, bakedLength > 0,
              bakedRadius <= OverlayClock3DLimits.maxRadius, bakedLength <= OverlayClock3DLimits.maxExtent else {
            return .failure("primitive")
        }
        var rotation = part.transform.rotation
        rotation.z += roll
        guard finite(rotation) else { return .failure("primitive") }
        let axisName = axis == .x ? "x" : axis == .z ? "z" : "y"
        return .value([make(id: id, shape: "cylinder", position: position ?? part.transform.position, rotation: rotation,
                            size: .init(x: bakedRadius, y: bakedLength, z: bakedRadius), axis: axisName,
                            part: part, accessible: accessible, metalness: metalness, opacity: opacity)])
    }

    private static func make(id: String, shape: String, position: ExplanationVector3, rotation: ExplanationVector3,
                             size: ExplanationVector3, axis: String, part: ExplanationPart, accessible: String,
                             metalness: Double?, opacity: Double?) -> OverlayClock3DPrimitive {
        OverlayClock3DPrimitive(
            id: id, shape: shape, position: position, rotation: rotation, size: size, axis: axis,
            color: (part.material.color ?? .secondary).rawValue,
            shade: VisualShade.factor(metalness: metalness ?? part.material.metalness),
            opacity: opacity ?? part.material.opacity, accessibleDescription: accessible)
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

    private static func accessibleText(_ text: String) -> String? {
        text.utf8.count <= OverlayClock3DLimits.maxAccessibleBytes ? text : nil
    }

    private static func calloutAnchor(_ callout: ExplanationCallout, model: ExplanationModel3D) -> ExplanationVector3 {
        let origin = callout.partID.flatMap { model.parts[$0]?.transform.position } ?? .zero
        return .init(x: origin.x + callout.anchor.x, y: origin.y + callout.anchor.y, z: origin.z + callout.anchor.z)
    }

    private static func boundedCamera(_ camera: ExplanationCamera) -> ExplanationCamera? {
        guard finite(camera.position), finite(camera.target), camera.fieldOfView.isFinite,
              (OverlayClock3DLimits.minFieldOfView...OverlayClock3DLimits.maxFieldOfView).contains(camera.fieldOfView),
              positioned(camera.position), positioned(camera.target, limit: OverlayClock3DLimits.maxCameraDistance * 2) else {
            return nil
        }
        let offset = ExplanationV3.sub(camera.position, camera.target)
        let distance = ExplanationV3.length(offset)
        guard distance.isFinite, distance >= OverlayClock3DLimits.minCameraDistance,
              distance <= OverlayClock3DLimits.maxCameraDistance else { return nil }
        return camera
    }

    private static func flatMarks(_ scene: ExplanationScene, _ gathered: Gathered) -> [VisualDrawMark] {
        let ids = Set(gathered.primitives.map(\.id)).union(gathered.labels.map(\.id))
        return VisualPrimitiveRenderer.render(scene).marks.filter { ids.contains($0.id) }.sorted { $0.id < $1.id }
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

    /// Yaw around Y, then scale, then translate.
    private static func worldPoint(_ local: ExplanationVector3, _ transform: ExplanationTransform) -> ExplanationVector3 {
        let yaw = transform.rotation.y
        let cosine = cos(yaw), sine = sin(yaw)
        let x = local.x * cosine + local.z * sine
        let z = -local.x * sine + local.z * cosine
        return .init(x: transform.position.x + x * transform.scale.x,
                     y: transform.position.y + local.y * transform.scale.y,
                     z: transform.position.z + z * transform.scale.z)
    }
}
