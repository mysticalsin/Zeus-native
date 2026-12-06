import Foundation

/// Display-local point. The origin is the top-left of the glass and y grows downward.
public struct GlassPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: GlassPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

public struct GlassRect: Equatable, Sendable {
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

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func contains(_ point: GlassPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func contains(_ other: GlassRect) -> Bool {
        other.minX >= minX && other.maxX <= maxX && other.minY >= minY && other.maxY <= maxY
    }
}

public enum GlassTool: String, CaseIterable, Equatable, Sendable {
    case select, rectangle, diamond, ellipse, triangle, arrow, line, ink, text, sticky, eraser

    /// Empty glass stays click-through until a stroke of one of these tools has traveled.
    public var capturesAfterTravel: Bool {
        switch self {
        case .rectangle, .diamond, .ellipse, .triangle, .arrow, .line, .ink, .text, .sticky:
            return true
        case .select, .eraser:
            return false
        }
    }

    public var placesOnMouseUp: Bool { self == .text || self == .sticky }

    public static func inventory(_ raw: String) -> GlassTool? {
        switch raw.lowercased() {
        case "v", "1": return .select
        case "r", "2": return .rectangle
        case "d", "3": return .diamond
        case "o", "4": return .ellipse
        case "y", "9": return .triangle
        case "a", "5": return .arrow
        case "l", "6": return .line
        case "p", "7": return .ink
        case "t", "8": return .text
        case "n": return .sticky
        case "e", "0": return .eraser
        default: return nil
        }
    }
}

public enum GlassDash: String, Equatable, Sendable {
    case solid, dashed, dotted
}

public struct GlassStrokeStyle: Equatable, Sendable {
    public var weight: Double
    public var color: String
    public var dash: GlassDash
    public init(weight: Double, color: String, dash: GlassDash) {
        self.weight = weight
        self.color = color
        self.dash = dash
    }

    public static let ink = GlassStrokeStyle(weight: 2, color: "#1C1C1E", dash: .solid)
}

public enum GlassMarkRole: String, Equatable, Sendable {
    /// User ink, shapes, arrows, and stickies. These can be hit.
    case drawn
    /// Assistant labels, badges, and pills. They are visible and do not take the pointer.
    case callout
}

public enum GlassInkLimits {
    public static let maxFillOpacity = 0.4
    public static let stickyWashOpacity = 0.34
    public static let travelPoints = 4.0
    public static let moveSlop = 2.0
    public static let hitSlop = 6.0
    public static let minShape = 3.0
    public static let maxPoints = 64
    public static let boardFillOpacity = 0.0
    /// A dotted gap stays visible as the stroke gets heavier.
    public static func dottedGap(weight: Double) -> Double { max(6, weight + 4) }
}

/// One stable bow for a segment. Reduced motion uses the straight midpoint.
/// The offset is a perpendicular nudge from the segment itself, not a port of another stroke engine.
public enum GlassSketch {
    public static func control(from start: GlassPoint, to end: GlassPoint, reducedMotion: Bool) -> GlassPoint {
        let mid = GlassPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        if reducedMotion { return mid }
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 1 else { return mid }
        let nx = -dy / length
        let ny = dx / length
        let seed = Int(start.x * 4) ^ Int(start.y * 8) ^ Int(end.x * 3) ^ Int(end.y * 5)
        let sign: Double = (seed & 1) == 0 ? 1 : -1
        let amount = min(10, max(6, length * 0.08)) * sign
        return GlassPoint(x: mid.x + nx * amount, y: mid.y + ny * amount)
    }

    public static func point(from start: GlassPoint, to end: GlassPoint, t: Double, reducedMotion: Bool) -> GlassPoint {
        let control = control(from: start, to: end, reducedMotion: reducedMotion)
        let clamped = min(1, max(0, t))
        let u = 1 - clamped
        return GlassPoint(
            x: u * u * start.x + 2 * u * clamped * control.x + clamped * clamped * end.x,
            y: u * u * start.y + 2 * u * clamped * control.y + clamped * clamped * end.y
        )
    }
}

public struct GlassInkMark: Equatable, Sendable {
    public var id: String
    public var kind: GlassTool
    public var role: GlassMarkRole
    public var points: [GlassPoint]
    public var text: String
    public var style: GlassStrokeStyle
    public var selected: Bool

    public init(id: String, kind: GlassTool, role: GlassMarkRole = .drawn, points: [GlassPoint], text: String = "",
                style: GlassStrokeStyle = .ink, selected: Bool = false) {
        self.id = id
        self.kind = kind
        self.role = role
        self.points = points
        self.text = text
        self.style = style
        self.selected = selected
    }

