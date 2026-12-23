import Foundation

// The compositions, geometry, text wrapping and plot scales that `BoardCompiler` places with.
// Everything is in sheet points (1200 x 750) and is a pure function of its input.

// MARK: - Plot scale

/// A plot axis: its domain and round ticks. The compiler writes the tick words with this, and the
/// renderer must map samples with it too: the ink's frame is exactly the plot area, so `lower` sits on
/// its left or bottom edge and `upper` on its right or top edge.
public struct BoardPlotScale: Equatable, Sendable {
    public var lower: Double
    public var upper: Double
    /// At 1, 2 or 5 times a power of ten, inside `lower...upper`.
    public var ticks: [Double]

    /// Where `value` sits, 0 at `lower` and 1 at `upper`.
    public func fraction(_ value: Double) -> Double {
        upper > lower ? (value - lower) / (upper - lower) : 0
    }

    public static func x(_ spec: PlotSpec) -> BoardPlotScale {
        let values: [Double] = samples(spec).map(\.x)
        guard var low = values.min(), var high = values.max() else { return scale(0, 1) }
        if spec.kind == .bar {
            // Half a bar of room at each end, so the outer bars are not cut.
            let distinct: [Double] = Array(Set(values)).sorted()
            var gap: Double = 1
            if distinct.count > 1 { gap = zip(distinct, distinct.dropFirst()).map { $1 - $0 }.min() ?? 1 }
            low -= gap / 2
            high += gap / 2
        }
        // The x domain is the data itself; only the ticks are rounded.
        if high - low <= flatness(low, high) { return scale(low, high) }
        let step = niceStep(high - low)
        return BoardPlotScale(lower: low, upper: high, ticks: ticks(from: low, to: high, step: step))
    }

    public static func y(_ spec: PlotSpec) -> BoardPlotScale {
        let values: [Double] = samples(spec).map(\.y)
        guard var low = values.min(), var high = values.max() else { return scale(0, 1) }
        // Bars start at zero; a line does when zero is near enough to show honestly.
        if spec.kind == .bar {
            low = min(low, 0)
            high = max(high, 0)
        } else if low > 0, low < high * 0.5 {
            low = 0
        }
        return scale(low, high)
    }

    private static func samples(_ spec: PlotSpec) -> [PlotSample] {
        let all: [PlotSample] = spec.series.prefix(ShowLimits.plotSeries).flatMap { $0.samples.prefix(ShowLimits.plotSamples) }
        return all.filter { $0.x.isFinite && $0.y.isFinite && abs($0.x) <= ShowLimits.magnitude && abs($0.y) <= ShowLimits.magnitude }
    }

    private static func flatness(_ low: Double, _ high: Double) -> Double {
        max(abs(low), abs(high), 1) * 1e-9
    }

    /// A domain widened outwards to whole ticks.
    private static func scale(_ low: Double, _ high: Double) -> BoardPlotScale {
        var low = low
        var high = high
        if high - low <= flatness(low, high) {
            let pad: Double = max(abs(low) * 0.5, 1)
            low -= pad
            high += pad
        }
        let step = niceStep(high - low)
        let lower: Double = (low / step + 1e-9).rounded(.down) * step
        let upper: Double = (high / step - 1e-9).rounded(.up) * step
        return BoardPlotScale(lower: lower, upper: upper, ticks: ticks(from: lower, to: upper, step: step))
    }

    private static func niceStep(_ span: Double) -> Double {
        let raw: Double = span / 5
        let magnitude: Double = pow(10, log10(raw).rounded(.down))
        let lead: Double = raw / magnitude
        let nice: Double = lead <= 1 ? 1 : lead <= 2 ? 2 : lead <= 5 ? 5 : 10
        return nice * magnitude
    }

    private static func ticks(from low: Double, to high: Double, step: Double) -> [Double] {
        let first: Double = (low / step - 1e-6).rounded(.up)
        var result: [Double] = []
        for index in 0..<12 {
            let value: Double = (first + Double(index)) * step
            if value > high + step * 1e-6 { break }
            result.append(value == 0 ? 0 : value)
        }
        return result
    }
}

// MARK: - Slots

/// A designed place for one item.
struct BoardSlot {
    /// Where the ink goes.
    var ink: BoardRect
    /// Room kept free below (or for layers, beside) the ink so its words stay adjacent.
    var below: Double = 58
    var right: Double = 0
    /// Which side of a forces composition this slot is on.
    var side: BoardDirection?

