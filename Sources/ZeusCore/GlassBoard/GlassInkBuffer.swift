import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A clear raster of the glass. It starts fully transparent and refuses a paper fill.
public struct GlassInkBuffer: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public private(set) var pixels: [UInt8]
    public private(set) var rejectedFills = 0

    public init(width: Int, height: Int) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.pixels = Array(repeating: 0, count: self.width * self.height * 4)
    }

    public func alpha(x: Int, y: Int) -> UInt8 {
        guard x >= 0, y >= 0, x < width, y < height else { return 0 }
        return pixels[(y * width + x) * 4 + 3]
    }

    public var maxAlpha: UInt8 {
        var best: UInt8 = 0
        var index = 3
        while index < pixels.count {
            best = max(best, pixels[index])
            index += 4
        }
        return best
    }

    public var paintedCount: Int {
        var count = 0
        var index = 3
        while index < pixels.count {
            if pixels[index] > 0 { count += 1 }
            index += 4
        }
        return count
    }

    public var maxFillOpacity: Double { Double(maxAlpha) / 255 }

    public func clearRun(on row: Int, minimum: Int) -> Bool {
        guard row >= 0, row < height, minimum > 0 else { return false }
        var run = 0
        for x in 0..<width {
            if alpha(x: x, y: row) == 0 {
                run += 1
                if run >= minimum { return true }
            } else {
                run = 0
            }
        }
        return false
    }

    /// A full-canvas wash is counted and dropped. The buffer stays as it was.
    public mutating func rejectPaperFill() {
        rejectedFills += 1
    }

    public mutating func render(_ marks: [GlassInkMark], reducedMotion: Bool) {
        pixels = Array(repeating: 0, count: width * height * 4)
        for mark in marks where mark.role == .drawn {
            paint(mark, reducedMotion: reducedMotion)
        }
    }

    private mutating func paint(_ mark: GlassInkMark, reducedMotion: Bool) {
        let rgb = GlassInkBuffer.rgb(mark.style.color)
        switch mark.kind {
        case .sticky:
            fill(mark.bounds, rgb: (244, 226, 168), alpha: UInt8((GlassInkLimits.stickyWashOpacity * 255).rounded()))
        case .text:
            strokeRect(mark.bounds, weight: max(1, mark.style.weight), rgb: rgb, alpha: 230, dash: mark.style.dash, reducedMotion: reducedMotion)
        case .rectangle:
            strokeRect(mark.bounds, weight: mark.style.weight, rgb: rgb, alpha: 230, dash: mark.style.dash, reducedMotion: reducedMotion)
        case .diamond:
            let box = mark.bounds
            let top = GlassPoint(x: box.x + box.width / 2, y: box.y)
            let right = GlassPoint(x: box.maxX, y: box.y + box.height / 2)
            let bottom = GlassPoint(x: box.x + box.width / 2, y: box.maxY)
            let left = GlassPoint(x: box.x, y: box.y + box.height / 2)
            stroke([top, right, bottom, left, top], weight: mark.style.weight, rgb: rgb, alpha: 230, dash: mark.style.dash, reducedMotion: reducedMotion)
        case .ellipse:
            strokeEllipse(mark.bounds, weight: mark.style.weight, rgb: rgb, alpha: 230, dash: mark.style.dash)
        case .triangle:
            guard mark.points.count >= 3 else { return }
            stroke([mark.points[0], mark.points[1], mark.points[2], mark.points[0]], weight: mark.style.weight, rgb: rgb, alpha: 230, dash: mark.style.dash, reducedMotion: reducedMotion)
        case .arrow:
            guard mark.points.count >= 2 else { return }
            let start = mark.points[0]
            let end = mark.points[mark.points.count - 1]
            stroke([start, end], weight: mark.style.weight, rgb: rgb, alpha: 230, dash: mark.style.dash, reducedMotion: reducedMotion)
            paintArrowHead(from: start, to: end, rgb: rgb)
        case .line, .ink:
            stroke(mark.points, weight: mark.style.weight, rgb: rgb, alpha: 230, dash: mark.style.dash, reducedMotion: reducedMotion)
        case .select, .eraser:
            break
        }
    }

    private mutating func paintArrowHead(from start: GlassPoint, to end: GlassPoint, rgb: (UInt8, UInt8, UInt8)) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 1 else { return }
        let ux = dx / length
        let uy = dy / length
        let px = -uy
        let py = ux
        let back = 8.0
        let spread = 6.0
        let left = GlassPoint(x: end.x - ux * back + px * spread, y: end.y - uy * back + py * spread)
        let right = GlassPoint(x: end.x - ux * back - px * spread, y: end.y - uy * back - py * spread)
        stroke([left, end], weight: 2, rgb: rgb, alpha: 230, dash: .solid, reducedMotion: true)
        stroke([right, end], weight: 2, rgb: rgb, alpha: 230, dash: .solid, reducedMotion: true)
    }

    private mutating func stroke(_ points: [GlassPoint], weight: Double, rgb: (UInt8, UInt8, UInt8), alpha: UInt8, dash: GlassDash, reducedMotion: Bool) {
        guard points.count >= 2 else { return }
        for index in points.indices.dropLast() {
            stroke(from: points[index], to: points[index + 1], weight: weight, rgb: rgb, alpha: alpha, dash: dash, reducedMotion: reducedMotion)
        }
    }

    private mutating func stroke(from start: GlassPoint, to end: GlassPoint, weight: Double, rgb: (UInt8, UInt8, UInt8), alpha: UInt8, dash: GlassDash, reducedMotion: Bool) {
        let distance = max(1, start.distance(to: end))
        let steps = max(1, Int(distance.rounded()))
        let gap = GlassInkLimits.dottedGap(weight: weight)
        let on: Double
        let off: Double
        switch dash {
        case .solid:
            on = distance + 1
            off = 0
        case .dashed:
            on = max(8, gap)
            off = gap
        case .dotted:
            on = 2
            off = gap
        }
        let period = on + off
        var traveled = 0.0
        var previous = start
        for step in 0...steps {
            let t = Double(step) / Double(steps)
            let point = GlassSketch.point(from: start, to: end, t: t, reducedMotion: reducedMotion)
            traveled += previous.distance(to: point)
            previous = point
            if dash != .solid {
                let phase = traveled.truncatingRemainder(dividingBy: period)
                if phase > on { continue }
            }
            stamp(point, radius: max(0.5, weight / 2), rgb: rgb, alpha: alpha)
        }
    }

    private mutating func strokeRect(_ rect: GlassRect, weight: Double, rgb: (UInt8, UInt8, UInt8), alpha: UInt8, dash: GlassDash, reducedMotion: Bool) {
        let a = GlassPoint(x: rect.minX, y: rect.minY)
        let b = GlassPoint(x: rect.maxX, y: rect.minY)
        let c = GlassPoint(x: rect.maxX, y: rect.maxY)
        let d = GlassPoint(x: rect.minX, y: rect.maxY)
        stroke([a, b, c, d, a], weight: weight, rgb: rgb, alpha: alpha, dash: dash, reducedMotion: reducedMotion)
    }

    private mutating func strokeEllipse(_ rect: GlassRect, weight: Double, rgb: (UInt8, UInt8, UInt8), alpha: UInt8, dash: GlassDash) {
        let cx = rect.x + rect.width / 2
        let cy = rect.y + rect.height / 2
        let rx = rect.width / 2
        let ry = rect.height / 2
        guard rx > 0, ry > 0 else { return }
        let steps = max(24, Int((rx + ry).rounded()))
        var points: [GlassPoint] = []
        for step in 0...steps {
            let angle = Double(step) / Double(steps) * 2 * Double.pi
            points.append(GlassPoint(x: cx + rx * cos(angle), y: cy + ry * sin(angle)))
        }
        stroke(points, weight: weight, rgb: rgb, alpha: alpha, dash: dash, reducedMotion: true)
    }

    private mutating func fill(_ rect: GlassRect, rgb: (UInt8, UInt8, UInt8), alpha: UInt8) {
        let x0 = max(0, Int(rect.minX.rounded(.down)))
        let y0 = max(0, Int(rect.minY.rounded(.down)))
        let x1 = min(width - 1, Int(rect.maxX.rounded(.up)))
        let y1 = min(height - 1, Int(rect.maxY.rounded(.up)))
        guard x1 >= x0, y1 >= y0 else { return }
        for y in y0...y1 {
            for x in x0...x1 {
                blend(x: x, y: y, rgb: rgb, alpha: alpha)
            }
        }
    }

    private mutating func stamp(_ point: GlassPoint, radius: Double, rgb: (UInt8, UInt8, UInt8), alpha: UInt8) {
        let x0 = Int((point.x - radius).rounded(.down))
        let y0 = Int((point.y - radius).rounded(.down))
        let x1 = Int((point.x + radius).rounded(.up))
        let y1 = Int((point.y + radius).rounded(.up))
        for y in y0...y1 {
            for x in x0...x1 {
                let dx = Double(x) - point.x
                let dy = Double(y) - point.y
                if dx * dx + dy * dy <= (radius + 0.5) * (radius + 0.5) {
                    blend(x: x, y: y, rgb: rgb, alpha: alpha)
                }
            }
        }
    }

    private mutating func blend(x: Int, y: Int, rgb: (UInt8, UInt8, UInt8), alpha: UInt8) {
        guard x >= 0, y >= 0, x < width, y < height, alpha > 0 else { return }
        let index = (y * width + x) * 4
        pixels[index] = rgb.0
        pixels[index + 1] = rgb.1
        pixels[index + 2] = rgb.2
        pixels[index + 3] = max(pixels[index + 3], alpha)
    }

    private static func rgb(_ hex: String) -> (UInt8, UInt8, UInt8) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = Int(hex.dropFirst(), radix: 16) else {
            return (28, 28, 30)
        }
        return (UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF))
    }
}
