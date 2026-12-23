import Foundation

/// A small seeded generator (SplitMix64), so the same seed always draws the same lines.
public struct InkRandom: Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A value from -1 to 1.
    public mutating func signed() -> Double {
        Double(next() >> 11) / Double(1 << 53) * 2 - 1
    }

    /// FNV-1a. Unlike `hashValue`, it is the same on every launch, so replays match.
    public static func seed(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

/// One drawn line: points in sheet coordinates and the pen width at each.
public struct InkStroke: Equatable, Sendable {
    public var points: [BoardPoint]
    public var widths: [Double]

    public init(points: [BoardPoint], widths: [Double]) {
        self.points = points
        self.widths = widths
    }

    public var length: Double {
        var total: Double = 0
        for index in points.indices.dropFirst() {
            total += InkGeometry.distance(points[index - 1], points[index])
        }
        return total
    }

    /// The first `length` points of pen travel; nil when nothing is visible yet.
    public func prefix(length limit: Double) -> InkStroke? {
        guard limit > 0, points.count > 1, widths.count == points.count else { return nil }
        var travelled: Double = 0
        var outPoints: [BoardPoint] = [points[0]]
        var outWidths: [Double] = [widths[0]]
        for index in points.indices.dropFirst() {
            let step = InkGeometry.distance(points[index - 1], points[index])
            if travelled + step >= limit {
                let t = step > 0 ? (limit - travelled) / step : 0
                outPoints.append(InkGeometry.lerp(points[index - 1], points[index], t))
                outWidths.append(widths[index])
                break
            }
            travelled += step
            outPoints.append(points[index])
            outWidths.append(widths[index])
        }
        return InkStroke(points: outPoints, widths: outWidths)
    }
}

/// What a mark is made of, so a renderer can tone hatching down.
/// `void` is a filled spot that stays dark at night too: a pupil, a black hole.
public enum InkTone: String, Sendable { case line, hatch, solid, void }

/// One movement of the pen: one or two passes over the same stretch, drawn together.
public struct InkMark: Equatable, Sendable {
    public var passes: [InkStroke]
    public var tone: InkTone
    /// Closed outline to fill when `tone` is `.solid`.
    public var fill: [BoardPoint]
    /// Pen travel this mark takes.
    public var length: Double

    public init(passes: [InkStroke], tone: InkTone = .line, fill: [BoardPoint] = [], length: Double) {
        self.passes = passes
        self.tone = tone
        self.fill = fill
        self.length = length
    }
}

/// An ordered set of marks: a drawing the pen can make live.
public struct InkSketch: Equatable, Sendable {
    public var marks: [InkMark]

    public init(marks: [InkMark] = []) { self.marks = marks }

    public var length: Double { marks.reduce(0) { $0 + $1.length } }

    /// The natural time to draw it: 900 points a second, from 180 to 900 ms.
    public var duration: Double { min(0.9, max(0.18, length / 900)) }

    /// What is on the paper when `progress` (0 to 1) of the pen travel is done.
    public func partial(_ progress: Double) -> InkSketch {
        guard progress.isFinite, progress > 0 else { return InkSketch() }
        if progress >= 1 { return self }
        var remaining = length * progress
        var out: [InkMark] = []
        for mark in marks {
            guard remaining > 0 else { break }
            if remaining >= mark.length {
                out.append(mark)
            } else {
                let fraction = mark.length > 0 ? remaining / mark.length : 0
                let passes = mark.passes.compactMap { $0.prefix(length: $0.length * fraction) }
                if mark.tone != .solid && mark.tone != .void { out.append(InkMark(passes: passes, tone: mark.tone, length: remaining)) }
            }
            remaining -= mark.length
        }
        return InkSketch(marks: out)
    }

    /// Where the pen is at `progress`; nil for an empty drawing.
    public func tip(at progress: Double) -> BoardPoint? {
        let p = progress.isFinite ? min(1, max(0, progress)) : 0
        if p == 0 { return marks.first?.passes.first?.points.first ?? marks.first?.fill.first }
        let shown = partial(p)
        return shown.marks.last?.passes.first?.points.last ?? shown.marks.last?.fill.last
    }
}

/// How the pen should draw a path.
public struct InkPenStyle: Equatable, Sendable {
    public var width: Double
    /// Largest sideways wobble in points.
    public var jitter: Double
    public var passes: Int
    /// Run a little past corners and line ends.
    public var overshoot: Bool
    /// Dash and gap lengths; nil is a solid line. Dashed lines take one pass so the gaps stay open.
    public var dash: [Double]?

    public init(width: Double = 2.4, jitter: Double = 0.8, passes: Int = 2, overshoot: Bool = true, dash: [Double]? = nil) {
        self.width = width
        self.jitter = jitter
        self.passes = passes
        self.overshoot = overshoot
        self.dash = dash
    }
}

public enum InkGeometry {
    public static func distance(_ a: BoardPoint, _ b: BoardPoint) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        return (dx * dx + dy * dy).squareRoot()
    }

    public static func lerp(_ a: BoardPoint, _ b: BoardPoint, _ t: Double) -> BoardPoint {
        BoardPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    /// A run of smooth points with no sharp turn.
    struct Run {
        var points: [BoardPoint]
    }

    /// One `M ... ` section of a path, cut into runs at its corners.
    struct Subpath {
        var runs: [Run]
        var closed: Bool
        var outline: [BoardPoint] { runs.flatMap(\.points) }
    }

    /// Curves become short straight steps; a turn over 35 degrees starts a new run.
    static func flatten(_ commands: [InkCommand], step: Double = 2.5) -> [Subpath] {
        var result: [Subpath] = []
        var segments: [[BoardPoint]] = []
        var start = BoardPoint.zero
        var current = BoardPoint.zero
        var closed = false

        func finish() {
            guard !segments.isEmpty else { return }
            var runs: [Run] = []
            var points: [BoardPoint] = segments[0]
            for segment in segments.dropFirst() {
                if turnsSharply(points, segment) {
                    runs.append(Run(points: points))
                    points = segment
                } else {
                    points.append(contentsOf: segment.dropFirst())
                }
            }
            runs.append(Run(points: points))
            result.append(Subpath(runs: runs, closed: closed))
            segments = []
            closed = false
        }
        func count(_ length: Double) -> Int { min(240, max(1, Int((length / step).rounded(.up)))) }
        func add(_ points: [BoardPoint]) {
            guard let last = points.last, points.count > 1 else { return }
            if points.dropFirst().contains(where: { distance(points[0], $0) > 0.01 }) { segments.append(points) }
            current = last
        }
        func lineTo(_ to: BoardPoint) {
            let n = count(distance(current, to))
            let from = current
            add((0...n).map { lerp(from, to, Double($0) / Double(n)) })
        }

        for command in commands {
            switch command {
            case .move(let p):
                finish()
                start = p
                current = p
            case .line(let p):
                lineTo(p)
            case .quad(let c, let to):
                let from = current
                let n = count(distance(from, c) + distance(c, to))
                add((0...n).map { i in
                    let t = Double(i) / Double(n)
                    return lerp(lerp(from, c, t), lerp(c, to, t), t)
                })
            case .cubic(let c1, let c2, let to):
                let from = current
                let n = count(distance(from, c1) + distance(c1, c2) + distance(c2, to))
                add((0...n).map { i in
                    let t = Double(i) / Double(n)
                    let a = lerp(from, c1, t)
                    let b = lerp(c1, c2, t)
                    let c = lerp(c2, to, t)
                    return lerp(lerp(a, b, t), lerp(b, c, t), t)
                })
            case .close:
                if distance(current, start) > 0.01 { lineTo(start) }
                current = start
                closed = true
                finish()
            }
        }
        finish()
        return result
    }

    private static func direction(_ a: BoardPoint, _ b: BoardPoint) -> (Double, Double) {
        let d = distance(a, b)
        return d > 0 ? ((b.x - a.x) / d, (b.y - a.y) / d) : (1, 0)
    }

    private static func turnsSharply(_ before: [BoardPoint], _ after: [BoardPoint]) -> Bool {
        guard before.count > 1, after.count > 1 else { return false }
        let a = direction(before[before.count - 2], before[before.count - 1])
        let b = direction(after[0], after[1])
        return a.0 * b.0 + a.1 * b.1 < 0.82
    }

    /// Hatch lines inside closed outlines (even-odd), at `angle` degrees, `spacing` apart.
    static func hatchSegments(_ polygons: [[BoardPoint]], angle: Double = 38, spacing: Double = 7) -> [[BoardPoint]] {
        let radians = angle * .pi / 180
        let c = cos(radians)
        let s = sin(radians)
        // Rotate so the hatch direction (rising to the right on a y-down sheet) is horizontal.
        func rotate(_ p: BoardPoint) -> BoardPoint { BoardPoint(x: p.x * c - p.y * s, y: p.x * s + p.y * c) }
        func back(_ p: BoardPoint) -> BoardPoint { BoardPoint(x: p.x * c + p.y * s, y: -p.x * s + p.y * c) }
        let rotated = polygons.filter { $0.count > 2 }.map { $0.map(rotate) }
        let ys = rotated.flatMap { $0.map(\.y) }
        guard let low = ys.min(), let high = ys.max(), high > low, spacing > 0.5 else { return [] }
        var result: [[BoardPoint]] = []
        var y = low + spacing * 0.6
        var lines = 0
        while y < high, lines < 400 {
            var xs: [Double] = []
            for polygon in rotated {
                for index in polygon.indices {
                    let a = polygon[index]
                    let b = polygon[(index + 1) % polygon.count]
                    if (a.y <= y) != (b.y <= y) { xs.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x)) }
                }
            }
            xs.sort()
            var index = 0
            while index + 1 < xs.count {
                if xs[index + 1] - xs[index] > 2 {
                    result.append([back(BoardPoint(x: xs[index] + 0.6, y: y)), back(BoardPoint(x: xs[index + 1] - 0.6, y: y))])
                }
                index += 2
            }
            y += spacing
            lines += 1
        }
        return result
    }
}

