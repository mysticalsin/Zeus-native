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
        if reduceMotion { return nowMs < cue.atMs ? 0 : 1 }
        let duration = max(cue.durationMs, 1)
        let raw = min(1, max(0, (nowMs - cue.atMs) / duration))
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
            let d = whiteboardDistance(points[index - 1], points[index])
            total += d.isFinite ? d : 0
            lengths.append(total)
        }
        guard total.isFinite, total > 0 else { return [first] }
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

/// Original hand-drawn sketch stroke (Excalidraw-style smooth organic ink).
/// Roughness 0 returns the input points unchanged.
/// Uses smooth low-frequency bow and harmonic variation instead of jagged high-frequency noise.
/// The sequence is a pure function of `seed` so a redraw never crawls.
public enum WhiteboardSketch {
    public static func stroke(_ points: [WhiteboardPoint], seed: UInt64, roughness: Double, weight: Double) -> [WhiteboardPoint] {
        guard points.count >= 2, roughness.isFinite, weight.isFinite, roughness > 0 else { return points }
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return points }
        let clampedRoughness = min(1.0, max(0.0, roughness))
        let weightScale = max(0.8, min(1.6, weight / 2.6))
        let amplitude = min(6.5, clampedRoughness * 3.4 * weightScale)
        guard amplitude > 0 else { return points }

        // Dense already-sampled outlines (ellipses, rounded rects, freehand curves) get a smooth
        // low-frequency arc-length harmonic wave rather than per-segment bowing.
        if points.count > 10 {
            return harmonicStroke(points, seed: seed, amplitude: min(3.8, amplitude * 0.72))
        }

        var totalLength = 0.0
        for index in 1..<points.count {
            let d = whiteboardDistance(points[index - 1], points[index])
            guard d.isFinite else { return points }
            totalLength += d
        }
        guard totalLength.isFinite else { return points }
        let maxSegments = Double(max(16, WhiteboardLimits.points - points.count - 4))
        let step = max(8.0, totalLength / maxSegments)
        guard step.isFinite, step > 0 else { return points }
        var samples: [WhiteboardPoint] = []
        let endpointDrift = min(1.6, clampedRoughness * 1.65)
        let closed = points.count >= 4 && whiteboardDistance(points[0], points[points.count - 1]) < 2.0