    init(_ x: Double, _ y: Double, _ width: Double, _ height: Double, below: Double = 58,
         right: Double = 0, side: BoardDirection? = nil) {
        ink = BoardRect(x: x, y: y, width: width, height: height)
        self.below = below
        self.right = right
        self.side = side
    }

    var cell: BoardRect {
        BoardRect(x: ink.minX, y: ink.minY, width: ink.width + right, height: ink.height + below)
    }
}

/// The ten compositions. Slots are in the order items should take them: the focal one first.
enum BoardLayouts {
    /// Items and words live here: inside the margins, under the title block, above the provenance strip.
    static let content = BoardRect(x: 48, y: 176, width: 1104, height: 498)

    static func slots(_ layout: BoardLayout) -> [BoardSlot] {
        switch layout {
        case .hero:
            // One large subject on the left, a staggered column of details on the right.
            return [BoardSlot(72, 196, 500, 380), BoardSlot(712, 196, 184, 120), BoardSlot(948, 372, 184, 112),
                    BoardSlot(712, 448, 184, 116), BoardSlot(948, 540, 184, 76)]
        case .forces:
            // The body in the middle with room for arrows on all four sides.
            return [BoardSlot(480, 350, 240, 110),
                    BoardSlot(522, 180, 156, 72, side: .up), BoardSlot(522, 548, 156, 68, side: .down),
                    BoardSlot(96, 346, 180, 118, side: .left), BoardSlot(924, 346, 180, 118, side: .right),
                    BoardSlot(96, 184, 180, 100), BoardSlot(924, 184, 180, 100),
                    BoardSlot(96, 510, 180, 100), BoardSlot(924, 510, 180, 100)]
        case .cutaway:
            // A big cross section in the middle, callouts down both sides.
            return [BoardSlot(384, 196, 420, 380), BoardSlot(72, 200, 176, 112), BoardSlot(952, 244, 176, 112),
                    BoardSlot(72, 450, 176, 112), BoardSlot(952, 464, 176, 112)]
        case .flow:
            // Left to right on a stepped line, then back along a second row.
            return [BoardSlot(72, 214, 220, 170), BoardSlot(384, 252, 172, 124), BoardSlot(648, 214, 172, 124),
                    BoardSlot(912, 256, 204, 130), BoardSlot(912, 486, 204, 116), BoardSlot(648, 500, 172, 112),
                    BoardSlot(384, 476, 172, 112), BoardSlot(72, 494, 204, 116)]
        case .cycle:
            // Clockwise: top, right, bottom, left, then the corners and the hub.
            return [BoardSlot(498, 180, 204, 112), BoardSlot(880, 346, 184, 108), BoardSlot(516, 512, 168, 100),
                    BoardSlot(136, 346, 184, 108), BoardSlot(880, 184, 184, 100), BoardSlot(880, 512, 184, 100),
                    BoardSlot(136, 512, 184, 100), BoardSlot(136, 184, 184, 100), BoardSlot(516, 352, 168, 92)]
        case .timeline:
            // Zigzag along the time axis; the first moment is the largest.
            return [BoardSlot(72, 200, 176, 156), BoardSlot(262, 414, 168, 130), BoardSlot(444, 212, 168, 130),
                    BoardSlot(626, 414, 168, 130), BoardSlot(808, 212, 168, 130), BoardSlot(976, 414, 168, 130)]
        case .compare:
            // Two columns with a clear gutter, details under each.
            return [BoardSlot(96, 196, 400, 204), BoardSlot(704, 200, 400, 200), BoardSlot(72, 532, 188, 84),
                    BoardSlot(704, 532, 188, 84), BoardSlot(336, 532, 188, 84), BoardSlot(944, 532, 188, 84)]
        case .plot:
            // A wide plot with its numbers in a side column.
            return [BoardSlot(156, 206, 660, 350, below: 84), BoardSlot(904, 196, 220, 120),
                    BoardSlot(904, 374, 220, 120), BoardSlot(904, 540, 220, 76)]
        case .layers:
            // A stack, top to bottom, with words to the right of each layer.
            return [BoardSlot(96, 184, 560, 88, below: 0, right: 280), BoardSlot(128, 304, 528, 76, below: 0, right: 280),
                    BoardSlot(128, 412, 528, 76, below: 0, right: 280), BoardSlot(128, 520, 528, 76, below: 0, right: 280),
                    BoardSlot(960, 200, 168, 110), BoardSlot(960, 420, 168, 110)]
        case .rays:
            // Source top left, down through a medium to the observer bottom right.
            return [BoardSlot(72, 184, 216, 156), BoardSlot(444, 292, 196, 134), BoardSlot(808, 188, 204, 140),
                    BoardSlot(888, 462, 216, 142), BoardSlot(444, 508, 188, 104), BoardSlot(96, 462, 188, 126)]
        }
    }
}

