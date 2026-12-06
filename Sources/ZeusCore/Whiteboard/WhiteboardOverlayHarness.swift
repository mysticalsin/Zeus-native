import Foundation

/// A stand-in for the transparent overlay. Pixels start clear. Tool ink is stamped on top.
/// This is not the overlay host: it does not open a window or take a screenshot.
public struct WhiteboardOverlayHarness: Sendable {
    public static let maxEdge = 512
    public let backdrop = WhiteboardOverlaySurface.backdrop

    public init() {}

    public func render(_ session: WhiteboardToolSession, width: Int, height: Int) -> WhiteboardOverlayFrame {
        render(session.renderCommands(), width: width, height: height)
    }

    public func render(_ commands: [WhiteboardDrawCommand], width: Int, height: Int) -> WhiteboardOverlayFrame {
        guard width > 0, height > 0, width <= Self.maxEdge, height <= Self.maxEdge else {
            return WhiteboardOverlayFrame(width: 0, height: 0, bytes: [], paperFillsDropped: 0)
        }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var dropped = 0
        for command in commands {
            switch command {
            case .clearBackdrop:
                continue
            case .fill(let points, let color, let alpha):
                if WhiteboardToolRender.isOpaquePaper(command, width: Double(width), height: Double(height)) {
                    dropped += 1
                    continue
                }
                fill(points, color: color, alpha: alpha, bytes: &bytes, width: width, height: height)
            case .stroke(let points, let style, let closed):
                stamp(points, style: style, closed: closed, bytes: &bytes, width: width, height: height)
            case .text(let string, let origin, let color, let size):
                glyph(string, at: origin, color: color, size: size, bytes: &bytes, width: width, height: height)
            }
        }
        return WhiteboardOverlayFrame(width: width, height: height, bytes: bytes, paperFillsDropped: dropped)
    }

    private func stamp(
        _ points: [InkToolPoint],
        style: InkToolStyle,
        closed: Bool,
        bytes: inout [UInt8],
        width: Int,
        height: Int
    ) {
        let samples = samples(points, closed: closed, dash: style.dash, weight: style.weight)
        let radius = style.weight / 2
        for sample in samples {
            disk(sample, radius: radius, color: style.color, alpha: 1, bytes: &bytes, width: width, height: height)
        }
    }

