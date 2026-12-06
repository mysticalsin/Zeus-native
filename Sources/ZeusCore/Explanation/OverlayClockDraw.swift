import Foundation

/// Where F21 solids are drawn for one overlay-clock sample.
public enum OverlayPrimitiveHost: String, Equatable, Sendable {
    /// SceneKit can draw this sample. The flat overlay does not replace it.
    case sceneKit
    /// SceneKit cannot draw. The solids stay on the flat overlay.
    case flatOverlay
}

/// A viewport rect. It is always inside the overlay and has positive area.
public struct OverlayClockBounds: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

/// One bounded F21 solid (box, sphere, cylinder, or cone). A plane is a thin box.
public struct OverlayClockPrimitive: Equatable, Sendable {
    public var id: String
    public var shape: String
    /// Nil when the solid cannot be bounded inside the overlay, including a point behind the camera.
    public var bounds: OverlayClockBounds?
    public var shade: Double?
    public var flatFallback: Bool
    public var accessibleDescription: String
    /// A primitive is a picture. It does not perform a click, scroll, or hover.
    public var performsAction: Bool

    public init(id: String, shape: String, bounds: OverlayClockBounds?, shade: Double?,
                flatFallback: Bool, accessibleDescription: String) {
        self.id = id
        self.shape = shape
        self.bounds = bounds
        self.shade = shade
        self.flatFallback = flatFallback
        self.accessibleDescription = accessibleDescription
        self.performsAction = false
    }
}

/// F21 solids admitted at one overlay-clock sample.
public struct OverlayClockFrame: Equatable, Sendable {
    public var host: OverlayPrimitiveHost
    public var presentationTime: Double
    /// True when this sample stays on the flat overlay because SceneKit cannot draw it.
    public var parked: Bool
    public var primitives: [OverlayClockPrimitive]
    /// True when the solid list was cut at `OverlayClockDraw.maximumPrimitives`.
    public var truncated: Bool

    public init(host: OverlayPrimitiveHost, presentationTime: Double, parked: Bool,
                primitives: [OverlayClockPrimitive], truncated: Bool) {
        self.host = host
        self.presentationTime = presentationTime
        self.parked = parked
        self.primitives = primitives
        self.truncated = truncated
    }

    public func primitive(_ id: String) -> OverlayClockPrimitive? { primitives.first { $0.id == id } }
}

/// Projects bounded F21 solids for the overlay clock.
///
/// The caller passes the scene the clock has already admitted. This type does not advance time,
/// start SceneKit, or fetch anything. A rect is clipped to the viewport. When SceneKit cannot
/// draw, or the sample is not a finite non-negative time, the frame parks on the flat overlay.
public enum OverlayClockDraw {
    /// Same cap as the model solid budget. The overlay does not draw past it.
    public static let maximumPrimitives = ExplanationModelLimits.primitives

    public static func frame(scene: ExplanationScene, presentationTime: Double,
                             sceneKitCanDraw: Bool, viewport: ExplanationSize2? = nil) -> OverlayClockFrame {
        let view = viewport ?? scene.canvasSize
        guard presentationTime.isFinite, presentationTime >= 0 else {
            return OverlayClockFrame(host: .flatOverlay, presentationTime: 0, parked: true,
                                     primitives: [], truncated: false)
        }
        let parked = !sceneKitCanDraw
        let solids = boundedSolids(scene)
        let truncated = solids.count > maximumPrimitives
        let kept = truncated ? Array(solids.prefix(maximumPrimitives)) : solids
        let primitives = kept.map { solid in
            let shade = VisualShade.factor(metalness: solid.metalness)
            if let bounds = screenBounds(solid.corners, camera: scene.camera, viewport: view) {
                return OverlayClockPrimitive(id: solid.id, shape: solid.shape, bounds: bounds, shade: shade,
                                            flatFallback: false, accessibleDescription: solid.description)
            }
            return OverlayClockPrimitive(id: solid.id, shape: solid.shape, bounds: nil, shade: nil,
                                        flatFallback: true, accessibleDescription: solid.description)
        }
        return OverlayClockFrame(host: parked ? .flatOverlay : .sceneKit, presentationTime: presentationTime,
                                 parked: parked, primitives: primitives, truncated: truncated)
    }

    private struct Solid {
        var id: String
        var shape: String
        var corners: [ExplanationVector3]
        var metalness: Double?
        var description: String
    }