// MARK: - The stage: one large subject that stays, with what supports it around it

/// Used when a script opens with a subject (hero, forces, cutaway, cycle or rays): the subject takes the
/// middle for the whole show, inputs stand on its left and results on its right, so it reads left to right.
struct BoardStage {
    var subject: BoardSlot
    var left: [BoardSlot]
    var right: [BoardSlot]

    static let layouts: Set<BoardLayout> = [.hero, .forces, .cutaway, .cycle]

    init(_ layout: BoardLayout, plot: Bool) {
        // Each opening layout keeps its own rhythm; the reading order is the same.
        let shape: (BoardRect, [Double]) = switch layout {
        case .forces: (BoardRect(x: 286, y: 206, width: 628, height: 400), [186, 354, 518])
        case .cutaway: (BoardRect(x: 282, y: 200, width: 636, height: 410), [186, 354, 518])
        case .cycle: (BoardRect(x: 292, y: 212, width: 616, height: 392), [186, 354, 518])
        default: (BoardRect(x: 284, y: 204, width: 632, height: 404), [186, 354, 518])
        }
        let area = shape.0
        subject = plot ? BoardSlot(420, 262, 460, 290, below: 84)
            : BoardSlot(area.minX, area.minY, area.width, area.height)
        let rows = shape.1
        // Top, then bottom, then between: two on a side leave room for their words.
        let order = [rows[0], rows[2], rows[1]]
        left = order.map { BoardSlot(48, $0, 200, 140, below: 16) }
        right = order.map { BoardSlot(952, $0, 200, 140, below: 16) }
    }
}

// MARK: - Geometry

extension BoardRect {
    func contains(_ p: BoardPoint) -> Bool { p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY }
}

enum BoardGeometry {
    /// Whether a box lies inside the round outline that fits `host`.
    static func isWithinOutline(_ box: BoardRect, of host: BoardRect, reach: Double = 0.86) -> Bool {
        let rx = host.width / 2, ry = host.height / 2
        guard rx > 0, ry > 0 else { return false }
        return [(box.minX, box.minY), (box.maxX, box.minY), (box.minX, box.maxY), (box.maxX, box.maxY)].allSatisfy {
            let dx = ($0.0 - host.midX) / rx, dy = ($0.1 - host.midY) / ry
            return dx * dx + dy * dy <= reach
        }
    }