    private func samples(_ points: [InkToolPoint], closed: Bool, dash: InkToolDash, weight: Double) -> [InkToolPoint] {
        let finite = points.filter(\.isFinite)
        guard let first = finite.first else { return [] }
        if finite.count == 1 { return [first] }
        var path = finite
        if closed { path.append(first) }
        let intervals = dash.intervals(weight: weight)
        let cycle = intervals.reduce(0, +)
        var emitted: [InkToolPoint] = []
        var travelled = 0.0
        for index in 1..<path.count {
            let start = path[index - 1]
            let end = path[index]
            let length = start.distance(to: end)
            guard length > 0 else { continue }
            var step = 0.0
            while step <= length {
                if dashOn(travelled + step, intervals: intervals, cycle: cycle) {
                    let t = step / length
                    emitted.append(InkToolPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
                }
                step += 0.5
            }
            travelled += length
        }
        return emitted
    }

    private func dashOn(_ distance: Double, intervals: [Double], cycle: Double) -> Bool {
        guard cycle > 0, !intervals.isEmpty else { return true }
        var position = distance.truncatingRemainder(dividingBy: cycle)
        if position < 0 { position += cycle }
        var on = true
        for length in intervals {
            if position < length { return on }
            position -= length
            on.toggle()
        }
        return on
    }

    private func fill(
        _ points: [InkToolPoint],
        color: InkToolColor,
        alpha: Double,
        bytes: inout [UInt8],
        width: Int,
        height: Int
    ) {
        guard alpha.isFinite, alpha > 0, points.count >= 3 else { return }
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
        let left = max(0, Int(minX.rounded(.down)))
        let right = min(width - 1, Int(maxX.rounded(.up)))
        let top = max(0, Int(minY.rounded(.down)))
        let bottom = min(height - 1, Int(maxY.rounded(.up)))
        guard left <= right, top <= bottom else { return }
        for y in top...bottom {
            for x in left...right {
                let point = InkToolPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
                if contains(point, polygon: points) {
                    blend(x: x, y: y, color: color, alpha: alpha, bytes: &bytes, width: width)
                }
            }
        }
    }

    private func contains(_ point: InkToolPoint, polygon: [InkToolPoint]) -> Bool {
        var inside = false
        var previous = polygon.count - 1
        for index in polygon.indices {
            let current = polygon[index]
            let earlier = polygon[previous]
            let crosses = (current.y > point.y) != (earlier.y > point.y)
            if crosses {
                let span = earlier.y - current.y
                if span != 0 {
                    let x = (earlier.x - current.x) * (point.y - current.y) / span + current.x
                    if point.x < x { inside.toggle() }
                }
            }
            previous = index
        }
        return inside
    }

    private func disk(
        _ center: InkToolPoint,
        radius: Double,
        color: InkToolColor,
        alpha: Double,
        bytes: inout [UInt8],
        width: Int,
        height: Int
    ) {
        let reach = radius + 0.5
        let left = max(0, Int((center.x - reach).rounded(.down)))
        let right = min(width - 1, Int((center.x + reach).rounded(.up)))
        let top = max(0, Int((center.y - reach).rounded(.down)))
        let bottom = min(height - 1, Int((center.y + reach).rounded(.up)))
        guard left <= right, top <= bottom else { return }
        let limit = reach * reach
        for y in top...bottom {
            for x in left...right {
                let dx = Double(x) + 0.5 - center.x
                let dy = Double(y) + 0.5 - center.y
                if dx * dx + dy * dy <= limit {
                    blend(x: x, y: y, color: color, alpha: alpha, bytes: &bytes, width: width)
                }
            }
        }
    }

    private func glyph(
        _ string: String,
        at origin: InkToolPoint,
        color: InkToolColor,
        size: Double,
        bytes: inout [UInt8],
        width: Int,
        height: Int
    ) {
        let scale = max(1, min(4, Int((size / Double(InkToolGlyphs.height)).rounded())))
        var column = 0
        for character in string {
            let rows = InkToolGlyphs.rows(for: character)
            for (rowIndex, row) in rows.enumerated() {
                for bit in 0..<InkToolGlyphs.width {
                    let mask = UInt8(1 << (InkToolGlyphs.width - 1 - bit))
                    guard row & mask != 0 else { continue }
                    let originX = Int(origin.x.rounded()) + (column + bit) * scale
                    let originY = Int(origin.y.rounded()) + rowIndex * scale
                    for dy in 0..<scale {
                        for dx in 0..<scale {
                            blend(x: originX + dx, y: originY + dy, color: color, alpha: 1, bytes: &bytes, width: width, height: height)
                        }
                    }
                }
            }
            column += InkToolGlyphs.advance
        }
    }

    private func blend(
        x: Int,
        y: Int,
        color: InkToolColor,
        alpha: Double,
        bytes: inout [UInt8],
        width: Int,
        height: Int = .max
    ) {
        guard x >= 0, y >= 0, x < width, height == .max || y < height else { return }
        let rowLimit = bytes.count / (width * 4)
        guard y < rowLimit else { return }
        let index = (y * width + x) * 4
        let sourceAlpha = min(max(alpha, 0), 1)
        let destinationAlpha = Double(bytes[index + 3]) / 255
        let outAlpha = sourceAlpha + destinationAlpha * (1 - sourceAlpha)
        guard outAlpha > 0 else { return }
        let source = [color.red, color.green, color.blue]
        for channel in 0..<3 {
            let destination = Double(bytes[index + channel]) / 255
            let out = (source[channel] * sourceAlpha + destination * destinationAlpha * (1 - sourceAlpha)) / outAlpha
            bytes[index + channel] = UInt8((min(max(out, 0), 1) * 255).rounded())
        }
        bytes[index + 3] = UInt8((outAlpha * 255).rounded())
    }
}

public struct WhiteboardOverlayFrame: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let bytes: [UInt8]
    public let paperFillsDropped: Int

    public func alpha(x: Int, y: Int) -> UInt8 {
        guard x >= 0, y >= 0, x < width, y < height else { return 0 }
        return bytes[(y * width + x) * 4 + 3]
    }

    public func channels(x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        guard x >= 0, y >= 0, x < width, y < height else { return (0, 0, 0, 0) }
        let index = (y * width + x) * 4
        return (bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3])
    }

    public var clearPixels: Int {
        var count = 0
        var index = 3
        while index < bytes.count {
            if bytes[index] == 0 { count += 1 }
            index += 4
        }
        return count
    }

    public var inkPixels: Int {
        width * height - clearPixels
    }
}

enum InkToolGlyphs {
    static let width = 5
    static let height = 7
    static let advance = 6

    static func rows(for character: Character) -> [UInt8] {
        switch character {
        case "H": return [0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001, 0b10001]
        case "i": return [0b00100, 0b00000, 0b01100, 0b00100, 0b00100, 0b00100, 0b01110]
        case "N": return [0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001]
        case "o": return [0b00000, 0b01110, 0b10001, 0b10001, 0b10001, 0b01110, 0b00000]
        case "t": return [0b00100, 0b01110, 0b00100, 0b00100, 0b00100, 0b00110, 0b00000]
        case "e": return [0b00000, 0b01110, 0b10001, 0b11111, 0b10000, 0b01110, 0b00000]
        case " ": return [0, 0, 0, 0, 0, 0, 0]
        default: return [0b11111, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11111]
        }
    }
}