    private static func boundedSolids(_ scene: ExplanationScene) -> [Solid] {
        var solids: [Solid] = []
        for object in scene.objects.values {
            guard object.space == .world, object.style.opacity > 0, object.reveal > 0 else { continue }
            guard let half = objectHalf(object.geometry), let shape = f21Shape(object.geometry.kind) else { continue }
            let corners = localCorners(half).map { place($0, object.transform) }
            let metal: Double? = object.style.material == .metal ? 0.85 : 0
            solids.append(Solid(id: object.id, shape: shape, corners: corners, metalness: metal,
                                description: object.accessibleDescription))
        }
        if let model = scene.model {
            for part in model.parts.values {
                guard part.visible else { continue }
                if model.cutaway.style == .hide, model.cutaway.partIDs.contains(part.id) { continue }
                if part.material.opacity <= 0 { continue }
                solids.append(contentsOf: partSolids(part, model: model))
            }
        }
        return solids.sorted { $0.id < $1.id }
    }

    private static func f21Shape(_ kind: ExplanationGeometry.Kind) -> String? {
        switch kind {
        case .box, .sphere, .cylinder, .cone: return kind.rawValue
        default: return nil
        }
    }

    private static func partSolids(_ part: ExplanationPart, model: ExplanationModel3D) -> [Solid] {
        let copies = min(max(part.repeats?.count ?? 1, 1), ExplanationModelLimits.repeatCount)
        let offset = part.repeats?.offset ?? .zero
        switch part.kind {
        case .group:
            return []
        case .box, .cylinder, .sphere:
            guard let half = partHalf(part) else { return [] }
            let shape = part.kind.rawValue
            return (0..<copies).map { index in
                let shift = ExplanationVector3(x: offset.x * Double(index), y: offset.y * Double(index),
                                               z: offset.z * Double(index))
                let corners = localCorners(half).map { corner in
                    world(ExplanationVector3(x: corner.x + shift.x, y: corner.y + shift.y, z: corner.z + shift.z),
                          part: part, model: model)
                }
                let id = copies == 1 ? part.id : "\(part.id).\(index)"
                return Solid(id: id, shape: shape, corners: corners, metalness: part.material.metalness,
                             description: part.accessibleDescription)
            }
        case .recipe:
            guard let recipe = part.recipe else { return [] }
            var solids: [Solid] = []
            for primitive in ExplanationRecipes.primitives(recipe) {
                let box = primitive.bounds
                let halfCorners = [
                    box.min,
                    ExplanationVector3(x: box.max.x, y: box.min.y, z: box.min.z),
                    ExplanationVector3(x: box.min.x, y: box.max.y, z: box.min.z),
                    ExplanationVector3(x: box.max.x, y: box.max.y, z: box.min.z),
                    ExplanationVector3(x: box.min.x, y: box.min.y, z: box.max.z),
                    ExplanationVector3(x: box.max.x, y: box.min.y, z: box.max.z),
                    ExplanationVector3(x: box.min.x, y: box.max.y, z: box.max.z),
                    box.max,
                ]
                for index in 0..<copies {
                    let shift = ExplanationVector3(x: offset.x * Double(index), y: offset.y * Double(index),
                                                   z: offset.z * Double(index))
                    let corners = halfCorners.map { corner in
                        world(ExplanationVector3(x: corner.x + shift.x, y: corner.y + shift.y, z: corner.z + shift.z),
                              part: part, model: model)
                    }
                    let base = "\(part.id).\(primitive.name)"
                    let id = copies == 1 ? base : "\(base).\(index)"
                    solids.append(Solid(id: id, shape: recipeShape(primitive), corners: corners,
                                        metalness: part.material.metalness ?? primitive.metalness,
                                        description: part.accessibleDescription))
                }
            }
            return solids
        }
    }

    private static func recipeShape(_ primitive: ExplanationRecipePrimitive) -> String {
        switch primitive.shape {
        case .box: return "box"
        case .cylinder: return "cylinder"
        case .sphere: return "sphere"
        }
    }

    private static func objectHalf(_ geometry: ExplanationGeometry) -> ExplanationVector3? {
        switch geometry.kind {
        case .box:
            guard let size = geometry.size, finitePositive(size.x), finitePositive(size.y), finiteNonNegative(size.z) else { return nil }
            return .init(x: size.x / 2, y: size.y / 2, z: size.z / 2)
        case .sphere:
            let radius = geometry.radius ?? 1
            guard finitePositive(radius) else { return nil }
            return .init(x: radius, y: radius, z: radius)
        case .cylinder:
            let radius = geometry.radius ?? 1
            let depth = geometry.depth ?? 1
            guard finitePositive(radius), finitePositive(depth) else { return nil }
            return .init(x: radius, y: depth / 2, z: radius)
        case .cone:
            let radius = max(geometry.radius ?? 1, geometry.secondaryRadius ?? 0)
            let depth = geometry.depth ?? 1
            guard finitePositive(radius), finitePositive(depth) else { return nil }
            return .init(x: radius, y: depth / 2, z: radius)
        default:
            return nil
        }
    }