    /// Whether two straight marks cross somewhere other than at their ends.
    static func intersect(_ a: BoardPoint, _ b: BoardPoint, _ c: BoardPoint, _ d: BoardPoint) -> Bool {
        func side(_ p: BoardPoint, _ q: BoardPoint, _ r: BoardPoint) -> Double {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        return side(a, b, c) * side(a, b, d) < -1 && side(c, d, a) * side(c, d, b) < -1
    }

    static func inflate(_ r: BoardRect, _ by: Double) -> BoardRect {
        BoardRect(x: r.minX - by, y: r.minY - by, width: r.width + by * 2, height: r.height + by * 2)
    }

    /// Whether the segment passes through the rect's interior (Liang-Barsky).
    static func crosses(_ a: BoardPoint, _ b: BoardPoint, _ r: BoardRect) -> Bool {
        var low: Double = 0
        var high: Double = 1
        let dx: Double = b.x - a.x
        let dy: Double = b.y - a.y
        func clip(_ p: Double, _ q: Double) -> Bool {
            if p == 0 { return q > 0 }
            if p < 0 { low = max(low, q / p) } else { high = min(high, q / p) }
            return true
        }
        guard clip(-dx, a.x - r.minX), clip(dx, r.maxX - a.x), clip(-dy, a.y - r.minY), clip(dy, r.maxY - a.y)
        else { return false }
        return high - low > 1e-9
    }

    /// Where the line from `inner` (a point in the rect; its centre by default) towards `target` leaves the rect.
    static func edge(of r: BoardRect, from inner: BoardPoint? = nil, towards target: BoardPoint) -> BoardPoint {
        let start = inner ?? BoardPoint(x: r.midX, y: r.midY)
        let dx: Double = target.x - start.x
        let dy: Double = target.y - start.y
        var tx: Double = .greatestFiniteMagnitude
        var ty: Double = .greatestFiniteMagnitude
        if dx != 0 { tx = ((dx > 0 ? r.maxX : r.minX) - start.x) / dx }
        if dy != 0 { ty = ((dy > 0 ? r.maxY : r.minY) - start.y) / dy }
        let t: Double = max(0, min(tx, ty, 1))
        return BoardPoint(x: start.x + dx * t, y: start.y + dy * t)
    }

    static func distance(_ a: BoardPoint, _ b: BoardPoint) -> Double {
        let dx: Double = a.x - b.x
        let dy: Double = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// The space between two rects along the wider gap; 0 when they touch or overlap.
    static func gap(_ a: BoardRect, _ b: BoardRect) -> Double {
        max(b.minX - a.maxX, a.minX - b.maxX, b.minY - a.maxY, a.minY - b.maxY, 0)
    }
}

// MARK: - Text

enum BoardWords {
    /// Greedy word wrap using only the measurer. A word wider than the line is split with hyphens. Words
    /// are never cut short: text that needs more than `maxLines` gives "". No line is wider than `width`.
    static func wrap(_ text: String, style: BoardTextStyle, width: Double, maxLines: Int,
                     measure: any BoardTextMeasuring) -> String {
        func fits(_ line: String) -> Bool { measure.size(line, style: style).width <= width }
        var queue: [String] = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var lines: [String] = []
        var line = ""
        var index = 0
        while index < queue.count, lines.count < maxLines {
            let word = queue[index]
            let joined = line.isEmpty ? word : line + " " + word
            if fits(joined) {
                line = joined
                index += 1
            } else if !line.isEmpty {
                lines.append(line)
                line = ""
            } else {
                var head = word
                while head.count > 1, !fits(head + "-") { head.removeLast() }
                if head.count == word.count || !fits(head + "-") {
                    // Not even one character and a hyphen fits.
                    return ""
                }
                lines.append(head + "-")
                queue[index] = String(word.dropFirst(head.count))
            }
        }
        if !line.isEmpty, lines.count < maxLines {
            lines.append(line)
            line = ""
        }
        guard index >= queue.count, line.isEmpty else { return "" }
        return lines.joined(separator: "\n")
    }

    /// A short number with at most three or four significant figures: 950, 12.5, 23k, 1.23M.
    static func number(_ value: Double, decimals: Int? = nil, french: Bool) -> String {
        guard value.isFinite else { return "0" }
        let size = abs(value)
        var scaled = value
        var suffix = ""
        for (limit, mark) in [(1e12, "T"), (1e9, french ? "Md" : "B"), (1e6, "M"), (1e4, "k")] where size >= limit {
            scaled = value / (mark == "k" ? 1e3 : limit)
            suffix = mark
            break
        }
        var text: String
        if abs(scaled) >= 1e4 || (scaled != 0 && abs(scaled) < 1e-3) {
            text = String(format: "%.1e", scaled)
        } else {
            let places: Int = suffix.isEmpty ? (decimals ?? 3) : (abs(scaled) >= 100 ? 0 : abs(scaled) >= 10 ? 1 : 2)
            text = String(format: "%.*f", min(4, max(0, places)), scaled)
            // A stated number of decimals is kept; otherwise trailing zeros go.
            if decimals == nil || !suffix.isEmpty, text.contains(".") {
                while text.hasSuffix("0") { text.removeLast() }
                if text.hasSuffix(".") { text.removeLast() }
            }
        }
        if french { text = text.replacingOccurrences(of: ".", with: ",") }
        return text + suffix
    }

    /// A figure written for people: grouped thousands, a decimal comma in French, short forms past a billion.
    static func figure(_ value: Double, decimals: Int, french: Bool) -> String {
        guard value.isFinite, abs(value) < 1e9 else { return number(value, decimals: decimals, french: french) }
        let plain = String(format: "%.*f", min(4, max(0, decimals)), abs(value))
        let pieces = plain.split(separator: ".", maxSplits: 1)
        var whole = String(pieces.first ?? "0")
        var index = whole.count - 3
        while index > 0 {
            whole.insert(french ? "\u{202F}" : ",", at: whole.index(whole.startIndex, offsetBy: index))
            index -= 3
        }
        let fraction = pieces.count > 1 ? (french ? "," : ".") + String(pieces[1]) : ""
        return (value < 0 ? "-" : "") + whole + fraction
    }

    static func normalized(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}
