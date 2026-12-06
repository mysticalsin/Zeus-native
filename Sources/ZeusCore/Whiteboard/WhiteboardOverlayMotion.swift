import Foundation

public enum WhiteboardEasing: String, Codable, Sendable {
    case linear
    case easeInOut

    public func apply(_ t: Double) -> Double {
        let clamped = min(1, max(0, t))
        switch self {
        case .linear:
            return clamped
        case .easeInOut:
            return clamped * clamped * (3 - 2 * clamped)
        }
    }
}

public enum WhiteboardCueKind: String, Codable, Sendable {
    case reveal
    case fade
    case move
    case pulse
}

/// A presentation cue on the host clock. Times are milliseconds on that clock.
/// They are not a words-per-minute estimate and they do not claim audio alignment.
public struct WhiteboardCue: Equatable, Sendable, Codable {
    public var id: String
    public var markID: String
    public var atMs: Double
    public var durationMs: Double
    public var easing: WhiteboardEasing
    public var kind: WhiteboardCueKind
    public var from: WhiteboardPoint?
    public var to: WhiteboardPoint?

    public init(id: String, markID: String, atMs: Double, durationMs: Double,
                easing: WhiteboardEasing = .easeInOut, kind: WhiteboardCueKind,
                from: WhiteboardPoint? = nil, to: WhiteboardPoint? = nil) {
        self.id = id
        self.markID = markID
        self.atMs = atMs
        self.durationMs = durationMs
        self.easing = easing
        self.kind = kind
        self.from = from
        self.to = to
    }
}

public enum WhiteboardMotion {
    /// Fraction of a cue at `nowMs`. Reduced Motion snaps an in-progress cue to its end
    /// and leaves a cue that has not started at zero, so order stays without a traveling stroke.
    public static func fraction(nowMs: Double, cue: WhiteboardCue, reduceMotion: Bool) -> Double {
        guard nowMs.isFinite, cue.atMs.isFinite, cue.durationMs.isFinite else { return 1 }
        let duration = max(cue.durationMs, 1)
        let raw = min(1, max(0, (nowMs - cue.atMs) / duration))
        if reduceMotion { return raw <= 0 ? 0 : 1 }
        return cue.easing.apply(raw)
    }

    /// Prefix of a polyline by cumulative arc length. `fraction` is 0...1.
    public static func prefix(_ points: [WhiteboardPoint], fraction: Double) -> [WhiteboardPoint] {
        guard let first = points.first else { return [] }
        if points.count == 1 || fraction >= 1 { return points }
        if fraction <= 0 { return [first] }
        var total = 0.0
        var lengths = [0.0]
        for index in 1..<points.count {
            total += whiteboardDistance(points[index - 1], points[index])
            lengths.append(total)
        }
        guard total > 0 else { return [first] }
        let target = total * min(1, max(0, fraction))
        var segment = 1
        while segment < lengths.count && lengths[segment] < target { segment += 1 }
        guard segment < points.count else { return points }
        let startLength = lengths[segment - 1]
        let span = lengths[segment] - startLength
        let t = span > 0 ? (target - startLength) / span : 0
        let a = points[segment - 1]
        let b = points[segment]
        let tip = WhiteboardPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        return Array(points.prefix(segment)) + [tip]
    }

    /// The cue that should drive `markID` at `nowMs`: the one that has started and started latest.
    public static func activeCue(for markID: String, cues: [WhiteboardCue], nowMs: Double) -> WhiteboardCue? {
        cues.filter { $0.markID == markID && nowMs >= $0.atMs }
            .max { lhs, rhs in lhs.atMs < rhs.atMs }
    }
}