    private static func partHalf(_ part: ExplanationPart) -> ExplanationVector3? {
        switch part.kind {
        case .box:
            let size = part.size ?? .one
            guard finitePositive(size.x), finitePositive(size.y), finiteNonNegative(size.z) else { return nil }
            return .init(x: size.x / 2, y: size.y / 2, z: size.z / 2)
        case .sphere:
            let radius = part.radius ?? 0.1
            guard finitePositive(radius) else { return nil }
            return .init(x: radius, y: radius, z: radius)
        case .cylinder:
            let radius = part.radius ?? 0.1
            let depth = part.depth ?? 0.1
            guard finitePositive(radius), finitePositive(depth) else { return nil }
            return .init(x: radius, y: depth / 2, z: radius)
        default:
            return nil
        }
    }

    private static func finitePositive(_ value: Double) -> Bool { value.isFinite && value > 0 }
    private static func finiteNonNegative(_ value: Double) -> Bool { value.isFinite && value >= 0 }

    private static func localCorners(_ half: ExplanationVector3) -> [ExplanationVector3] {
        let xs = [-half.x, half.x], ys = [-half.y, half.y], zs = [-half.z, half.z]
        var corners: [ExplanationVector3] = []
        for x in xs {
            for y in ys {
                for z in zs { corners.append(.init(x: x, y: y, z: z)) }
            }
        }
        return corners
    }

    /// Yaw around Y, then scale, then translate. Matches the portable primitive renderer.
    private static func place(_ local: ExplanationVector3, _ transform: ExplanationTransform) -> ExplanationVector3 {
        let yaw = transform.rotation.y
        let cosine = cos(yaw), sine = sin(yaw)
        let x = local.x * cosine + local.z * sine
        let z = -local.x * sine + local.z * cosine
        return .init(x: transform.position.x + x * transform.scale.x,
                     y: transform.position.y + local.y * transform.scale.y,
                     z: transform.position.z + z * transform.scale.z)
    }

    private static func world(_ local: ExplanationVector3, part: ExplanationPart, model: ExplanationModel3D) -> ExplanationVector3 {
        var point = local
        var current: ExplanationPart? = part
        var depth = 0
        while let node = current, depth <= ExplanationModelLimits.hierarchyDepth {
            point = place(point, node.transform)
            current = node.parentID.flatMap { model.parts[$0] }
            depth += 1
        }
        return point
    }

    /// Viewport intersection of the projected corners. Nil when the solid is not bounded on the overlay.
    private static func screenBounds(_ corners: [ExplanationVector3], camera: ExplanationCamera,
                                    viewport: ExplanationSize2) -> OverlayClockBounds? {
        guard viewport.width >= 1, viewport.height >= 1, !corners.isEmpty else { return nil }
        let count = Double(corners.count)
        let center = ExplanationVector3(x: corners.reduce(0.0) { $0 + $1.x } / count,
                                        y: corners.reduce(0.0) { $0 + $1.y } / count,
                                        z: corners.reduce(0.0) { $0 + $1.z } / count)
        guard let projectedCenter = ExplanationProjection.project(center, camera: camera, viewport: viewport) else { return nil }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        var projected = 0
        for corner in corners {
            guard let point = ExplanationProjection.project(corner, camera: camera, viewport: viewport) else { continue }
            projected += 1
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        if projected > 0 {
            let left = min(max(minX, 0), viewport.width)
            let top = min(max(minY, 0), viewport.height)
            let right = min(max(maxX, 0), viewport.width)
            let bottom = min(max(maxY, 0), viewport.height)
            let width = right - left
            let height = bottom - top
            if width >= 1, height >= 1, width.isFinite, height.isFinite {
                return OverlayClockBounds(x: left, y: top, width: width, height: height)
            }
        }
        guard projectedCenter.x >= 0, projectedCenter.y >= 0,
              projectedCenter.x <= viewport.width, projectedCenter.y <= viewport.height else { return nil }
        let x = min(max(projectedCenter.x - 0.5, 0), max(0, viewport.width - 1))
        let y = min(max(projectedCenter.y - 0.5, 0), max(0, viewport.height - 1))
        guard x.isFinite, y.isFinite, x + 1 <= viewport.width + 0.001, y + 1 <= viewport.height + 0.001 else { return nil }
        return OverlayClockBounds(x: x, y: y, width: 1, height: 1)
    }
}
