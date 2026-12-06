import Foundation

/// Pass 2 of the ink on a glass whiteboard sticky.
///
/// The card is a translucent wash, not a sheet of paper. Writing sits in the inset,
/// clear of the folded corner, and a line that does not fit stops with an ellipsis.
/// Freehand ink can bow; Reduce Motion keeps the straight segments. A heavier dot
/// keeps a wider gap. A URL, a click that does not travel, and a full-canvas fill
/// paint nothing. Erasing a mark leaves that glass clear.
public enum WhiteboardStickyInk {
    public static let pass = 2
    public static let washAlpha = 140
    public static let inkAlpha = 232
    public static let foldAlpha = 108
    public static let shadowAlpha = 28
    public static let outlineAlpha = 210
    public static let travel = 4.0
    public static let maxPoints = 64
    public static let bow = 2.5
    public static let cardRadius = 12.0
    public static let fold = 16.0
    public static let insetLeft = 14.0
    public static let insetRight = 12.0
    public static let insetTop = 22.0
    public static let insetBottom = 12.0
    public static let lineHeight = 16.0
    public static let advance = 7.2
    public static let inkWeight = 1.5
    public static let outlineOutset = 3.0
    public static let outlineWeight = 1.5

    /// Storm from `Theme`. Dark ink on the wash.
    public static let inkRGB = RGB(hex: 0x0E1116)

    public struct RGB: Equatable, Sendable {
        public var r: UInt8
        public var g: UInt8
        public var b: UInt8
        public init(r: UInt8, g: UInt8, b: UInt8) {
            self.r = r
            self.g = g
            self.b = b
        }
        public init(hex: UInt32) {
            self.r = UInt8((hex >> 16) & 0xFF)
            self.g = UInt8((hex >> 8) & 0xFF)
            self.b = UInt8(hex & 0xFF)
        }
    }

    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct Size: Equatable, Sendable {
        public var width: Double
        public var height: Double
        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    public struct Segment: Equatable, Sendable {
        public var from: Point
        public var to: Point
        public init(from: Point, to: Point) {
            self.from = from
            self.to = to
        }
    }

    public struct Pixel: Equatable, Sendable {
        public var r: UInt8
        public var g: UInt8
        public var b: UInt8
        public var a: UInt8
        public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
            self.r = r
            self.g = g
            self.b = b
            self.a = a
        }
        public static let clear = Pixel(r: 0, g: 0, b: 0, a: 0)
        public var luminance: Double {
            0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
        }
    }

    public enum Role: Equatable, Sendable {
        case clear, shadow, wash, fold, ink, outline
    }

    public enum Style: Equatable, Sendable {
        case solid, dashed, dotted
    }

    /// The same names as `StickyNote.Tint`. Bolt is mascot gold. Violet is the glow token.
    public enum Tint: String, Equatable, Sendable, CaseIterable {
        case bolt, sky, leaf, ember, violet, cloud

        public var source: RGB {
            switch self {
            case .bolt: RGB(hex: ZeusThemeTokens.lightningGold)
            case .sky: RGB(hex: 0x4DA3FF)
            case .leaf: RGB(hex: 0x3CCB7F)
            case .ember: RGB(hex: 0xFF8A3D)
            case .violet: RGB(hex: ZeusThemeTokens.zeusPurpleGlow)
            case .cloud: RGB(hex: 0xA3ADB8)
            }
        }
    }

    public struct Refusal: Equatable, Sendable {
        public var id: String
        public var reason: String
        public init(id: String, reason: String) {
            self.id = id
            self.reason = reason
        }
    }

    /// The gap between dots or dashes. A heavier stroke keeps a wider gap.
    public static func dashGap(weight: Double) -> Double {
        max(4, weight * 1.6)
    }

    /// A stable sideways bow for one segment. Reduce Motion returns zero.
    /// The magnitude stays at least 2.1 points so the bow is a different pixel from the chord.
    public static func bowOffset(id: String, index: Int, reducedMotion: Bool) -> Double {
        if reducedMotion { return 0 }
        var hash: UInt32 = 2_166_136_261
        for byte in id.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        hash ^= UInt32(bitPattern: Int32(index)) &* 131
        hash = hash &* 16_777_619
        let span = Double(hash % 1000) / 999
        let magnitude = 0.85 + 0.15 * span
        let sign: Double = (hash & 1) == 0 ? 1 : -1
        return sign * magnitude * bow
    }