/// Turns exact paths into hand-drawn marks. Same commands, style and seed give the same marks.
public enum InkPen {
    /// Outline marks for a path.
    public static func marks(_ commands: [InkCommand], style: InkPenStyle, random: inout InkRandom) -> [InkMark] {
        var out: [InkMark] = []
        for subpath in InkGeometry.flatten(commands) {
            let smoothLoop = subpath.closed && subpath.runs.count == 1
            for (index, run) in subpath.runs.enumerated() {
                let cornerStart = index > 0 || subpath.runs.count > 1
                let cornerEnd = index < subpath.runs.count - 1 || subpath.runs.count > 1
                let base = prepared(run.points, smoothLoop: smoothLoop, cornerStart: cornerStart,
                                    cornerEnd: cornerEnd, style: style)
                if let mark = mark(base, style: style, random: &random) { out.append(contentsOf: mark) }
            }
        }
        return out
    }

    /// Hatching inside the closed parts of a path.
    public static func hatch(_ commands: [InkCommand], spacing: Double = 7, width: Double = 1.1,
                             random: inout InkRandom) -> [InkMark] {
        let polygons = InkGeometry.flatten(commands).map(\.outline)
        let style = InkPenStyle(width: width, jitter: 0.5, passes: 1, overshoot: false)
        return InkGeometry.hatchSegments(polygons, spacing: spacing).compactMap { segment in
            let n = max(2, Int(InkGeometry.distance(segment[0], segment[1]) / 5))
            let points = (0...n).map { InkGeometry.lerp(segment[0], segment[1], Double($0) / Double(n)) }
            guard let made = stroke(points, style: style, width: width, random: &random) else { return nil }
            // Hatching is quick work, so it takes less of the pen's time than outlines.
            return InkMark(passes: [made], tone: .hatch, length: made.length * 0.3)
        }
    }

