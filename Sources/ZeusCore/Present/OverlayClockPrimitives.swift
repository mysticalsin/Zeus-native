import Foundation

/// Bounded F21 solids for the overlay beat clock.
///
/// Box, sphere, cylinder, and cone only. At most four. Each outline is the projected
/// hull of a clamped solid, shaded by the same fixed light as `VisualShade`. A point
/// behind the camera, or a hull that is not an area, is a flat fallback with no
/// invented corners. This type does not spin: the admitted yaw is the pose, and the
/// overlay clock (`ExplainBeatSchedule`) decides which beat is visible.
public struct OverlayClockPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct OverlayClockVector: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public init(x: Double, y: Double, z: Double = 0) { self.x = x; self.y = y; self.z = z }
    public static let zero = Self(x: 0, y: 0, z: 0)
}

/// Matches `ExplanationCamera`: position, target, vertical field of view in degrees.
public struct OverlayClockCamera: Equatable, Sendable {
    public var position: OverlayClockVector
    public var target: OverlayClockVector
    public var fieldOfView: Double
    public init(position: OverlayClockVector, target: OverlayClockVector, fieldOfView: Double) {
        self.position = position
        self.target = target
        self.fieldOfView = fieldOfView
    }
}

public struct OverlayClockPrimitive: Equatable, Sendable {
    public enum Shape: String, Equatable, Sendable { case box, sphere, cylinder, cone }

    public var id: String
    public var shape: Shape
    public var beat: Int
    /// Radians about Y. The overlay clock does not animate this.
    public var yaw: Double
    public var metalness: Double?
    public var position: OverlayClockVector
    /// Metres. Non-positive or non-finite extents do not become a solid.
    public var width: Double
    public var height: Double
    public var depth: Double

    public init(id: String, shape: Shape, beat: Int, yaw: Double, metalness: Double?,
                position: OverlayClockVector, width: Double, height: Double, depth: Double) {
        self.id = id
        self.shape = shape
        self.beat = beat
        self.yaw = yaw
        self.metalness = metalness
        self.position = position
        self.width = width
        self.height = height
        self.depth = depth
    }
}

public struct OverlayClockPrimitiveMark: Equatable, Sendable {
    public var id: String
    public var shape: OverlayClockPrimitive.Shape
    public var beat: Int
    /// Canvas points of the bounded hull. Empty when `flatFallback` is true.
    public var points: [OverlayClockPoint]
    public var shade: Double?
    public var flatFallback: Bool
    public var accessibleDescription: String
    public var clickThrough: Bool
    public var performsAction: Bool

    public init(id: String, shape: OverlayClockPrimitive.Shape, beat: Int, points: [OverlayClockPoint],
                shade: Double?, flatFallback: Bool, accessibleDescription: String,
                clickThrough: Bool = true, performsAction: Bool = false) {
        self.id = id
        self.shape = shape
        self.beat = beat
        self.points = points
        self.shade = shade
        self.flatFallback = flatFallback
        self.accessibleDescription = accessibleDescription
        self.clickThrough = clickThrough
        self.performsAction = performsAction
    }
}

/// What the overlay clock can place: a closed path, or a label when the solid cannot be drawn.
public struct OverlayClockDrawnObject: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable { case path, label }
    public var id: String
    public var kind: Kind
    public var points: [OverlayClockPoint]
    public var text: String?
    public var opacity: Double
    public var accessibleDescription: String

    public init(id: String, kind: Kind, points: [OverlayClockPoint], text: String?, opacity: Double,
                accessibleDescription: String) {
        self.id = id
        self.kind = kind
        self.points = points
        self.text = text
        self.opacity = opacity
        self.accessibleDescription = accessibleDescription
    }
}

public enum OverlayClockPrimitives {
    public static let maxCount = 4
    /// Metres. A larger request is clamped before it is projected.
    public static let maxExtent = 0.8
    public static let minExtent = 0.04
    /// Canvas points. The hull is scaled about its centroid when it would be larger.
    public static let maxSpan = 160.0
    public static let clockViewportWidth = 320.0
    public static let clockViewportHeight = 320.0
    public static let clockCamera = OverlayClockCamera(
        position: .init(x: 0, y: 0.35, z: 3.4),
        target: .zero,
        fieldOfView: 32)

    /// Same fixed light as `VisualShade.factor`. Unspecified metalness is 0.2. Result stays in 0.15...1.
    public static func shade(metalness: Double?) -> Double {
        let metal = min(max(metalness ?? 0.2, 0), 1)
        let lightY = 0.9 / sqrt(0.2 * 0.2 + 0.9 * 0.9 + 0.4 * 0.4)
        return min(1, max(0.15, lightY * (1 - 0.35 * metal)))
    }

