import Foundation

/// Hand-drawn paths for whiteboard tools. A seeded bow keeps a stroke stable
/// between frames. Reduce Motion draws the plain geometry.
/// This is Zeus ink: rounded strokes in overlay points, not a port of another board's renderer.
public struct InkToolSketchPath: Equatable, Sendable {
    public var strokes: [[InkToolPoint]]
    public var closed: Bool
    public var fill: [InkToolPoint]
    public var fillAlpha: Double
    public var text: String
    public var textOrigin: InkToolPoint?

    public init(
        strokes: [[InkToolPoint]] = [],
        closed: Bool = false,
        fill: [InkToolPoint] = [],
        fillAlpha: Double = 0,
        text: String = "",
        textOrigin: InkToolPoint? = nil
    ) {
        self.strokes = strokes
        self.closed = closed
        self.fill = fill
        self.fillAlpha = fillAlpha
        self.text = text
        self.textOrigin = textOrigin
    }
}

public enum InkToolSketch {
    public static let textSize = 15.0
    public static let stickyRadius = 10.0
    public static let minimumShape: Double = 3

    public static func path(for mark: WhiteboardMark, reduceMotion: Bool) -> InkToolSketchPath {
        switch mark.tool {
        case .line:
            return openStroke(from: mark.start, to: mark.end, style: mark.style, reduceMotion: reduceMotion, arrow: false)
        case .arrow:
            return openStroke(from: mark.start, to: mark.end, style: mark.style, reduceMotion: reduceMotion, arrow: true)
        case .rect:
            let corners = rectCorners(mark.start, mark.end)
            return closedStroke(corners, style: mark.style, reduceMotion: reduceMotion)
        case .diamond:
            return closedStroke(diamondCorners(mark.start, mark.end), style: mark.style, reduceMotion: reduceMotion)
        case .ellipse:
            return closedStroke(ellipse(mark.start, mark.end, reduceMotion: reduceMotion), style: mark.style, reduceMotion: reduceMotion, bowEdges: false)
        case .ink:
            let smoothed = smooth(mark.points.isEmpty ? [mark.start] : mark.points, reduceMotion: reduceMotion)
            return stroked(smoothed, closed: false, style: mark.style, reduceMotion: reduceMotion)
        case .sticky:
            let card = roundedRect(mark.start, mark.end, radius: stickyRadius)
            return InkToolSketchPath(
                strokes: [card],
                closed: true,
                fill: card,
                fillAlpha: InkToolStyle.stickyWashAlpha,
                text: mark.text,
                textOrigin: textOrigin(mark.start, mark.end)
            )
        case .text:
            return InkToolSketchPath(text: mark.text, textOrigin: mark.start)
        case .selection, .eraser:
            return InkToolSketchPath()
        }
    }

    /// Straight when motion is reduced or the segment is short. Otherwise the midpoint leaves the chord.
    public static func bowed(_ start: InkToolPoint, _ end: InkToolPoint, seed: UInt64, reduceMotion: Bool) -> [InkToolPoint] {
        let length = start.distance(to: end)
        let amount = bowAmount(length: length, reduceMotion: reduceMotion)
        guard amount > 0 else { return [start, end] }
        let dx = end.x - start.x
        let dy = end.y - start.y
        let nx = -dy / length
        let ny = dx / length
        let sign: Double = (seed & 1) == 0 ? 1 : -1
        let steps = max(4, min(16, Int(length / 8)))
        var points: [InkToolPoint] = []
        points.reserveCapacity(steps + 1)
        for step in 0...steps {
            let t = Double(step) / Double(steps)
            let bow = sin(t * .pi) * amount * sign
            points.append(InkToolPoint(x: start.x + dx * t + nx * bow, y: start.y + dy * t + ny * bow))
        }
        return points
    }

    public static func bowAmount(length: Double, reduceMotion: Bool) -> Double {
        guard !reduceMotion, length >= 28 else { return 0 }
        return min(2.2, length * 0.018)
    }

    public static func seed(for id: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }

    static func rectCorners(_ start: InkToolPoint, _ end: InkToolPoint) -> [InkToolPoint] {
        let box = InkToolBox(start: start, end: end)
        return [
            InkToolPoint(x: box.minX, y: box.minY),
            InkToolPoint(x: box.maxX, y: box.minY),
            InkToolPoint(x: box.maxX, y: box.maxY),
            InkToolPoint(x: box.minX, y: box.maxY),
        ]
    }

    static func diamondCorners(_ start: InkToolPoint, _ end: InkToolPoint) -> [InkToolPoint] {
        let box = InkToolBox(start: start, end: end)
        let midX = (box.minX + box.maxX) / 2
        let midY = (box.minY + box.maxY) / 2
        return [
            InkToolPoint(x: midX, y: box.minY),
            InkToolPoint(x: box.maxX, y: midY),
            InkToolPoint(x: midX, y: box.maxY),
            InkToolPoint(x: box.minX, y: midY),
        ]
    }

    static func ellipse(_ start: InkToolPoint, _ end: InkToolPoint, reduceMotion: Bool) -> [InkToolPoint] {
        let box = InkToolBox(start: start, end: end)
        let cx = (box.minX + box.maxX) / 2
        let cy = (box.minY + box.maxY) / 2
        let rx = max(box.width / 2, 0.5)
        let ry = max(box.height / 2, 0.5)
        let steps = 40
        var points: [InkToolPoint] = []
        points.reserveCapacity(steps)
        for step in 0..<steps {
            let t = Double(step) / Double(steps) * 2 * .pi
            let wobble = reduceMotion ? 1.0 : 1 + sin(t * 3) * 0.015
            points.append(InkToolPoint(x: cx + cos(t) * rx * wobble, y: cy + sin(t) * ry * wobble))
        }
        return points
    }

