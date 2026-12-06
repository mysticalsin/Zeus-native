import Foundation

/// One geometry sample the explanation reducer can accept for a whiteboard mark.
///
/// Vectors use `z = 0`. `space` is canvas. This type does not import or call the reducer.
/// A sibling copies these fields onto an explanation object and validates that object there.
/// The initializer returns nil when the mark cannot satisfy the kind: a point without a positive
/// radius, a rectangle without a positive size, an arrow that is not exactly two distinct points,
/// a path with fewer than two points, or a connector without two different ids.
public struct WhiteboardExplanationVector: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double = 0) {
        self.x = x
        self.y = y
        self.z = z
    }
}

public struct WhiteboardExplanationDraft: Equatable, Sendable {
    public var kind: String
    public var space: String
    public var size: WhiteboardExplanationVector?
    public var radius: Double?
    public var points: [WhiteboardExplanationVector]?
    public var fromID: String?
    public var toID: String?

    /// Geometry parameter names that are set. Label is empty. A pill is reported as `badge`.
    public var geometryKeys: Set<String> {
        var keys = Set<String>()
        if size != nil { keys.insert("size") }
        if radius != nil { keys.insert("radius") }
        if points != nil { keys.insert("points") }
        if fromID != nil { keys.insert("fromID") }
        if toID != nil { keys.insert("toID") }
        return keys
    }

    public init?(mark: WhiteboardMark) {
        guard let fields = Self.fields(for: mark) else { return nil }
        kind = fields.kind
        space = "canvas"
        size = fields.size
        radius = fields.radius
        points = fields.points
        fromID = fields.fromID
        toID = fields.toID
    }

    private struct Fields {
        var kind: String
        var size: WhiteboardExplanationVector?
        var radius: Double?
        var points: [WhiteboardExplanationVector]?
        var fromID: String?
        var toID: String?

        init(kind: String) {
            self.kind = kind
        }
    }

    private enum OptionalRadius {
        case omit
        case reject
        case value(Double)
    }

    private static func fields(for mark: WhiteboardMark) -> Fields? {
        var fields = Fields(kind: mark.kind.explanationKind)
        switch mark.kind {
        case .point, .ring:
            guard let radius = requiredRadius(mark.radius) else { return nil }
            fields.radius = radius
        case .frame, .rectangle, .highlight, .card:
            guard let size = vectorSize(mark.size) else { return nil }
            switch optionalRadius(mark.radius) {
            case .omit:
                break
            case .reject:
                return nil
            case .value(let radius):
                fields.radius = radius
            }
            fields.size = size
        case .badge, .pill:
            guard let radius = requiredRadius(mark.radius) else { return nil }
            fields.kind = "badge"
            fields.radius = radius
        case .label:
            break
        case .arrow, .underline:
            guard let points = polyline(mark.points, exact: 2) else { return nil }
            fields.points = points
        case .ellipse:
            guard mark.bounds.width > 0, mark.bounds.height > 0,
                  let points = polyline(WhiteboardSketch.ellipse(in: mark.bounds)) else { return nil }
            fields.points = points
        case .diamond:
            guard mark.bounds.width > 0, mark.bounds.height > 0,
                  let points = polyline(WhiteboardSketch.diamond(in: mark.bounds)) else { return nil }
            fields.points = points
        case .line, .ink, .path:
            guard let points = polyline(mark.points) else { return nil }
            fields.points = points
        case .connector:
            guard let from = mark.fromID, let to = mark.toID, from != to, validID(from), validID(to) else { return nil }
            fields.fromID = from
            fields.toID = to
        }
        return fields
    }

    private static func vectorSize(_ size: WhiteboardSize) -> WhiteboardExplanationVector? {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              size.width <= WhiteboardLimits.coordinate, size.height <= WhiteboardLimits.coordinate else { return nil }
        return WhiteboardExplanationVector(x: size.width, y: size.height, z: 0)
    }

    private static func requiredRadius(_ value: Double) -> Double? {
        guard value.isFinite, value > 0, value <= WhiteboardLimits.coordinate else { return nil }
        return value
    }

    private static func optionalRadius(_ value: Double) -> OptionalRadius {
        if value == 0 { return .omit }
        guard value.isFinite, value > 0, value <= WhiteboardLimits.coordinate else { return .reject }
        return .value(value)
    }

    private static func polyline(_ points: [WhiteboardPoint], exact: Int? = nil) -> [WhiteboardExplanationVector]? {
        if let exact, points.count != exact { return nil }
        guard points.count >= 2, points.count <= 1_024 else { return nil }
        var vectors: [WhiteboardExplanationVector] = []
        vectors.reserveCapacity(points.count)
        for point in points {
            guard WhiteboardCoordinates.finite(point) else { return nil }
            vectors.append(WhiteboardExplanationVector(x: point.x, y: point.y, z: 0))
        }
        let distinct = zip(vectors, vectors.dropFirst()).contains { lhs, rhs in
            lhs.x != rhs.x || lhs.y != rhs.y || lhs.z != rhs.z
        }
        guard distinct else { return nil }
        return vectors
    }

    private static func validID(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
        }
    }
}