    /// Pinhole projection, Y up, to a top-left y-down viewport.
    /// Nil when the point is behind the camera or the viewport is degenerate.
    /// The arithmetic matches `ExplanationProjection.project`.
    public static func project(_ point: OverlayClockVector, camera: OverlayClockCamera,
                               viewportWidth: Double, viewportHeight: Double) -> (x: Double, y: Double, depth: Double)? {
        guard viewportWidth >= 1, viewportHeight >= 1, camera.fieldOfView > 0, camera.fieldOfView < 180 else { return nil }
        let forward = normalized(sub(camera.target, camera.position))
        guard length(forward) > 0 else { return nil }
        var right = normalized(cross(forward, .init(x: 0, y: 1, z: 0)))
        if length(right) == 0 { right = .init(x: 1, y: 0, z: 0) }
        let up = cross(right, forward)
        let delta = sub(point, camera.position)
        let depth = dot(delta, forward)
        guard depth > 0.01 else { return nil }
        let tanHalf = tan(camera.fieldOfView * Double.pi / 360)
        let aspect = viewportWidth / viewportHeight
        let ndcX = dot(delta, right) / (depth * tanHalf * aspect)
        let ndcY = dot(delta, up) / (depth * tanHalf)
        return (x: (ndcX * 0.5 + 0.5) * viewportWidth,
                y: (0.5 - ndcY * 0.5) * viewportHeight,
                depth: depth)
    }