    public var bounds: GlassRect {
        guard let first = points.first else { return GlassRect(x: 0, y: 0, width: 0, height: 0) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        return GlassRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    /// The top-left corner of the axis-aligned box. Diamond and ellipse strokes do not pass through it.
    public var boxCorner: GlassPoint {
        GlassPoint(x: bounds.minX, y: bounds.minY)
    }

    public var center: GlassPoint {
        let box = bounds
        return GlassPoint(x: box.x + box.width / 2, y: box.y + box.height / 2)
    }

    public var isBlankText: Bool {
        kind == .text && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func hit(_ point: GlassPoint, slop: Double = GlassInkLimits.hitSlop) -> Bool {
        if role == .callout { return false }
        switch kind {
        case .diamond, .ellipse:
            return outlineHit(point, slop: slop) && !missesBoxCorner(point)
        case .rectangle, .triangle, .line, .arrow, .ink:
            return outlineHit(point, slop: slop)
        case .sticky, .text:
            return bounds.inset(by: -slop).contains(point)
        case .select, .eraser:
            return false
        }
    }

    private func missesBoxCorner(_ point: GlassPoint) -> Bool {
        let box = bounds
        let rx = box.width / 2
        let ry = box.height / 2
        guard rx > 0, ry > 0 else { return true }
        let cx = box.x + rx
        let cy = box.y + ry
        return abs(point.x - cx) >= rx - 0.01 && abs(point.y - cy) >= ry - 0.01
    }

    private func outlineHit(_ point: GlassPoint, slop: Double) -> Bool {
        switch kind {
        case .diamond:
            return diamondDistance(point) <= slop
        case .ellipse:
            return ellipseDistance(point) <= slop
        case .rectangle, .sticky, .text:
            return rectangleOutlineDistance(point) <= slop
        case .triangle, .line, .arrow, .ink:
            return polylineDistance(point) <= slop
        case .select, .eraser:
            return false
        }
    }

    private func diamondDistance(_ point: GlassPoint) -> Double {
        let box = bounds
        let rx = box.width / 2
        let ry = box.height / 2
        guard rx > 0, ry > 0 else { return .infinity }
        let nx = abs(point.x - (box.x + rx)) / rx
        let ny = abs(point.y - (box.y + ry)) / ry
        return abs(nx + ny - 1) * min(rx, ry)
    }

    private func ellipseDistance(_ point: GlassPoint) -> Double {
        let box = bounds
        let rx = box.width / 2
        let ry = box.height / 2
        guard rx > 0, ry > 0 else { return .infinity }
        let nx = (point.x - (box.x + rx)) / rx
        let ny = (point.y - (box.y + ry)) / ry
        let scaled = (nx * nx + ny * ny).squareRoot()
        return abs(scaled - 1) * min(rx, ry)
    }

    private func rectangleOutlineDistance(_ point: GlassPoint) -> Double {
        let box = bounds
        let inset = box.inset(by: 0)
        let dx = max(inset.minX - point.x, 0, point.x - inset.maxX)
        let dy = max(inset.minY - point.y, 0, point.y - inset.maxY)
        if dx == 0 && dy == 0 {
            let edge = min(point.x - inset.minX, inset.maxX - point.x, point.y - inset.minY, inset.maxY - point.y)
            return max(0, edge)
        }
        return (dx * dx + dy * dy).squareRoot()
    }

    private func polylineDistance(_ point: GlassPoint) -> Double {
        guard points.count >= 2 else { return points.first?.distance(to: point) ?? .infinity }
        var best = Double.infinity
        for index in points.indices.dropLast() {
            best = min(best, GlassInkMark.segmentDistance(point, points[index], points[index + 1]))
        }
        return best
    }

    private static func segmentDistance(_ point: GlassPoint, _ start: GlassPoint, _ end: GlassPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared <= 0 { return point.distance(to: start) }
        let t = min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        return point.distance(to: GlassPoint(x: start.x + t * dx, y: start.y + t * dy))
    }
}

extension GlassRect {
    func inset(by amount: Double) -> GlassRect {
        GlassRect(x: x - amount, y: y - amount, width: width + amount * 2, height: height + amount * 2)
    }

    static func spanning(_ a: GlassPoint, _ b: GlassPoint) -> GlassRect {
        GlassRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    static func intersection(_ a: GlassRect, _ b: GlassRect) -> GlassRect {
        let x = max(a.minX, b.minX)
        let y = max(a.minY, b.minY)
        let maxX = min(a.maxX, b.maxX)
        let maxY = min(a.maxY, b.maxY)
        return GlassRect(x: x, y: y, width: max(0, maxX - x), height: max(0, maxY - y))
    }
}