    /// A filled shape, such as a nut or an arrow head.
    public static func solid(_ commands: [InkCommand], tone: InkTone = .solid) -> [InkMark] {
        InkGeometry.flatten(commands).compactMap { subpath in
            let outline = subpath.outline
            guard outline.count > 2 else { return nil }
            return InkMark(passes: [], tone: tone, fill: outline, length: 8)
        }
    }

    /// Adds the overshoot: past corners, past free ends, and around the start of a closed loop.
    private static func prepared(_ points: [BoardPoint], smoothLoop: Bool, cornerStart: Bool, cornerEnd: Bool,
                                 style: InkPenStyle) -> [BoardPoint] {
        guard style.overshoot, points.count > 1, style.dash == nil else { return points }
        var result = points
        var length: Double = 0
        for index in points.indices.dropFirst() { length += InkGeometry.distance(points[index - 1], points[index]) }
        if smoothLoop {
            var extra = min(14, length * 0.07)
            var index = 1
            while extra > 0, index < points.count {
                result.append(points[index])
                extra -= InkGeometry.distance(points[index - 1], points[index])
                index += 1
            }
            return result
        }
        let reach = min(2.6, length * 0.05)
        func beyond(_ from: BoardPoint, _ end: BoardPoint, _ amount: Double) -> BoardPoint {
            let d = InkGeometry.distance(from, end)
            guard d > 0 else { return end }
            return BoardPoint(x: end.x + (end.x - from.x) / d * amount, y: end.y + (end.y - from.y) / d * amount)
        }
        let first = beyond(points[1], points[0], cornerStart ? reach : reach * 0.4)
        let last = beyond(points[points.count - 2], points[points.count - 1], cornerEnd ? reach : reach * 0.4)
        result.insert(first, at: 0)
        result.append(last)
        return result
    }