    static func roundedRect(_ start: InkToolPoint, _ end: InkToolPoint, radius: Double) -> [InkToolPoint] {
        let box = InkToolBox(start: start, end: end)
        let radius = min(radius, min(box.width, box.height) / 2)
        guard radius > 0.5 else { return rectCorners(start, end) }
        let corners: [(Double, Double, Double)] = [
            (box.maxX - radius, box.minY + radius, -.pi / 2),
            (box.maxX - radius, box.maxY - radius, 0),
            (box.minX + radius, box.maxY - radius, .pi / 2),
            (box.minX + radius, box.minY + radius, .pi),
        ]
        var points: [InkToolPoint] = []
        for (cx, cy, startAngle) in corners {
            for step in 0..<6 {
                let angle = startAngle + Double(step) / 6 * (.pi / 2)
                points.append(InkToolPoint(x: cx + cos(angle) * radius, y: cy + sin(angle) * radius))
            }
        }
        return points
    }

    private static func openStroke(
        from start: InkToolPoint,
        to end: InkToolPoint,
        style: InkToolStyle,
        reduceMotion: Bool,
        arrow: Bool
    ) -> InkToolSketchPath {
        let length = start.distance(to: end)
        guard length > 0.5 else {
            return stroked([start], closed: false, style: style, reduceMotion: true)
        }
        if !arrow {
            let line = bowed(start, end, seed: seed(for: "\(start.x),\(start.y),\(end.x),\(end.y)"), reduceMotion: reduceMotion)
            return stroked(line, closed: false, style: style, reduceMotion: reduceMotion)
        }
        let head = min(16, max(7, length * 0.22))
        let dx = (end.x - start.x) / length
        let dy = (end.y - start.y) / length
        let base = InkToolPoint(x: end.x - dx * head, y: end.y - dy * head)
        let wing = head * 0.62
        let left = InkToolPoint(x: base.x + -dy * wing, y: base.y + dx * wing)
        let right = InkToolPoint(x: base.x - -dy * wing, y: base.y - dx * wing)
        let shaft = bowed(start, base, seed: seed(for: "arrow-\(start.x),\(start.y),\(end.x),\(end.y)"), reduceMotion: reduceMotion)
        var path = stroked(shaft, closed: false, style: style, reduceMotion: reduceMotion)
        path.fill = [end, left, right]
        path.fillAlpha = 1
        return path
    }

    private static func closedStroke(_ corners: [InkToolPoint], style: InkToolStyle, reduceMotion: Bool, bowEdges: Bool = true) -> InkToolSketchPath {
        guard corners.count >= 3 else { return InkToolSketchPath() }
        var points: [InkToolPoint] = []
        if bowEdges && !reduceMotion {
            for index in corners.indices {
                let next = corners[(index + 1) % corners.count]
                let edge = bowed(corners[index], next, seed: seed(for: "edge-\(index)"), reduceMotion: false)
                if index == 0 {
                    points.append(contentsOf: edge)
                } else {
                    points.append(contentsOf: edge.dropFirst())
                }
            }
        } else {
            points = corners
        }
        return stroked(points, closed: true, style: style, reduceMotion: true)
    }

    private static func stroked(
        _ points: [InkToolPoint],
        closed: Bool,
        style: InkToolStyle,
        reduceMotion: Bool
    ) -> InkToolSketchPath {
        let primary = points.filter(\.isFinite)
        guard !primary.isEmpty else { return InkToolSketchPath() }
        var strokes = [primary]
        if !reduceMotion, style.dash == .solid, primary.count >= 2 {
            strokes.append(companion(primary, offset: 0.65))
        }
        return InkToolSketchPath(strokes: strokes.filter { !$0.isEmpty }, closed: closed)
    }

    /// A second pass just off the stroke, so solid ink reads as a pencil edge.
    static func companion(_ points: [InkToolPoint], offset: Double) -> [InkToolPoint] {
        guard points.count >= 2, offset != 0 else { return [] }
        return points.enumerated().map { index, point in
            let previous = points[max(0, index - 1)]
            let next = points[min(points.count - 1, index + 1)]
            let dx = next.x - previous.x
            let dy = next.y - previous.y
            let length = (dx * dx + dy * dy).squareRoot()
            guard length > 0.001 else { return point }
            return InkToolPoint(x: point.x + (-dy / length) * offset, y: point.y + (dx / length) * offset)
        }
    }

    static func smooth(_ points: [InkToolPoint], reduceMotion: Bool) -> [InkToolPoint] {
        let finite = points.filter(\.isFinite)
        guard finite.count >= 3, !reduceMotion else { return finite }
        var smoothed = [finite[0]]
        for index in 1..<(finite.count - 1) {
            let previous = finite[index - 1]
            let current = finite[index]
            let next = finite[index + 1]
            smoothed.append(InkToolPoint(
                x: previous.x * 0.25 + current.x * 0.5 + next.x * 0.25,
                y: previous.y * 0.25 + current.y * 0.5 + next.y * 0.25
            ))
        }
        smoothed.append(finite[finite.count - 1])
        return smoothed
    }

    private static func textOrigin(_ start: InkToolPoint, _ end: InkToolPoint) -> InkToolPoint {
        let box = InkToolBox(start: start, end: end)
        return InkToolPoint(x: box.minX + 8, y: box.minY + 8)
    }
}