        for index in 1..<points.count {
            let a = points[index - 1]
            let b = points[index]
            let length = whiteboardDistance(a, b)
            guard length.isFinite, length > 0.001 else {
                if samples.isEmpty { samples.append(a) }
                continue
            }
            let dx = b.x - a.x
            let dy = b.y - a.y
            let normalX = -dy / length
            let normalY = dx / length

            // Gentle hand-drawn cubic bow proportional to segment length (capped so long lines stay tidy).
            let bowCap = min(amplitude * 1.45, length * 0.048 * clampedRoughness * weightScale)
            let bowMid = unit(seed, index * 37 + 3) * bowCap
            let bowSkew = unit(seed, index * 37 + 7) * bowCap * 0.42

            let startJitterX = (index == 1 ? 0.45 : 1.0) * unit(seed, (index - 1) * 23 + 11) * endpointDrift
            let startJitterY = (index == 1 ? 0.45 : 1.0) * unit(seed, (index - 1) * 23 + 17) * endpointDrift
            let endVertex = (closed && index == points.count - 1) ? 0 : index
            let endScale = (endVertex == 0) ? 0.65 : 1.0
            let endJitterX = endScale * unit(seed, endVertex * 23 + 11) * endpointDrift
            let endJitterY = endScale * unit(seed, endVertex * 23 + 17) * endpointDrift

            let p0 = samples.last ?? WhiteboardPoint(x: a.x + startJitterX, y: a.y + startJitterY)
            let p3 = WhiteboardPoint(x: b.x + endJitterX, y: b.y + endJitterY)
            let c1 = WhiteboardPoint(
                x: p0.x + (p3.x - p0.x) * 0.34 + normalX * (bowMid + bowSkew),
                y: p0.y + (p3.y - p0.y) * 0.34 + normalY * (bowMid + bowSkew))
            let c2 = WhiteboardPoint(
                x: p0.x + (p3.x - p0.x) * 0.68 + normalX * (bowMid - bowSkew),
                y: p0.y + (p3.y - p0.y) * 0.68 + normalY * (bowMid - bowSkew))

            let rawCount = (length / step).rounded(.up)
            guard rawCount.isFinite else { continue }
            let count = Int(min(Double(WhiteboardLimits.points), max(2.0, rawCount)))
            if samples.isEmpty { samples.append(p0) }
            for sample in 1...count {
                let t = Double(sample) / Double(count)
                let point = cubicBezier(p0, c1, c2, p3, t: t)
                samples.append(point)
                if samples.count >= WhiteboardLimits.points { return samples }
            }
        }
        return samples.isEmpty ? points : samples
    }

    private static func harmonicStroke(_ points: [WhiteboardPoint], seed: UInt64, amplitude: Double) -> [WhiteboardPoint] {
        let phase1 = unit(seed, 5) * .pi
        let phase2 = unit(seed, 13) * .pi
        let phase3 = unit(seed, 29) * .pi
        var arcLength = 0.0
        var totalLength = 0.0
        for index in 1..<points.count {
            totalLength += whiteboardDistance(points[index - 1], points[index])
        }
        guard totalLength > 0.001 else { return points }

        var output: [WhiteboardPoint] = []
        output.reserveCapacity(min(points.count, WhiteboardLimits.points))
        for index in 0..<points.count {
            if index > 0 {
                arcLength += whiteboardDistance(points[index - 1], points[index])
            }
            let prev = points[max(0, index - 1)]
            let next = points[min(points.count - 1, index + 1)]
            let dx = next.x - prev.x
            let dy = next.y - prev.y
            let span = hypot(dx, dy)
            let normalX = span > 0.0001 ? -dy / span : 0
            let normalY = span > 0.0001 ? dx / span : 0
            // Taper gently at the very start so hit-testing on points.first stays accurate.
            let progress = arcLength / totalLength
            let startTaper = min(1.0, progress * 8.0 + 0.18)
            let wave = 0.62 * sin(arcLength / 54.0 + phase1)
                + 0.28 * sin(arcLength / 29.0 + phase2)
                + 0.10 * cos(arcLength / 18.0 + phase3)
            let offset = amplitude * startTaper * wave
            output.append(WhiteboardPoint(x: points[index].x + normalX * offset,
                                          y: points[index].y + normalY * offset))
            if output.count >= WhiteboardLimits.points { break }
        }
        return output
    }

    private static func cubicBezier(_ p0: WhiteboardPoint, _ c1: WhiteboardPoint,
                                    _ c2: WhiteboardPoint, _ p3: WhiteboardPoint, t: Double) -> WhiteboardPoint {
        let u = 1.0 - t
        let uu = u * u
        let tt = t * t
        let uuu = uu * u
        let ttt = tt * t
        return WhiteboardPoint(
            x: uuu * p0.x + 3 * uu * t * c1.x + 3 * u * tt * c2.x + ttt * p3.x,
            y: uuu * p0.y + 3 * uu * t * c1.y + 3 * u * tt * c2.y + ttt * p3.y)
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

    static func unit(_ seed: UInt64, _ index: Int) -> Double {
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

/// Deterministic Excalidraw-style hand-drawn geometry helpers for Zeus's on-screen whiteboard.
/// Pure functions of geometry + seed so strokes stay fluid, expressive, and crawl-free.
public enum WhiteboardHandDrawn {
    private static let secondarySalt: UInt64 = 0x517C_C1B7_2722_0A95

    /// Smooths a coarse multi-point curve (such as an airfoil, streamline, or trajectory)
    /// using Catmull-Rom interpolation so curves look hand-inked instead of angular polygons.
    public static func smoothPolyline(_ points: [WhiteboardPoint], samplesPerSegment: Int = 6) -> [WhiteboardPoint] {
        guard points.count >= 3 else { return points }
        let closed = points.count >= 4 && whiteboardDistance(points[0], points[points.count - 1]) < 2.0
        let control = closed ? Array(points.dropLast()) : points
        guard control.count >= 3 else { return points }

        let segmentCount = closed ? control.count : (control.count - 1)
        let maxPerSegment = max(2, min(samplesPerSegment, max(2, (WhiteboardLimits.points - 2) / max(1, segmentCount))))
        var result: [WhiteboardPoint] = []
        result.reserveCapacity(min(WhiteboardLimits.points, segmentCount * maxPerSegment + 1))

        for seg in 0..<segmentCount {
            let p1 = control[seg]
            let p2 = control[(seg + 1) % control.count]
            let p0: WhiteboardPoint
            let p3: WhiteboardPoint
            if closed {
                p0 = control[(seg - 1 + control.count) % control.count]
                p3 = control[(seg + 2) % control.count]
            } else {
                p0 = seg > 0 ? control[seg - 1] : WhiteboardPoint(x: p1.x + (p1.x - p2.x), y: p1.y + (p1.y - p2.y))
                p3 = (seg + 2 < control.count) ? control[seg + 2] : WhiteboardPoint(x: p2.x + (p2.x - p1.x), y: p2.y + (p2.y - p1.y))
            }
            if seg == 0 { result.append(p1) }
            for step in 1...maxPerSegment {
                let t = Double(step) / Double(maxPerSegment)
                result.append(catmullRom(p0, p1, p2, p3, t: t))
                if result.count >= WhiteboardLimits.points { return result }
            }
        }
        return result
    }

    /// Hand-drawn ellipse/circle with gentle low-frequency radial imperfection and natural
    /// closure overshoot past 360 degrees (just like circling something by hand).
    public static func sketchyEllipse(in rect: WhiteboardRect, seed: UInt64, roughness: Double, samples: Int = 44) -> [WhiteboardPoint] {
        let clamped = min(1.0, max(0.0, roughness))
        guard clamped > 0.02 else { return WhiteboardSketch.ellipse(in: rect, samples: samples) }
        let cx = rect.midX
        let cy = rect.midY
        let rx = max(rect.width / 2, 0.5)
        let ry = max(rect.height / 2, 0.5)
        let count = max(18, samples)
        let startAngle = -.pi / 2 + WhiteboardSketch.unit(seed, 41) * 0.24 * clamped
        let overshoot = (0.15 + 0.14 * abs(WhiteboardSketch.unit(seed, 43))) * clamped
        let totalSweep = 2.0 * .pi + overshoot
        let radialAmp = min(0.055, 0.045 * clamped)
        let phase2 = WhiteboardSketch.unit(seed, 47) * .pi
        let phase3 = WhiteboardSketch.unit(seed, 53) * .pi
        let centerDriftX = WhiteboardSketch.unit(seed, 59) * min(2.0, rx * 0.03) * clamped
        let centerDriftY = WhiteboardSketch.unit(seed, 61) * min(2.0, ry * 0.03) * clamped

        var points: [WhiteboardPoint] = []
        points.reserveCapacity(count + 1)
        for step in 0...count {
            let frac = Double(step) / Double(count)
            let angle = startAngle + totalSweep * frac
            let wobble = 1.0
                + radialAmp * 0.65 * sin(2.0 * angle + phase2)
                + radialAmp * 0.35 * cos(3.0 * angle + phase3)
            // Slight outward flare at the closure tail so the overlap reads cleanly as hand-drawn ink.
            let tailBoost = frac > 0.88 ? (frac - 0.88) * 0.22 * clamped : 0.0
            let drift = frac
            points.append(WhiteboardPoint(
                x: cx + centerDriftX * drift + rx * (wobble + tailBoost) * cos(angle),
                y: cy + centerDriftY * drift + ry * (wobble + tailBoost) * sin(angle)))
        }
        return points
    }

    /// Secondary Excalidraw-style double-stroke pass: deterministic, slightly shifted contour
    /// that gives shapes and arrows tactile hand-sketched warmth without crawling across frames.
    public static func secondaryStroke(_ points: [WhiteboardPoint], seed: UInt64, roughness: Double, weight: Double) -> [WhiteboardPoint] {
        let clamped = min(1.0, max(0.0, roughness))
        guard points.count >= 2, clamped > 0.05 else { return [] }
        let salted = seed ^ secondarySalt
        let shift = min(2.4, max(0.8, clamped * max(1.3, weight * 0.52)))
        let offsetX = WhiteboardSketch.unit(salted, 71) * shift * 0.65
        let offsetY = WhiteboardSketch.unit(salted, 73) * shift * 0.65
        let shifted = points.map { WhiteboardPoint(x: $0.x + offsetX, y: $0.y + offsetY) }
        return WhiteboardSketch.stroke(shifted, seed: salted, roughness: clamped * 0.82, weight: max(1.0, weight * 0.72))
    }

    /// Hand-drawn open V-chevron arrowhead legs sweeping back from `tip`.
    /// Each leg is a smooth 3-point curve with subtle organic asymmetry when `roughness > 0`.
    /// Pass `shaftLength` when `before` is a short local tangent lookback point so wings keep full size.
    public static func openArrowhead(
        tip: WhiteboardPoint,
        before: WhiteboardPoint,
        width: Double,
        seed: UInt64,
        roughness: Double,
        shaftLength: Double? = nil
    ) -> (left: [WhiteboardPoint], right: [WhiteboardPoint]) {
        let dx = tip.x - before.x
        let dy = tip.y - before.y
        let dist = hypot(dx, dy)
        guard dist > 0.5 else { return ([], []) }

        let clamped = min(1.0, max(0.0, roughness))
        let baseAngle = atan2(dy, dx)
        let span = max(dist, shaftLength ?? dist)
        let wingLength = min(span * 0.72, min(24.0, max(11.0, width * 3.8)))
        let spread = 0.48
        let leftAngle = baseAngle + .pi - spread + WhiteboardSketch.unit(seed, 83) * 0.055 * clamped
        let rightAngle = baseAngle + .pi + spread + WhiteboardSketch.unit(seed, 89) * 0.055 * clamped
        let leftLen = wingLength * (1.0 + WhiteboardSketch.unit(seed, 97) * 0.08 * clamped)
        let rightLen = wingLength * (1.0 + WhiteboardSketch.unit(seed, 101) * 0.08 * clamped)

        let leftEnd = WhiteboardPoint(x: tip.x + leftLen * cos(leftAngle), y: tip.y + leftLen * sin(leftAngle))
        let rightEnd = WhiteboardPoint(x: tip.x + rightLen * cos(rightAngle), y: tip.y + rightLen * sin(rightAngle))

        let leftBow = WhiteboardSketch.unit(seed, 103) * 1.6 * clamped
        let rightBow = WhiteboardSketch.unit(seed, 107) * 1.6 * clamped
        let leftMid = bowedMidpoint(from: tip, to: leftEnd, bow: leftBow)
        let rightMid = bowedMidpoint(from: tip, to: rightEnd, bow: rightBow)
        return ([tip, leftMid, leftEnd], [tip, rightMid, rightEnd])
    }

    /// Clipped diagonal Excalidraw-style hachure shading lines inside a closed shape.
    public static func hachureLines(
        in rect: WhiteboardRect,
        kind: WhiteboardMarkKind,
        seed: UInt64,
        spacing: Double = 10.5,
        roughness: Double = 0.45
    ) -> [(WhiteboardPoint, WhiteboardPoint)] {
        guard rect.x.isFinite, rect.y.isFinite, rect.width.isFinite, rect.height.isFinite,
              spacing.isFinite, roughness.isFinite else { return [] }
        let inset = rect.insetBy(dx: 3.0, dy: 3.0)
        guard inset.width.isFinite, inset.height.isFinite, inset.width > 4, inset.height > 4 else { return [] }
        let clamped = min(1.0, max(0.0, roughness))
        let step = max(6.5, spacing)
        let angle = -41.0 * .pi / 180.0 + WhiteboardSketch.unit(seed, 113) * 0.07 * clamped
        let dirX = cos(angle)
        let dirY = sin(angle)
        let normX = -dirY
        let normY = dirX
        let cx = inset.midX
        let cy = inset.midY
        let diag = hypot(inset.width, inset.height) * 0.55
        let halfSpan = abs(normX) * (inset.width / 2) + abs(normY) * (inset.height / 2)
        guard cx.isFinite, cy.isFinite, diag.isFinite, halfSpan.isFinite, halfSpan > 0 else { return [] }
        let maxLines = 44
        let rawLines = (halfSpan * 2 / step).rounded(.down)
        guard rawLines.isFinite else { return [] }
        let count = Int(min(Double(maxLines), max(1.0, rawLines)))
        let effectiveStep = (halfSpan * 2) / Double(count + 1)

        var lines: [(WhiteboardPoint, WhiteboardPoint)] = []
        lines.reserveCapacity(count)
        for index in 1...count {
            let offset = -halfSpan + effectiveStep * Double(index)
            let px = cx + normX * offset
            let py = cy + normY * offset
            let rawStart = WhiteboardPoint(x: px - dirX * diag, y: py - dirY * diag)
            let rawEnd = WhiteboardPoint(x: px + dirX * diag, y: py + dirY * diag)
            guard let clipped = clipLine(from: rawStart, to: rawEnd, in: inset, kind: kind) else { continue }
            guard whiteboardDistance(clipped.0, clipped.1) >= 3.0 else { continue }
            let jx0 = WhiteboardSketch.unit(seed, 127 + index * 4) * 1.1 * clamped
            let jy0 = WhiteboardSketch.unit(seed, 128 + index * 4) * 1.1 * clamped
            let jx1 = WhiteboardSketch.unit(seed, 129 + index * 4) * 1.1 * clamped
            let jy1 = WhiteboardSketch.unit(seed, 130 + index * 4) * 1.1 * clamped
            lines.append((
                WhiteboardPoint(x: clipped.0.x + jx0, y: clipped.0.y + jy0),
                WhiteboardPoint(x: clipped.1.x + jx1, y: clipped.1.y + jy1)
            ))
        }
        return lines
    }

    /// Clean boundary anchor on a mark's silhouette facing `target` so connectors meet shape
    /// edges instead of stabbing through shape interiors.
    public static func edgePoint(of rect: WhiteboardRect, kind: WhiteboardMarkKind, toward target: WhiteboardPoint, padding: Double = 4.0) -> WhiteboardPoint {
        let cx = rect.midX
        let cy = rect.midY
        let dx = target.x - cx
        let dy = target.y - cy
        let dist = hypot(dx, dy)
        guard dist > 0.5, rect.width > 1, rect.height > 1 else {
            return WhiteboardPoint(x: cx, y: cy)
        }
        let rx = rect.width / 2
        let ry = rect.height / 2
        let t: Double
        switch kind {
        case .ellipse, .ring, .point:
            let denom = hypot(dx / max(rx, 0.5), dy / max(ry, 0.5))
            t = denom > 0.0001 ? 1.0 / denom : 0
        case .diamond:
            let denom = abs(dx) / max(rx, 0.5) + abs(dy) / max(ry, 0.5)
            t = denom > 0.0001 ? 1.0 / denom : 0
        default:
            let tx = abs(dx) > 0.0001 ? rx / abs(dx) : Double.greatestFiniteMagnitude
            let ty = abs(dy) > 0.0001 ? ry / abs(dy) : Double.greatestFiniteMagnitude
            t = min(tx, ty)
        }
        let edgeDist = min(dist * 0.92, t * dist + padding)
        let ux = dx / dist
        let uy = dy / dist
        return WhiteboardPoint(x: cx + ux * edgeDist, y: cy + uy * edgeDist)
    }

    // MARK: - Internal Math

    private static func catmullRom(_ p0: WhiteboardPoint, _ p1: WhiteboardPoint,
                                   _ p2: WhiteboardPoint, _ p3: WhiteboardPoint, t: Double) -> WhiteboardPoint {
        let t2 = t * t
        let t3 = t2 * t
        let x = 0.5 * ((2 * p1.x)
                       + (-p0.x + p2.x) * t
                       + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2
                       + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
        let y = 0.5 * ((2 * p1.y)
                       + (-p0.y + p2.y) * t
                       + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2
                       + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
        return WhiteboardPoint(x: x, y: y)
    }

    private static func bowedMidpoint(from a: WhiteboardPoint, to b: WhiteboardPoint, bow: Double) -> WhiteboardPoint {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 0.001 else { return a }
        let nx = -dy / len
        let ny = dx / len
        return WhiteboardPoint(x: (a.x + b.x) * 0.5 + nx * bow, y: (a.y + b.y) * 0.5 + ny * bow)
    }

    private static func clipLine(from a: WhiteboardPoint, to b: WhiteboardPoint,
                                 in rect: WhiteboardRect, kind: WhiteboardMarkKind) -> (WhiteboardPoint, WhiteboardPoint)? {
        switch kind {
        case .ellipse, .ring:
            let rx = max(rect.width / 2, 0.5)
            let ry = max(rect.height / 2, 0.5)
            let ax = (a.x - rect.midX) / rx
            let ay = (a.y - rect.midY) / ry
            let dx = (b.x - a.x) / rx
            let dy = (b.y - a.y) / ry
            let qa = dx * dx + dy * dy
            guard qa > 0.000_001 else { return nil }
            let qb = 2 * (ax * dx + ay * dy)
            let qc = ax * ax + ay * ay - 1.0
            let disc = qb * qb - 4 * qa * qc
            guard disc > 0 else { return nil }
            let root = sqrt(disc)
            let t0 = max(0.0, min(1.0, (-qb - root) / (2 * qa)))
            let t1 = max(0.0, min(1.0, (-qb + root) / (2 * qa)))
            guard t1 > t0 else { return nil }
            return (
                WhiteboardPoint(x: a.x + (b.x - a.x) * t0, y: a.y + (b.y - a.y) * t0),
                WhiteboardPoint(x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1)
            )
        case .diamond:
            let rx = max(rect.width / 2, 0.5)
            let ry = max(rect.height / 2, 0.5)
            let cx = rect.midX
            let cy = rect.midY
            // Clip against the 4 half-planes |x - cx|/rx + |y - cy|/ry <= 1.
            let planes: [(Double, Double)] = [(1 / rx, 1 / ry), (1 / rx, -1 / ry), (-1 / rx, 1 / ry), (-1 / rx, -1 / ry)]
            var tMin = 0.0
            var tMax = 1.0
            let dx = b.x - a.x
            let dy = b.y - a.y
            for (nx, ny) in planes {
                let p = nx * dx + ny * dy
                let q = 1.0 - (nx * (a.x - cx) + ny * (a.y - cy))
                if abs(p) < 1e-9 {
                    if q < 0 { return nil }
                } else {
                    let t = q / p
                    if p < 0 {
                        if t > tMax { return nil }
                        if t > tMin { tMin = t }
                    } else {
                        if t < tMin { return nil }
                        if t < tMax { tMax = t }
                    }
                }
            }
            guard tMax > tMin else { return nil }
            return (
                WhiteboardPoint(x: a.x + dx * tMin, y: a.y + dy * tMin),
                WhiteboardPoint(x: a.x + dx * tMax, y: a.y + dy * tMax)
            )
        default:
            // Liang-Barsky clip against axis-aligned rectangle.
            var t0 = 0.0
            var t1 = 1.0
            let dx = b.x - a.x
            let dy = b.y - a.y
            let checks: [(Double, Double)] = [
                (-dx, a.x - rect.x),
                (dx, rect.maxX - a.x),
                (-dy, a.y - rect.y),
                (dy, rect.maxY - a.y),
            ]
            for (p, q) in checks {
                if abs(p) < 1e-9 {
                    if q < 0 { return nil }
                } else {
                    let r = q / p
                    if p < 0 {
                        if r > t1 { return nil }
                        if r > t0 { t0 = r }
                    } else {
                        if r < t0 { return nil }
                        if r < t1 { t1 = r }
                    }
                }
            }
            guard t1 > t0 else { return nil }
            return (
                WhiteboardPoint(x: a.x + dx * t0, y: a.y + dy * t0),
                WhiteboardPoint(x: a.x + dx * t1, y: a.y + dy * t1)
            )
        }
    }
}