    private static func mark(_ points: [BoardPoint], style: InkPenStyle, random: inout InkRandom) -> [InkMark]? {
        if let dash = style.dash {
            guard let line = stroke(points, style: style, width: style.width, random: &random) else { return nil }
            return dashes(line, pattern: dash).map { InkMark(passes: [$0], length: $0.length) }
        }
        var passes: [InkStroke] = []
        for pass in 0..<min(2, max(1, style.passes)) {
            let width = pass == 0 ? style.width : style.width * 0.5
            guard let made = stroke(points, style: style, width: width, random: &random) else { return nil }
            passes.append(made)
        }
        return [InkMark(passes: passes, length: passes[0].length)]
    }

    /// Resamples, wobbles smoothly and varies the width like pen pressure.
    private static func stroke(_ points: [BoardPoint], style: InkPenStyle, width: Double,
                               random: inout InkRandom) -> InkStroke? {
        guard points.count > 1 else { return nil }
        var cumulative: [Double] = [0]
        for index in points.indices.dropFirst() {
            cumulative.append(cumulative[index - 1] + InkGeometry.distance(points[index - 1], points[index]))
        }
        let total = cumulative[cumulative.count - 1]
        guard total > 0.05 else { return nil }
        let wobble = style.jitter * min(1, 0.25 + total / 80)
        let knotSpacing = 34.0
        let knotCount = min(400, Int(total / knotSpacing) + 3)
        let offsets = (0..<knotCount).map { _ in random.signed() }
        let pressure = (0..<knotCount).map { _ in random.signed() }
        func noise(_ knots: [Double], _ distance: Double) -> Double {
            let position = distance / knotSpacing
            let low = min(knots.count - 2, max(0, Int(position)))
            let t = min(1, max(0, position - Double(low)))
            let ease = t * t * (3 - 2 * t)
            return knots[low] + (knots[low + 1] - knots[low]) * ease
        }
        var outPoints: [BoardPoint] = []
        var outWidths: [Double] = []
        outPoints.reserveCapacity(points.count)
        outWidths.reserveCapacity(points.count)
        for index in points.indices {
            let previous = points[max(0, index - 1)]
            let next = points[min(points.count - 1, index + 1)]
            let span = max(0.0001, InkGeometry.distance(previous, next))
            let nx = -(next.y - previous.y) / span
            let ny = (next.x - previous.x) / span
            let travelled = cumulative[index]
            let shift = noise(offsets, travelled) * wobble
            outPoints.append(BoardPoint(x: points[index].x + nx * shift, y: points[index].y + ny * shift))
            let edge = min(travelled, total - travelled)
            let taper = 0.72 + 0.28 * min(1, edge / max(1, min(9, total * 0.25)))
            outWidths.append(width * taper * (1 + 0.14 * noise(pressure, travelled)))
        }
        return InkStroke(points: outPoints, widths: outWidths)
    }

    private static func dashes(_ line: InkStroke, pattern: [Double]) -> [InkStroke] {
        guard pattern.count == 2, pattern[0] > 0, pattern[1] > 0 else { return [line] }
        var result: [InkStroke] = []
        var points: [BoardPoint] = [line.points[0]]
        var widths: [Double] = [line.widths[0]]
        var on = true
        var left = pattern[0]
        var index = 1
        var from = line.points[0]
        while index < line.points.count, result.count < 2000 {
            let to = line.points[index]
            let step = InkGeometry.distance(from, to)
            if step <= left {
                left -= step
                if on {
                    points.append(to)
                    widths.append(line.widths[index])
                }
                from = to
                index += 1
                continue
            }
            let cut = InkGeometry.lerp(from, to, left / step)
            if on {
                points.append(cut)
                widths.append(line.widths[index])
                result.append(InkStroke(points: points, widths: widths))
            }
            on.toggle()
            left = on ? pattern[0] : pattern[1]
            points = on ? [cut] : []
            widths = on ? [line.widths[index]] : []
            from = cut
        }
        if on, points.count > 1 { result.append(InkStroke(points: points, widths: widths)) }
        return result
    }
}