    public static func wash(for tint: Tint) -> RGB {
        mix(RGB(hex: ZeusThemeTokens.cloudIvory), 62, tint.source, 38)
    }

    public static func fold(for tint: Tint) -> RGB {
        mix(tint.source, 55, inkRGB, 45)
    }

    public static func composite(dst: Pixel, src: Pixel) -> Pixel {
        if src.a == 0 { return dst }
        if dst.a == 0 { return src }
        let source = Int(src.a)
        let dest = Int(dst.a)
        let keep = 255 - source
        let outA = source + dest * keep / 255
        if outA <= 0 { return .clear }
        func channel(_ s: UInt8, _ d: UInt8) -> UInt8 {
            let mixed = Int(s) * source + Int(d) * dest * keep / 255
            return UInt8(min(255, max(0, mixed / outA)))
        }
        return Pixel(r: channel(src.r, dst.r), g: channel(src.g, dst.g), b: channel(src.b, dst.b), a: UInt8(min(255, outA)))
    }

    /// True when the text carries a URL scheme. That sticky is not painted.
    public static func isURL(_ text: String) -> Bool {
        text.lowercased().contains("://")
    }

    static func mix(_ a: RGB, _ aWeight: Int, _ b: RGB, _ bWeight: Int) -> RGB {
        func channel(_ x: UInt8, _ y: UInt8) -> UInt8 {
            let mixed = (Int(x) * aWeight + Int(y) * bWeight + 50) / 100
            return UInt8(min(255, max(0, mixed)))
        }
        return RGB(r: channel(a.r, b.r), g: channel(a.g, b.g), b: channel(a.b, b.b))
    }
}