    /// Marks whose beat is in `revealedBeats`, capped at four, in id order.
    /// A later beat is absent, not drawn early. A failed projection has no points.
    public static func draw(_ primitives: [OverlayClockPrimitive], revealedBeats: Set<Int>,
                            anchor: OverlayClockPoint,
                            camera: OverlayClockCamera = clockCamera,
                            viewportWidth: Double = clockViewportWidth,
                            viewportHeight: Double = clockViewportHeight) -> [OverlayClockPrimitiveMark] {
        let admitted = primitives
            .filter { !$0.id.isEmpty && revealedBeats.contains($0.beat) }
            .sorted { $0.id < $1.id }
            .prefix(maxCount)
        guard let origin = project(.zero, camera: camera, viewportWidth: viewportWidth, viewportHeight: viewportHeight) else {
            return admitted.map { fallback($0, anchor: anchor) }
        }
        let shift = OverlayClockPoint(x: anchor.x - origin.x, y: anchor.y - origin.y)
        return admitted.map { primitive in
            guard let locals = solid(primitive) else { return fallback(primitive, anchor: anchor) }
            var projected: [OverlayClockPoint] = []
            projected.reserveCapacity(locals.count)
            for local in locals {
                guard let point = project(local, camera: camera, viewportWidth: viewportWidth, viewportHeight: viewportHeight) else {
                    return fallback(primitive, anchor: anchor)
                }
                projected.append(.init(x: point.x + shift.x, y: point.y + shift.y))
            }
            let outline = bound(hull(projected))
            guard outline.count >= 3, outline.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                return fallback(primitive, anchor: anchor)
            }
            return OverlayClockPrimitiveMark(
                id: primitive.id, shape: primitive.shape, beat: primitive.beat, points: outline,
                shade: shade(metalness: primitive.metalness), flatFallback: false,
                accessibleDescription: "Illustrative \(primitive.shape.rawValue). Fixed light shade. Not a measurement.")
        }
    }

    /// Scales canvas-space marks into the shot the overlay clock already uses.
    /// A flat fallback is a label. A solid is a closed path. Nothing is added for an empty outline.
    public static func drawn(_ marks: [OverlayClockPrimitiveMark], pixelWidth: Int, pixelHeight: Int,
                             canvasWidth: Double, canvasHeight: Double) -> [OverlayClockDrawnObject] {
        let sx = Double(max(pixelWidth, 1)) / max(canvasWidth, 1)
        let sy = Double(max(pixelHeight, 1)) / max(canvasHeight, 1)
        func place(_ point: OverlayClockPoint) -> OverlayClockPoint {
            .init(x: point.x * sx, y: point.y * sy)
        }
        return marks.map { mark in
            if mark.flatFallback || mark.points.count < 3 {
                let origin = mark.points.first ?? .init(x: 0, y: 0)
                return OverlayClockDrawnObject(
                    id: mark.id, kind: .label, points: [place(origin)], text: mark.shape.rawValue,
                    opacity: 1,
                    accessibleDescription: mark.accessibleDescription)
            }
            return OverlayClockDrawnObject(
                id: mark.id, kind: .path, points: mark.points.map(place), text: nil,
                opacity: mark.shade ?? shade(metalness: nil),
                accessibleDescription: mark.accessibleDescription)
        }
    }

    /// The single point is the caller's anchor, not a projected corner.
    private static func fallback(_ primitive: OverlayClockPrimitive, anchor: OverlayClockPoint) -> OverlayClockPrimitiveMark {
        OverlayClockPrimitiveMark(
            id: primitive.id, shape: primitive.shape, beat: primitive.beat,
            points: anchor.x.isFinite && anchor.y.isFinite ? [anchor] : [],
            shade: nil, flatFallback: true,
            accessibleDescription: "Flat fallback for the \(primitive.shape.rawValue). No solid was drawn.")
    }

    /// Nil when the request is not a finite positive solid. Extents above the cap are clamped.
    private static func solid(_ primitive: OverlayClockPrimitive) -> [OverlayClockVector]? {
        guard primitive.yaw.isFinite, finite(primitive.position) else { return nil }
        guard let width = extent(primitive.width), let height = extent(primitive.height) else { return nil }
        let depth = extent(primitive.depth) ?? width
        let local: [OverlayClockVector]
        switch primitive.shape {
        case .box:
            local = boxCorners(width: width, height: height, depth: depth)
        case .sphere:
            local = circle(radius: width / 2, y: 0, count: 10)
        case .cylinder:
            let radius = width / 2
            local = circle(radius: radius, y: height / 2, count: 8) + circle(radius: radius, y: -height / 2, count: 8)
        case .cone:
            local = [.init(x: 0, y: height, z: 0)] + circle(radius: width / 2, y: 0, count: 8)
        }
        return local.map { add(rotateY($0, yaw: primitive.yaw), primitive.position) }
    }

    private static func extent(_ value: Double) -> Double? {
        guard value.isFinite, value > 0 else { return nil }
        return min(maxExtent, max(minExtent, value))
    }

    private static func finite(_ value: OverlayClockVector) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }

    private static func boxCorners(width: Double, height: Double, depth: Double) -> [OverlayClockVector] {
        let hx = width / 2, hy = height / 2, hz = depth / 2
        var corners: [OverlayClockVector] = []
        for x in [-hx, hx] {
            for y in [-hy, hy] {
                for z in [-hz, hz] {
                    corners.append(.init(x: x, y: y, z: z))
                }
            }
        }
        return corners
    }

    private static func circle(radius: Double, y: Double, count: Int) -> [OverlayClockVector] {
        (0..<count).map { index in
            let angle = Double(index) / Double(count) * 2 * Double.pi
            return OverlayClockVector(x: cos(angle) * radius, y: y, z: sin(angle) * radius)
        }
    }

    private static func rotateY(_ point: OverlayClockVector, yaw: Double) -> OverlayClockVector {
        let cosine = cos(yaw), sine = sin(yaw)
        return .init(x: point.x * cosine + point.z * sine, y: point.y,
                     z: -point.x * sine + point.z * cosine)
    }

    private static func hull(_ points: [OverlayClockPoint]) -> [OverlayClockPoint] {
        var unique: [OverlayClockPoint] = []
        for point in points where point.x.isFinite && point.y.isFinite {
            if !unique.contains(where: { $0.x == point.x && $0.y == point.y }) { unique.append(point) }
        }
        guard unique.count >= 3 else { return unique }
        let sorted = unique.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func turn(_ o: OverlayClockPoint, _ a: OverlayClockPoint, _ b: OverlayClockPoint) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [OverlayClockPoint] = []
        for point in sorted {
            while lower.count >= 2 && turn(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 {
                lower.removeLast()
            }
            lower.append(point)
        }
        var upper: [OverlayClockPoint] = []
        for point in sorted.reversed() {
            while upper.count >= 2 && turn(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 {
                upper.removeLast()
            }
            upper.append(point)
        }
        lower.removeLast()
        upper.removeLast()
        return lower + upper
    }

    private static func bound(_ points: [OverlayClockPoint]) -> [OverlayClockPoint] {
        guard let first = points.first else { return [] }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        let span = max(maxX - minX, maxY - minY)
        guard span > maxSpan, span.isFinite else { return points }
        let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
        let scale = maxSpan / span
        return points.map { .init(x: cx + ($0.x - cx) * scale, y: cy + ($0.y - cy) * scale) }
    }

    private static func add(_ a: OverlayClockVector, _ b: OverlayClockVector) -> OverlayClockVector {
        .init(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
    }
    private static func sub(_ a: OverlayClockVector, _ b: OverlayClockVector) -> OverlayClockVector {
        .init(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
    }
    private static func scale(_ a: OverlayClockVector, _ k: Double) -> OverlayClockVector {
        .init(x: a.x * k, y: a.y * k, z: a.z * k)
    }
    private static func dot(_ a: OverlayClockVector, _ b: OverlayClockVector) -> Double {
        a.x * b.x + a.y * b.y + a.z * b.z
    }
    private static func cross(_ a: OverlayClockVector, _ b: OverlayClockVector) -> OverlayClockVector {
        .init(x: a.y * b.z - a.z * b.y, y: a.z * b.x - a.x * b.z, z: a.x * b.y - a.y * b.x)
    }
    private static func length(_ a: OverlayClockVector) -> Double { sqrt(dot(a, a)) }
    private static func normalized(_ a: OverlayClockVector) -> OverlayClockVector {
        let magnitude = length(a)
        return magnitude > 1e-12 ? scale(a, 1 / magnitude) : .zero
    }
}
