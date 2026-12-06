import Foundation

/// A point on the clear glass board. The origin is the top-left of the glass and y grows downward.
public struct GlassBoardPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// One ink segment on the glass board.
///
/// Motion draws a stable bow off the chord. Reduce Motion replaces that bow
/// with the straight segment between the same endpoints, in the same step.
/// The caller passes the accessibility Reduce Motion setting. This type does
/// not read a system setting, a clock, or a display.
public enum GlassBoardSegment {
    /// Shortest bow, in board points, once a segment is long enough to leave the chord.
    public static let bowMinimum = 6.0
    /// Longest bow, in board points.
    public static let bowMaximum = 10.0

    /// The points to stroke. Empty when an endpoint is not finite or the segment has no length.
    /// Reduce Motion returns the two endpoints and nothing between them.
    public static func stroke(from start: GlassBoardPoint, to end: GlassBoardPoint, reduceMotion: Bool) -> [GlassBoardPoint] {
        guard drawable(start, end) else { return [] }
        if reduceMotion { return [start, end] }
        let control = bow(from: start, to: end)
        return (0...sampleCount).map { step in
            quadratic(start, control, end, Double(step) / Double(sampleCount))
        }
    }

    /// A polyline of straight segments under Reduce Motion. A bowed redraw joins the same chords
    /// without repeating a shared endpoint. A segment that cannot be drawn is left out.
    public static func stroke(_ points: [GlassBoardPoint], reduceMotion: Bool) -> [GlassBoardPoint] {
        guard points.count >= 2 else { return [] }
        var drawn: [GlassBoardPoint] = []
        for index in 1..<points.count {
            let segment = stroke(from: points[index - 1], to: points[index], reduceMotion: reduceMotion)
            guard let first = segment.first else { continue }
            if drawn.last == first {
                drawn.append(contentsOf: segment.dropFirst())
            } else {
                drawn.append(contentsOf: segment)
            }
        }
        return drawn
    }

    /// The quadratic control. Reduce Motion keeps it on the chord, at the midpoint.
    /// Nil when the segment cannot be drawn.
    public static func control(from start: GlassBoardPoint, to end: GlassBoardPoint, reduceMotion: Bool) -> GlassBoardPoint? {
        guard drawable(start, end) else { return nil }
        if reduceMotion {
            return GlassBoardPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        }
        return bow(from: start, to: end)
    }

    /// Perpendicular distance from `point` to the infinite chord through `start` and `end`.
    public static func chordOffset(_ point: GlassBoardPoint, from start: GlassBoardPoint, to end: GlassBoardPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let cross = (point.x - start.x) * dy - (point.y - start.y) * dx
        return abs(cross) / length
    }

    private static let sampleCount = 8

    private static func drawable(_ start: GlassBoardPoint, _ end: GlassBoardPoint) -> Bool {
        guard start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite else { return false }
        return hypot(end.x - start.x, end.y - start.y) > 0.000_000_001
    }

    /// A stable perpendicular nudge. A segment of one point or shorter stays on the chord.
    private static func bow(from start: GlassBoardPoint, to end: GlassBoardPoint) -> GlassBoardPoint {
        let mid = GlassBoardPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return mid }
        let nx = -dy / length
        let ny = dx / length
        let seed = start.x.bitPattern ^ start.y.bitPattern ^ end.x.bitPattern ^ end.y.bitPattern
        let sign: Double = (seed & 1) == 0 ? 1 : -1
        let amount = min(bowMaximum, max(bowMinimum, length * 0.08)) * sign
        return GlassBoardPoint(x: mid.x + nx * amount, y: mid.y + ny * amount)
    }

    private static func quadratic(_ start: GlassBoardPoint, _ control: GlassBoardPoint, _ end: GlassBoardPoint, _ t: Double) -> GlassBoardPoint {
        let clamped = min(1, max(0, t))
        let u = 1 - clamped
        return GlassBoardPoint(
            x: u * u * start.x + 2 * u * clamped * control.x + clamped * clamped * end.x,
            y: u * u * start.y + 2 * u * clamped * control.y + clamped * clamped * end.y)
    }
}