/// A clear buffer. Marks are painted back to front. The corner of an inset card stays empty.
public struct WhiteboardStickyGlass: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public private(set) var nextSerial: Int
    public private(set) var droppedFills: Int
    public private(set) var refusals: [WhiteboardStickyInk.Refusal]
    private var marks: [Mark]
    private var pixels: [UInt8]

    public init(width: Int, height: Int) {
        let w = min(512, max(1, width))
        let h = min(512, max(1, height))
        self.width = w
        self.height = h
        self.nextSerial = 1
        self.droppedFills = 0
        self.refusals = []
        self.marks = []
        self.pixels = [UInt8](repeating: 0, count: w * h * 4)
    }

    public var markIDs: [String] { marks.map(\.id) }

    public var peakAlpha: Int {
        var peak = 0
        var index = 3
        while index < pixels.count {
            peak = max(peak, Int(pixels[index]))
            index += 4
        }
        return peak
    }

    @discardableResult
    public mutating func placeSticky(id: String? = nil, text: String, tint: WhiteboardStickyInk.Tint = .bolt,
                                     at origin: WhiteboardStickyInk.Point, size: WhiteboardStickyInk.Size,
                                     selected: Bool = false) -> String? {
        let requested = id ?? ""
        guard origin.x.isFinite, origin.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else {
            refuse(requested, "size")
            return nil
        }
        if coversBuffer(origin, size) {
            droppedFills += 1
            refuse(requested, "sheet")
            return nil
        }
        if WhiteboardStickyInk.isURL(text) {
            refuse(requested, "url")
            return nil
        }
        let claimed = claim(id)
        let card = Rect(x: origin.x, y: origin.y, width: size.width, height: size.height)
        let laid = Self.layout(text: text, card: card)
        let body = MarkBody.sticky(Sticky(text: text, tint: tint, card: card, selected: selected,
                                           runs: laid.runs, truncated: laid.truncated))
        store(id: claimed, body: body)
        return claimed
    }

    @discardableResult
    public mutating func placeStroke(id: String? = nil, points: [WhiteboardStickyInk.Point], weight: Double = 3,
                                     style: WhiteboardStickyInk.Style = .solid, reducedMotion: Bool = false) -> String? {
        let requested = id ?? ""
        guard weight.isFinite, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            refuse(requested, "points")
            return nil
        }
        guard (2...WhiteboardStickyInk.maxPoints).contains(points.count) else {
            refuse(requested, "points")
            return nil
        }
        if Self.length(points) < WhiteboardStickyInk.travel {
            refuse(requested, "travel")
            return nil
        }
        let claimed = claim(id)
        let clamped = min(24, max(1, weight))
        store(id: claimed, body: .stroke(Stroke(id: claimed, points: points, weight: clamped, style: style, reducedMotion: reducedMotion)))
        return claimed
    }

    public mutating func erase(_ id: String) {
        marks.removeAll { $0.id == id }
        rebuild()
    }

    public func isTruncated(_ id: String) -> Bool {
        guard case .sticky(let sticky) = marks.first(where: { $0.id == id })?.body else { return false }
        return sticky.truncated
    }

    public func inkRuns(id: String) -> [WhiteboardStickyInk.Segment] {
        guard case .sticky(let sticky) = marks.first(where: { $0.id == id })?.body else { return [] }
        return sticky.runs
    }

    public func pixel(x: Int, y: Int) -> WhiteboardStickyInk.Pixel {
        guard let index = index(x, y) else { return .clear }
        return WhiteboardStickyInk.Pixel(r: pixels[index], g: pixels[index + 1], b: pixels[index + 2], a: pixels[index + 3])
    }

    public func role(x: Int, y: Int) -> WhiteboardStickyInk.Role {
        guard x >= 0, y >= 0, x < width, y < height else { return .clear }
        let point = WhiteboardStickyInk.Point(x: Double(x) + 0.5, y: Double(y) + 0.5)
        for mark in marks.reversed() {
            if let hit = hit(mark, at: point) { return hit.role }
        }
        return .clear
    }

    private mutating func refuse(_ id: String, _ reason: String) {
        refusals.append(WhiteboardStickyInk.Refusal(id: id, reason: reason))
    }

    private mutating func claim(_ requested: String?) -> String {
        let trimmed = requested?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty {
            noteSerial(trimmed)
            return trimmed
        }
        let minted = "g\(nextSerial)"
        nextSerial += 1
        return minted
    }

    private mutating func noteSerial(_ id: String) {
        guard id.first == "g", let number = Int(id.dropFirst()), number >= nextSerial else { return }
        nextSerial = number + 1
    }

    private func coversBuffer(_ origin: WhiteboardStickyInk.Point, _ size: WhiteboardStickyInk.Size) -> Bool {
        origin.x <= 0 && origin.y <= 0
            && origin.x + size.width >= Double(width)
            && origin.y + size.height >= Double(height)
    }

    private mutating func store(id: String, body: MarkBody) {
        if let index = marks.firstIndex(where: { $0.id == id }) {
            marks[index].body = body
        } else {
            marks.append(Mark(id: id, body: body))
        }
        rebuild()
    }

    private mutating func rebuild() {
        pixels = [UInt8](repeating: 0, count: width * height * 4)
        for mark in marks {
            for y in 0..<height {
                for x in 0..<width {
                    let point = WhiteboardStickyInk.Point(x: Double(x) + 0.5, y: Double(y) + 0.5)
                    guard let hit = hit(mark, at: point) else { continue }
                    let slot = (y * width + x) * 4
                    let dst = WhiteboardStickyInk.Pixel(r: pixels[slot], g: pixels[slot + 1], b: pixels[slot + 2], a: pixels[slot + 3])
                    let out = WhiteboardStickyInk.composite(dst: dst, src: hit.pixel)
                    pixels[slot] = out.r
                    pixels[slot + 1] = out.g
                    pixels[slot + 2] = out.b
                    pixels[slot + 3] = out.a
                }
            }
        }
    }

    private func index(_ x: Int, _ y: Int) -> Int? {
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        return (y * width + x) * 4
    }

    private struct Hit {
        var role: WhiteboardStickyInk.Role
        var pixel: WhiteboardStickyInk.Pixel
    }

    private func hit(_ mark: Mark, at point: WhiteboardStickyInk.Point) -> Hit? {
        switch mark.body {
        case .sticky(let sticky): return hitSticky(sticky, at: point)
        case .stroke(let stroke): return hitStroke(stroke, at: point)
        }
    }

    private func hitSticky(_ sticky: Sticky, at point: WhiteboardStickyInk.Point) -> Hit? {
        if sticky.selected, Self.insideOutline(sticky.card, point) {
            return Hit(role: .outline, pixel: Self.pixel(WhiteboardStickyInk.inkRGB, WhiteboardStickyInk.outlineAlpha))
        }
        if Self.insideFold(sticky.card, point) {
            return Hit(role: .fold, pixel: Self.pixel(WhiteboardStickyInk.fold(for: sticky.tint), WhiteboardStickyInk.foldAlpha))
        }
        if Self.onInk(sticky, point) {
            return Hit(role: .ink, pixel: Self.pixel(WhiteboardStickyInk.inkRGB, WhiteboardStickyInk.inkAlpha))
        }
        if Self.inside(sticky.card, radius: WhiteboardStickyInk.cardRadius, point: point) {
            return Hit(role: .wash, pixel: Self.pixel(WhiteboardStickyInk.wash(for: sticky.tint), WhiteboardStickyInk.washAlpha))
        }
        if Self.insideShadow(sticky.card, point) {
            return Hit(role: .shadow, pixel: Self.pixel(WhiteboardStickyInk.inkRGB, WhiteboardStickyInk.shadowAlpha))
        }
        return nil
    }

    private func hitStroke(_ stroke: Stroke, at point: WhiteboardStickyInk.Point) -> Hit? {
        guard Self.covers(stroke, point) else { return nil }
        return Hit(role: .ink, pixel: Self.pixel(WhiteboardStickyInk.inkRGB, WhiteboardStickyInk.inkAlpha))
    }

    private static func pixel(_ rgb: WhiteboardStickyInk.RGB, _ alpha: Int) -> WhiteboardStickyInk.Pixel {
        WhiteboardStickyInk.Pixel(r: rgb.r, g: rgb.g, b: rgb.b, a: UInt8(alpha))
    }

    private static func onInk(_ sticky: Sticky, _ point: WhiteboardStickyInk.Point) -> Bool {
        let radius = WhiteboardStickyInk.inkWeight / 2
        guard Self.inside(sticky.card, radius: WhiteboardStickyInk.cardRadius, point: point) else { return false }
        guard !Self.insideFold(sticky.card, point) else { return false }
        return sticky.runs.contains { distance(point, segment: $0) <= radius + 1e-6 }
    }

    private static func insideOutline(_ card: Rect, _ point: WhiteboardStickyInk.Point) -> Bool {
        let outerD = WhiteboardStickyInk.outlineOutset + WhiteboardStickyInk.outlineWeight / 2
        let innerD = WhiteboardStickyInk.outlineOutset - WhiteboardStickyInk.outlineWeight / 2
        let outer = card.outset(outerD)
        let inner = card.outset(innerD)
        return inside(outer, radius: WhiteboardStickyInk.cardRadius + outerD, point: point)
            && !inside(inner, radius: max(0, WhiteboardStickyInk.cardRadius + innerD), point: point)
    }

    private static func insideShadow(_ card: Rect, _ point: WhiteboardStickyInk.Point) -> Bool {
        let shifted = Rect(x: card.x + 2, y: card.y + 3, width: card.width, height: card.height)
        return inside(shifted, radius: WhiteboardStickyInk.cardRadius, point: point)
            && !inside(card, radius: WhiteboardStickyInk.cardRadius, point: point)
    }

    private static func insideFold(_ card: Rect, _ point: WhiteboardStickyInk.Point) -> Bool {
        let fold = WhiteboardStickyInk.fold
        let right = card.maxX
        let top = card.y
        if point.x < right - fold || point.x > right + 1e-6 { return false }
        if point.y < top - 1e-6 || point.y > top + fold { return false }
        return point.x + point.y >= right + top - 1e-6
    }

    private static func inside(_ rect: Rect, radius: Double, point: WhiteboardStickyInk.Point) -> Bool {
        let limit = min(radius, min(rect.width, rect.height) / 2)
        if limit <= 0 {
            return point.x >= rect.x && point.x <= rect.maxX && point.y >= rect.y && point.y <= rect.maxY
        }
        let cx = min(max(point.x, rect.x + limit), rect.maxX - limit)
        let cy = min(max(point.y, rect.y + limit), rect.maxY - limit)
        let dx = point.x - cx
        let dy = point.y - cy
        return dx * dx + dy * dy <= limit * limit + 1e-6
    }

    private static func covers(_ stroke: Stroke, _ point: WhiteboardStickyInk.Point) -> Bool {
        let radius = stroke.weight / 2
        let segments = segments(stroke)
        switch stroke.style {
        case .solid:
            return segments.contains { distance(point, segment: $0) <= radius + 1e-6 }
        case .dashed:
            return dashed(segments, weight: stroke.weight).contains { distance(point, segment: $0) <= radius + 1e-6 }
        case .dotted:
            let centers = dotted(segments, weight: stroke.weight)
            return centers.contains { distance(point, $0) <= radius + 1e-6 }
        }
    }

    private static func segments(_ stroke: Stroke) -> [WhiteboardStickyInk.Segment] {
        let points = stroke.points
        guard points.count >= 2 else { return [] }
        var result: [WhiteboardStickyInk.Segment] = []
        for index in 0..<(points.count - 1) {
            let start = points[index]
            let end = points[index + 1]
            let span = distance(start, end)
            if stroke.reducedMotion || span < 1e-6 {
                result.append(WhiteboardStickyInk.Segment(from: start, to: end))
                continue
            }
            let mid = WhiteboardStickyInk.Point(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            let nx = -(end.y - start.y) / span
            let ny = (end.x - start.x) / span
            let offset = WhiteboardStickyInk.bowOffset(id: stroke.id, index: index, reducedMotion: false)
            let bent = WhiteboardStickyInk.Point(x: mid.x + nx * offset, y: mid.y + ny * offset)
            result.append(WhiteboardStickyInk.Segment(from: start, to: bent))
            result.append(WhiteboardStickyInk.Segment(from: bent, to: end))
        }
        return result
    }

    private static func dotted(_ segments: [WhiteboardStickyInk.Segment], weight: Double) -> [WhiteboardStickyInk.Point] {
        let spacing = weight + WhiteboardStickyInk.dashGap(weight: weight)
        guard spacing > 0.5, let first = segments.first else { return [] }
        var centers = [first.from]
        var traveled = 0.0
        var next = spacing
        for segment in segments {
            let span = distance(segment.from, segment.to)
            if span < 1e-9 { continue }
            while next <= traveled + span + 1e-9 {
                let t = min(1, max(0, (next - traveled) / span))
                centers.append(WhiteboardStickyInk.Point(
                    x: segment.from.x + (segment.to.x - segment.from.x) * t,
                    y: segment.from.y + (segment.to.y - segment.from.y) * t))
                next += spacing
            }
            traveled += span
        }
        return centers
    }

    private static func dashed(_ segments: [WhiteboardStickyInk.Segment], weight: Double) -> [WhiteboardStickyInk.Segment] {
        let on = max(3, weight * 2)
        let off = WhiteboardStickyInk.dashGap(weight: weight)
        var pieces: [WhiteboardStickyInk.Segment] = []
        var drawing = true
        var left = on
        for segment in segments {
            let span = distance(segment.from, segment.to)
            if span < 1e-9 { continue }
            let ux = (segment.to.x - segment.from.x) / span
            let uy = (segment.to.y - segment.from.y) / span
            var cursor = segment.from
            var remain = span
            while remain > 1e-9 {
                let step = min(remain, left)
                let end = WhiteboardStickyInk.Point(x: cursor.x + ux * step, y: cursor.y + uy * step)
                if drawing { pieces.append(WhiteboardStickyInk.Segment(from: cursor, to: end)) }
                cursor = end
                remain -= step
                left -= step
                if left <= 1e-9 {
                    drawing.toggle()
                    left = drawing ? on : off
                }
            }
        }
        return pieces
    }

    private static func layout(text: String, card: Rect) -> (runs: [WhiteboardStickyInk.Segment], truncated: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return ([], false) }
        let left = card.x + WhiteboardStickyInk.insetLeft
        let right = card.maxX - WhiteboardStickyInk.insetRight
        let top = card.y + WhiteboardStickyInk.insetTop
        let bottom = card.maxY - WhiteboardStickyInk.insetBottom
        let width = right - left
        guard width >= WhiteboardStickyInk.advance, bottom > top else { return ([], true) }
        let maxLines = Int(((bottom - top) / WhiteboardStickyInk.lineHeight).rounded(.down))
        guard maxLines > 0 else { return ([], true) }
        var lines = wrap(text, width: width)
        var truncated = lines.count > maxLines
        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines))
            lines[maxLines - 1] = ellipsize(lines[maxLines - 1], width: width)
        }
        var runs: [WhiteboardStickyInk.Segment] = []
        for (index, line) in lines.enumerated() where !line.isEmpty {
            let y = top + Double(index) * WhiteboardStickyInk.lineHeight
            if y > bottom {
                truncated = true
                break
            }
            var endX = left + Double(line.count) * WhiteboardStickyInk.advance
            if let cut = foldCut(card, y: y) { endX = min(endX, cut) }
            endX = min(endX, right)
            if endX - left < 0.5 { continue }
            runs.append(WhiteboardStickyInk.Segment(from: WhiteboardStickyInk.Point(x: left, y: y),
                                                    to: WhiteboardStickyInk.Point(x: endX, y: y)))
        }
        return (runs, truncated)
    }

    private static func foldCut(_ card: Rect, y: Double) -> Double? {
        let inkTop = y - WhiteboardStickyInk.inkWeight / 2
        if inkTop >= card.y + WhiteboardStickyInk.fold { return nil }
        return card.maxX + card.y - y
    }

    private static func wrap(_ text: String, width: Double) -> [String] {
        var lines: [String] = []
        var current = ""
        for character in text {
            if character == "\n" {
                lines.append(current)
                current = ""
                continue
            }
            if character == " ", current.isEmpty { continue }
            if Double(current.count + 1) * WhiteboardStickyInk.advance <= width + 0.01 || current.isEmpty {
                current.append(character)
            } else {
                lines.append(current)
                current = character == " " ? "" : String(character)
            }
        }
        lines.append(current)
        return lines
    }

    private static func ellipsize(_ line: String, width: Double) -> String {
        let budget = width - WhiteboardStickyInk.advance
        if budget < WhiteboardStickyInk.advance { return "…" }
        var kept = ""
        for character in line {
            if Double(kept.count + 1) * WhiteboardStickyInk.advance <= budget + 0.01 {
                kept.append(character)
            } else {
                break
            }
        }
        return kept + "…"
    }

    private static func length(_ points: [WhiteboardStickyInk.Point]) -> Double {
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            total += distance(points[index - 1], points[index])
        }
        return total
    }

    private static func distance(_ a: WhiteboardStickyInk.Point, _ b: WhiteboardStickyInk.Point) -> Double {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func distance(_ point: WhiteboardStickyInk.Point, segment: WhiteboardStickyInk.Segment) -> Double {
        let dx = segment.to.x - segment.from.x
        let dy = segment.to.y - segment.from.y
        let len2 = dx * dx + dy * dy
        if len2 < 1e-12 { return distance(point, segment.from) }
        var t = ((point.x - segment.from.x) * dx + (point.y - segment.from.y) * dy) / len2
        if t < 0 { t = 0 }
        if t > 1 { t = 1 }
        return distance(point, WhiteboardStickyInk.Point(x: segment.from.x + t * dx, y: segment.from.y + t * dy))
    }

    private struct Rect: Equatable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var maxX: Double { x + width }
        var maxY: Double { y + height }
        func outset(_ amount: Double) -> Rect {
            Rect(x: x - amount, y: y - amount, width: width + amount * 2, height: height + amount * 2)
        }
    }

    private struct Sticky: Equatable {
        var text: String
        var tint: WhiteboardStickyInk.Tint
        var card: Rect
        var selected: Bool
        var runs: [WhiteboardStickyInk.Segment]
        var truncated: Bool
    }

    private struct Stroke: Equatable {
        var id: String
        var points: [WhiteboardStickyInk.Point]
        var weight: Double
        var style: WhiteboardStickyInk.Style
        var reducedMotion: Bool
    }

    private enum MarkBody: Equatable {
        case sticky(Sticky)
        case stroke(Stroke)
    }

    private struct Mark: Equatable {
        var id: String
        var body: MarkBody
    }
}