/// Original sketch stroke. Roughness 0 returns the input points.
/// Offset is perpendicular to each segment and bounded by the stroke weight.
/// The sequence is a pure function of `seed` so a redraw does not crawl.
public enum WhiteboardSketch {
    public static func stroke(_ points: [WhiteboardPoint], seed: UInt64, roughness: Double, weight: Double) -> [WhiteboardPoint] {
        guard points.count >= 2, roughness > 0 else { return points }
        let amplitude = min(8, max(0, roughness) * max(1.2, weight * 0.45))
        guard amplitude > 0 else { return points }
        var samples: [WhiteboardPoint] = []
        let step = 8.0
        for index in 1..<points.count {
            let a = points[index - 1]
            let b = points[index]
            let length = whiteboardDistance(a, b)
            let count = max(1, Int((length / step).rounded(.up)))
            let dx = b.x - a.x
            let dy = b.y - a.y
            let normalX = length > 0 ? -dy / length : 0
            let normalY = length > 0 ? dx / length : 0
            let start = samples.isEmpty ? 0 : 1
            if samples.isEmpty { samples.append(a) }
            for sample in start...count {
                let t = Double(sample) / Double(count)
                let wobble = unit(seed, index * 32 + sample) * amplitude * (sample == count ? 0.15 : 1)
                samples.append(WhiteboardPoint(
                    x: a.x + dx * t + normalX * wobble,
                    y: a.y + dy * t + normalY * wobble))
                if samples.count >= WhiteboardLimits.points { return samples }
            }
        }
        return samples
    }

    /// Closed outline of a rounded rectangle, in board points, before the camera.
    public static func roundedRectangle(in rect: WhiteboardRect, cornerRadius: Double, samples: Int = 6) -> [WhiteboardPoint] {
        let radius = min(max(0, cornerRadius), min(rect.width, rect.height) / 2)
        guard radius > 0.5 else {
            return [
                WhiteboardPoint(x: rect.x, y: rect.y),
                WhiteboardPoint(x: rect.maxX, y: rect.y),
                WhiteboardPoint(x: rect.maxX, y: rect.maxY),
                WhiteboardPoint(x: rect.x, y: rect.maxY),
                WhiteboardPoint(x: rect.x, y: rect.y),
            ]
        }
        let corners: [(WhiteboardPoint, Double)] = [
            (WhiteboardPoint(x: rect.maxX - radius, y: rect.y + radius), -.pi / 2),
            (WhiteboardPoint(x: rect.maxX - radius, y: rect.maxY - radius), 0),
            (WhiteboardPoint(x: rect.x + radius, y: rect.maxY - radius), .pi / 2),
            (WhiteboardPoint(x: rect.x + radius, y: rect.y + radius), .pi),
        ]
        var points: [WhiteboardPoint] = []
        for (center, start) in corners {
            for step in 0...samples {
                let angle = start + (.pi / 2) * Double(step) / Double(samples)
                points.append(WhiteboardPoint(
                    x: center.x + radius * cos(angle),
                    y: center.y + radius * sin(angle)))
            }
        }
        if let first = points.first { points.append(first) }
        return points
    }

    public static func ellipse(in rect: WhiteboardRect, samples: Int = 48) -> [WhiteboardPoint] {
        let cx = rect.midX
        let cy = rect.midY
        let rx = max(rect.width / 2, 0.5)
        let ry = max(rect.height / 2, 0.5)
        var points: [WhiteboardPoint] = []
        let count = max(12, samples)
        for step in 0...count {
            let angle = -.pi / 2 + (2 * .pi) * Double(step) / Double(count)
            points.append(WhiteboardPoint(x: cx + rx * cos(angle), y: cy + ry * sin(angle)))
        }
        return points
    }

    public static func diamond(in rect: WhiteboardRect) -> [WhiteboardPoint] {
        [
            WhiteboardPoint(x: rect.midX, y: rect.y),
            WhiteboardPoint(x: rect.maxX, y: rect.midY),
            WhiteboardPoint(x: rect.midX, y: rect.maxY),
            WhiteboardPoint(x: rect.x, y: rect.midY),
            WhiteboardPoint(x: rect.midX, y: rect.y),
        ]
    }

    private static func unit(_ seed: UInt64, _ index: Int) -> Double {
        var x = seed &+ UInt64(bitPattern: Int64(index)) &* 0x9E37_79B9_7F4A_7C15
        x ^= x >> 30
        x &*= 0xBF58_476D_1CE4_E5B9
        x ^= x >> 27
        x &*= 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        let span = Double(x % 20_001) / 10_000
        return span - 1
    }
}
