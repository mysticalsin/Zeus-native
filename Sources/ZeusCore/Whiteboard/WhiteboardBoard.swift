import Foundation

/// A board drawn on clear glass: outlines, arrows, ink, and cards.
/// The backdrop stays empty. A sheet that would cover the desktop is refused.
/// Coordinates are top-left, y down, in points.

public struct BoardPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x.isFinite ? x : 0
        self.y = y.isFinite ? y : 0
    }
}

public struct BoardRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x.isFinite ? x : 0
        self.y = y.isFinite ? y : 0
        self.width = width.isFinite ? width : 0
        self.height = height.isFinite ? height : 0
    }

    public init(from start: BoardPoint, to end: BoardPoint) {
        self.init(x: min(start.x, end.x), y: min(start.y, end.y),
                  width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    public var isUsable: Bool { width >= 2 && height >= 2 }

    public func contains(_ point: BoardPoint) -> Bool {
        point.x >= x && point.y >= y && point.x <= x + width && point.y <= y + height
    }

    public func translated(dx: Double, dy: Double) -> BoardRect {
        BoardRect(x: x + dx, y: y + dy, width: width, height: height)
    }

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
}

public enum WhiteboardTool: String, CaseIterable, Equatable, Sendable {
    case select
    case rectangle
    case ellipse
    case diamond
    case arrow
    case freehand
    case sticky

    public var title: String {
        switch self {
        case .select: "Select"
        case .rectangle: "Box"
        case .ellipse: "Oval"
        case .diamond: "Diamond"
        case .arrow: "Arrow"
        case .freehand: "Pen"
        case .sticky: "Note"
        }
    }

    public var drawsOnGlass: Bool {
        switch self {
        case .select: false
        case .rectangle, .ellipse, .diamond, .arrow, .freehand, .sticky: true
        }
    }
}

public struct WhiteboardInk: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var weight: Double
    public var pattern: Pattern

    public enum Pattern: String, Equatable, Sendable {
        case solid
        case dashed
        case dotted
    }

    public init(red: Double, green: Double, blue: Double, weight: Double, pattern: Pattern) {
        self.red = min(max(red.isFinite ? red : 0, 0), 1)
        self.green = min(max(green.isFinite ? green : 0, 0), 1)
        self.blue = min(max(blue.isFinite ? blue : 0, 0), 1)
        self.weight = min(max(weight.isFinite ? weight : 3, 1), 16)
        self.pattern = pattern
    }

    public init(hex: UInt32, weight: Double = 3, pattern: Pattern = .solid) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            weight: weight,
            pattern: pattern
        )
    }

    public static let zeus = WhiteboardInk(hex: ZeusThemeTokens.zeusPurple)
    public static let sky = WhiteboardInk(hex: 0x4DA3FF)
    public static let leaf = WhiteboardInk(hex: 0x3CCB7F)
    public static let ember = WhiteboardInk(hex: 0xFF8A3D)

    /// On and off lengths. Dotted gaps grow with the weight so a heavy stroke still breaks.
    public var dash: (on: Double, off: Double)? {
        switch pattern {
        case .solid: return nil
        case .dashed: return (max(10, weight * 3), max(7, weight * 2))
        case .dotted: return (max(weight, 2), max(weight * 2.2, 5))
        }
    }

    public var radius: Double { weight / 2 }
}

public enum WhiteboardShape: String, Equatable, Sendable {
    case rectangle
    case ellipse
    case diamond
}

public struct WhiteboardMark: Equatable, Sendable, Identifiable {
    public enum Body: Equatable, Sendable {
        case shape(WhiteboardShape, BoardRect)
        case arrow(BoardPoint, BoardPoint)
        case ink([BoardPoint])
        case sticky(BoardRect, String)
    }

    public var id: UUID
    public var body: Body
    public var ink: WhiteboardInk

    public init(id: UUID = UUID(), body: Body, ink: WhiteboardInk) {
        self.id = id
        self.body = body
        self.ink = ink
    }

    public func translated(dx: Double, dy: Double) -> WhiteboardMark {
        let moved: Body
        switch body {
        case .shape(let shape, let rect):
            moved = .shape(shape, rect.translated(dx: dx, dy: dy))
        case .arrow(let from, let to):
            moved = .arrow(BoardPoint(x: from.x + dx, y: from.y + dy), BoardPoint(x: to.x + dx, y: to.y + dy))
        case .ink(let points):
            moved = .ink(points.map { BoardPoint(x: $0.x + dx, y: $0.y + dy) })
        case .sticky(let rect, let text):
            moved = .sticky(rect.translated(dx: dx, dy: dy), text)
        }
        return WhiteboardMark(id: id, body: moved, ink: ink)
    }

    public func withStickyText(_ text: String) -> WhiteboardMark {
        guard case .sticky(let rect, _) = body else { return self }
        return WhiteboardMark(id: id, body: .sticky(rect, String(text.prefix(WhiteboardSession.textLimit))), ink: ink)
    }
}

public enum WhiteboardBackdrop {
    public static let fillOpacity = 0.0
    /// A card wash, not a sheet. 140/255 keeps the desktop visible through a sticky.
    public static let stickyWash = 140

    public static func admitsSheet(opacity: Double) -> Bool {
        opacity == 0
    }
}

public enum WhiteboardChrome {
    public static let chip = BoardRect(x: 16, y: 16, width: 640, height: 36)
    public static let stickyWidth = 160.0
    public static let stickyHeight = 112.0
}

public struct ArrowParts: Equatable, Sendable {
    public var shaftStart: BoardPoint
    public var shaftEnd: BoardPoint
    public var tip: BoardPoint
    public var left: BoardPoint
    public var right: BoardPoint
    public var headLength: Double
}

public enum WhiteboardTarget: Equatable, Sendable {
    case glass
    case chip
    case mark(UUID)
}

public enum WhiteboardGlassPolicy {
    public static let travel = 4.0

    /// Arming a tool does not capture empty glass. Mouse-down there does not start a stroke.
    public static func capturesOnMouseDown(_ target: WhiteboardTarget) -> Bool {
        switch target {
        case .glass: false
        case .chip, .mark: true
        }
    }

    public static func strokeHasStarted(distance: Double) -> Bool {
        distance >= travel
    }

    /// Empty glass passes the click until a stroke has actually traveled.
    public static func ignoresMouseEvents(target: WhiteboardTarget, strokeTraveling: Bool) -> Bool {
        if strokeTraveling { return false }
        if case .glass = target { return true }
        return false
    }
}

public enum WhiteboardGeometry {
    public static func distance(_ a: BoardPoint, _ b: BoardPoint) -> Double {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Distance from `point` to the segment, and how far along the segment the closest point sits.
    public static func segment(_ point: BoardPoint, _ a: BoardPoint, _ b: BoardPoint) -> (distance: Double, along: Double) {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        if len2 < 1e-9 { return (distance(point, a), 0) }
        var t = ((point.x - a.x) * dx + (point.y - a.y) * dy) / len2
        t = min(max(t, 0), 1)
        let closest = BoardPoint(x: a.x + t * dx, y: a.y + t * dy)
        return (distance(point, closest), t * len2.squareRoot())
    }

    public static func arrow(from start: BoardPoint, to tip: BoardPoint, weight: Double) -> ArrowParts {
        let dx = tip.x - start.x
        let dy = tip.y - start.y
        let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
        let ux = dx / length
        let uy = dy / length
        let head = min(max(14, weight * 4), length * 0.62)
        let shaftEnd = BoardPoint(x: tip.x - ux * head, y: tip.y - uy * head)
        let wing = head * 0.45
        let left = BoardPoint(x: shaftEnd.x - uy * wing, y: shaftEnd.y + ux * wing)
        let right = BoardPoint(x: shaftEnd.x + uy * wing, y: shaftEnd.y - ux * wing)
        return ArrowParts(shaftStart: start, shaftEnd: shaftEnd, tip: tip, left: left, right: right, headLength: head)
    }

    /// A stable bow for long edges. Reduced motion keeps the straight segment.
    public static func bowed(from start: BoardPoint, to end: BoardPoint, reduceMotion: Bool) -> [BoardPoint] {
        let length = distance(start, end)
        guard !reduceMotion, length > 28 else { return [start, end] }
        let dx = end.x - start.x
        let dy = end.y - start.y
        let nx = -dy / length
        let ny = dx / length
        let seed = (Int(start.x.rounded()) &* 13) ^ (Int(start.y.rounded()) &* 7)
            ^ (Int(end.x.rounded()) &* 17) ^ (Int(end.y.rounded()) &* 3)
        let sign = (seed & 1) == 0 ? 1.0 : -1.0
        let mag = sign * min(9, length * 0.06)
        let mid = BoardPoint(x: (start.x + end.x) / 2 + nx * mag, y: (start.y + end.y) / 2 + ny * mag)
        var points: [BoardPoint] = []
        let steps = 8
        for index in 0...steps {
            let t = Double(index) / Double(steps)
            let u = 1 - t
            points.append(BoardPoint(
                x: u * u * start.x + 2 * u * t * mid.x + t * t * end.x,
                y: u * u * start.y + 2 * u * t * mid.y + t * t * end.y
            ))
        }
        return points
    }

    public static func diamondPoints(_ rect: BoardRect) -> [BoardPoint] {
        let top = BoardPoint(x: rect.midX, y: rect.y)
        let right = BoardPoint(x: rect.x + rect.width, y: rect.midY)
        let bottom = BoardPoint(x: rect.midX, y: rect.y + rect.height)
        let left = BoardPoint(x: rect.x, y: rect.midY)
        return [top, right, bottom, left]
    }

    public static func inTriangle(_ point: BoardPoint, _ a: BoardPoint, _ b: BoardPoint, _ c: BoardPoint) -> Bool {
        let v0x = c.x - a.x, v0y = c.y - a.y
        let v1x = b.x - a.x, v1y = b.y - a.y
        let v2x = point.x - a.x, v2y = point.y - a.y
        let dot00 = v0x * v0x + v0y * v0y
        let dot01 = v0x * v1x + v0y * v1y
        let dot02 = v0x * v2x + v0y * v2y
        let dot11 = v1x * v1x + v1y * v1y
        let dot12 = v1x * v2x + v1y * v2y
        let den = dot00 * dot11 - dot01 * dot01
        if abs(den) < 1e-8 { return false }
        let u = (dot11 * dot02 - dot01 * dot12) / den
        let v = (dot00 * dot12 - dot01 * dot02) / den
        return u >= -0.2 && v >= -0.2 && u + v <= 1.2
    }

    public static func target(at point: BoardPoint, chip: BoardRect, marks: [WhiteboardMark], draft: WhiteboardMark?) -> WhiteboardTarget {
        if chip.contains(point) { return .chip }
        if let draft, hits(point, draft) { return .mark(draft.id) }
        for mark in marks.reversed() where hits(point, mark) {
            return .mark(mark.id)
        }
        return .glass
    }

    public static func hits(_ point: BoardPoint, _ mark: WhiteboardMark) -> Bool {
        switch mark.body {
        case .sticky(let rect, _):
            return rect.contains(point)
        case .shape(.rectangle, let rect), .shape(.ellipse, let rect):
            return nearOutline(point, segments: shapeSegments(mark.body, reduceMotion: true), radius: mark.ink.radius + 3)
                && !interior(point, of: mark.body)
        case .shape(.diamond, let rect):
            let corner = BoardPoint(x: rect.x, y: rect.y)
            if distance(point, corner) <= 1 { return false }
            return nearOutline(point, segments: shapeSegments(mark.body, reduceMotion: true), radius: mark.ink.radius + 3)
        case .arrow(let from, let to):
            let parts = arrow(from: from, to: to, weight: mark.ink.weight)
            if inTriangle(point, parts.tip, parts.left, parts.right) { return true }
            return segment(point, parts.shaftStart, parts.shaftEnd).distance <= mark.ink.radius + 3
        case .ink(let points):
            return nearOutline(point, segments: pairs(points), radius: mark.ink.radius + 3)
        }
    }

    private static func interior(_ point: BoardPoint, of body: WhiteboardMark.Body) -> Bool {
        switch body {
        case .shape(.rectangle, let rect):
            let inset = 6.0
            return BoardRect(x: rect.x + inset, y: rect.y + inset, width: rect.width - inset * 2, height: rect.height - inset * 2).contains(point)
        case .shape(.ellipse, let rect):
            let cx = rect.midX, cy = rect.midY
            let rx = max(rect.width / 2 - 8, 1)
            let ry = max(rect.height / 2 - 8, 1)
            let nx = (point.x - cx) / rx
            let ny = (point.y - cy) / ry
            return nx * nx + ny * ny < 1
        default:
            return false
        }
    }

    public static func shapeSegments(_ body: WhiteboardMark.Body, reduceMotion: Bool) -> [(BoardPoint, BoardPoint)] {
        switch body {
        case .shape(.rectangle, let rect):
            let a = BoardPoint(x: rect.x, y: rect.y)
            let b = BoardPoint(x: rect.x + rect.width, y: rect.y)
            let c = BoardPoint(x: rect.x + rect.width, y: rect.y + rect.height)
            let d = BoardPoint(x: rect.x, y: rect.y + rect.height)
            return chain([a, b, c, d, a], reduceMotion: reduceMotion)
        case .shape(.ellipse, let rect):
            var points: [BoardPoint] = []
            let steps = 36
            for index in 0...steps {
                let t = Double(index) / Double(steps) * 2 * Double.pi
                points.append(BoardPoint(
                    x: rect.midX + (rect.width / 2) * boardCos(t),
                    y: rect.midY + (rect.height / 2) * boardSin(t)
                ))
            }
            return pairs(points)
        case .shape(.diamond, let rect):
            let points = diamondPoints(rect)
            return chain(points + [points[0]], reduceMotion: reduceMotion)
        case .ink(let points):
            return pairs(points)
        case .arrow, .sticky:
            return []
        }
    }

    private static func chain(_ points: [BoardPoint], reduceMotion: Bool) -> [(BoardPoint, BoardPoint)] {
        var segments: [(BoardPoint, BoardPoint)] = []
        for index in 1..<points.count {
            let bowed = bowed(from: points[index - 1], to: points[index], reduceMotion: reduceMotion)
            segments.append(contentsOf: pairs(bowed))
        }
        return segments
    }

    private static func pairs(_ points: [BoardPoint]) -> [(BoardPoint, BoardPoint)] {
        guard points.count >= 2 else { return [] }
        return (1..<points.count).map { (points[$0 - 1], points[$0]) }
    }

    private static func nearOutline(_ point: BoardPoint, segments: [(BoardPoint, BoardPoint)], radius: Double) -> Bool {
        segments.contains { segment(point, $0.0, $0.1).distance <= radius }
    }
}

/// A short sine series, so the ellipse sample does not depend on a platform math import.
private func boardSin(_ value: Double) -> Double {
    var angle = value.truncatingRemainder(dividingBy: 2 * Double.pi)
    if angle > Double.pi { angle -= 2 * Double.pi }
    if angle < -Double.pi { angle += 2 * Double.pi }
    var term = angle
    var sum = angle
    var n = 1
    while n < 9 {
        term *= -angle * angle / Double((2 * n) * (2 * n + 1))
        sum += term
        n += 1
    }
    return sum
}

private func boardCos(_ value: Double) -> Double {
    boardSin(value + Double.pi / 2)
}

public struct WhiteboardSession: Equatable, Sendable {
    public static let textLimit = 2000
    public var marks: [WhiteboardMark]
    public var tool: WhiteboardTool
    public var ink: WhiteboardInk
    public var selectedID: UUID?
    public var reduceMotion: Bool
    public private(set) var draft: WhiteboardMark?

    private var origin: BoardPoint?
    private var inkPoints: [BoardPoint]
    private var grabSnapshot: WhiteboardMark?
    private var grabAt: BoardPoint?

    public init() {
        marks = []
        tool = .rectangle
        ink = .zeus
        selectedID = nil
        reduceMotion = false
        draft = nil
        origin = nil
        inkPoints = []
        grabSnapshot = nil
        grabAt = nil
    }

    public mutating func pointerDown(_ point: BoardPoint) {
        origin = point
        draft = nil
        inkPoints = [point]
        grabSnapshot = nil
        grabAt = nil
        guard tool == .select else { return }
        if case .mark(let id) = WhiteboardGeometry.target(at: point, chip: BoardRect(x: -1, y: -1, width: 0, height: 0), marks: marks, draft: nil),
           let mark = marks.first(where: { $0.id == id }) {
            selectedID = id
            grabSnapshot = mark
            grabAt = point
        } else {
            selectedID = nil
        }
    }

    public mutating func pointerMove(_ point: BoardPoint) {
        guard let origin else { return }
        let traveled = WhiteboardGeometry.distance(origin, point)
        if tool == .select {
            guard traveled >= WhiteboardGlassPolicy.travel, let grabAt, let grabSnapshot,
                  let index = marks.firstIndex(where: { $0.id == grabSnapshot.id }) else { return }
            marks[index] = grabSnapshot.translated(dx: point.x - grabAt.x, dy: point.y - grabAt.y)
            return
        }
        guard traveled >= WhiteboardGlassPolicy.travel || draft != nil else { return }
        let id = draft?.id ?? UUID()
        switch tool {
        case .rectangle:
            draft = WhiteboardMark(id: id, body: .shape(.rectangle, BoardRect(from: origin, to: point)), ink: ink)
        case .ellipse:
            draft = WhiteboardMark(id: id, body: .shape(.ellipse, BoardRect(from: origin, to: point)), ink: ink)
        case .diamond:
            draft = WhiteboardMark(id: id, body: .shape(.diamond, BoardRect(from: origin, to: point)), ink: ink)
        case .arrow:
            draft = WhiteboardMark(id: id, body: .arrow(origin, point), ink: ink)
        case .freehand:
            if let last = inkPoints.last, WhiteboardGeometry.distance(last, point) >= 1.2 {
                inkPoints.append(point)
            }
            if inkPoints.count > 400 { inkPoints.removeFirst(inkPoints.count - 400) }
            draft = WhiteboardMark(id: id, body: .ink(inkPoints), ink: ink)
        case .sticky:
            let rect = BoardRect(from: origin, to: point)
            let card = rect.isUsable ? rect : BoardRect(x: origin.x, y: origin.y, width: WhiteboardChrome.stickyWidth, height: WhiteboardChrome.stickyHeight)
            draft = WhiteboardMark(id: id, body: .sticky(card, ""), ink: ink)
        case .select:
            break
        }
    }

    public mutating func pointerUp(_ point: BoardPoint) {
        pointerMove(point)
        if var draft, accepts(draft) {
            if case .sticky(let rect, let text) = draft.body, !rect.isUsable {
                draft.body = .sticky(BoardRect(x: point.x, y: point.y, width: WhiteboardChrome.stickyWidth, height: WhiteboardChrome.stickyHeight), text)
            }
            marks.append(draft)
            selectedID = draft.id
        }
        self.draft = nil
        origin = nil
        inkPoints = []
        grabSnapshot = nil
        grabAt = nil
    }

    /// A click drops a card. A drag that never reached the travel threshold does not.
    public mutating func placeSticky(at point: BoardPoint) {
        let mark = WhiteboardMark(
            body: .sticky(BoardRect(
                x: point.x - WhiteboardChrome.stickyWidth / 2,
                y: point.y - WhiteboardChrome.stickyHeight / 2,
                width: WhiteboardChrome.stickyWidth,
                height: WhiteboardChrome.stickyHeight
            ), ""),
            ink: ink
        )
        marks.append(mark)
        selectedID = mark.id
    }

    public mutating func setStickyText(_ text: String, id: UUID) {
        guard let index = marks.firstIndex(where: { $0.id == id }) else { return }
        marks[index] = marks[index].withStickyText(text)
    }

    public mutating func deleteSelected() {
        guard let selectedID else { return }
        marks.removeAll { $0.id == selectedID }
        self.selectedID = nil
    }

    private func accepts(_ mark: WhiteboardMark) -> Bool {
        switch mark.body {
        case .shape(_, let rect): return rect.isUsable
        case .arrow(let from, let to): return WhiteboardGeometry.distance(from, to) >= WhiteboardGlassPolicy.travel
        case .ink(let points): return points.count >= 2
        case .sticky: return true
        }
    }
}

public struct WhiteboardBuffer: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public private(set) var bytes: [UInt8]

    public init(width: Int, height: Int) {
        self.width = max(width, 1)
        self.height = max(height, 1)
        self.bytes = Array(repeating: 0, count: self.width * self.height * 4)
    }

    public func alpha(_ x: Int, _ y: Int) -> Int {
        guard x >= 0, y >= 0, x < width, y < height else { return 0 }
        return Int(bytes[(y * width + x) * 4 + 3])
    }

    public var peakAlpha: Int {
        var peak = 0
        var index = 3
        while index < bytes.count {
            peak = max(peak, Int(bytes[index]))
            index += 4
        }
        return peak
    }

    public var cornersClear: Bool {
        alpha(0, 0) == 0 && alpha(width - 1, 0) == 0 && alpha(0, height - 1) == 0 && alpha(width - 1, height - 1) == 0
    }

    /// A full-canvas sheet is refused. The buffer stays whatever it already was.
    @discardableResult
    public mutating func paintSheet(opacity: Double) -> Bool {
        guard WhiteboardBackdrop.admitsSheet(opacity: opacity) else { return false }
        return false
    }

    public mutating func paint(_ marks: [WhiteboardMark], reduceMotion: Bool) {
        for mark in marks { paint(mark, reduceMotion: reduceMotion) }
    }

    public mutating func paint(_ mark: WhiteboardMark, reduceMotion: Bool) {
        let red = UInt8((mark.ink.red * 255).rounded())
        let green = UInt8((mark.ink.green * 255).rounded())
        let blue = UInt8((mark.ink.blue * 255).rounded())
        switch mark.body {
        case .sticky(let rect, _):
            fill(rect, red: red, green: green, blue: blue, alpha: UInt8(WhiteboardBackdrop.stickyWash))
            stroke(rectSegments(rect), ink: mark.ink, red: red, green: green, blue: blue, alpha: 255)
        case .arrow(let from, let to):
            let parts = WhiteboardGeometry.arrow(from: from, to: to, weight: mark.ink.weight)
            let shaft = WhiteboardGeometry.bowed(from: parts.shaftStart, to: parts.shaftEnd, reduceMotion: reduceMotion)
            stroke(pairs(shaft), ink: mark.ink, red: red, green: green, blue: blue, alpha: 255)
            fillTriangle(parts.tip, parts.left, parts.right, red: red, green: green, blue: blue, alpha: 255)
        case .shape, .ink:
            stroke(WhiteboardGeometry.shapeSegments(mark.body, reduceMotion: reduceMotion), ink: mark.ink, red: red, green: green, blue: blue, alpha: 255)
        }
    }

    private func pairs(_ points: [BoardPoint]) -> [(BoardPoint, BoardPoint)] {
        guard points.count >= 2 else { return [] }
        return (1..<points.count).map { (points[$0 - 1], points[$0]) }
    }

    private func rectSegments(_ rect: BoardRect) -> [(BoardPoint, BoardPoint)] {
        let a = BoardPoint(x: rect.x, y: rect.y)
        let b = BoardPoint(x: rect.x + rect.width, y: rect.y)
        let c = BoardPoint(x: rect.x + rect.width, y: rect.y + rect.height)
        let d = BoardPoint(x: rect.x, y: rect.y + rect.height)
        return [(a, b), (b, c), (c, d), (d, a)]
    }

    private mutating func stroke(_ segments: [(BoardPoint, BoardPoint)], ink: WhiteboardInk, red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        var traveled = 0.0
        for (start, end) in segments {
            let length = WhiteboardGeometry.distance(start, end)
            let minX = Int((min(start.x, end.x) - ink.radius - 1).rounded(.down))
            let maxX = Int((max(start.x, end.x) + ink.radius + 1).rounded(.up))
            let minY = Int((min(start.y, end.y) - ink.radius - 1).rounded(.down))
            let maxY = Int((max(start.y, end.y) + ink.radius + 1).rounded(.up))
            var y = minY
            while y <= maxY {
                var x = minX
                while x <= maxX {
                    let sample = BoardPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
                    let hit = WhiteboardGeometry.segment(sample, start, end)
                    if hit.distance <= ink.radius, dashAllows(along: traveled + hit.along, ink: ink) {
                        plot(x, y, red: red, green: green, blue: blue, alpha: alpha)
                    }
                    x += 1
                }
                y += 1
            }
            traveled += length
        }
    }

    private func dashAllows(along: Double, ink: WhiteboardInk) -> Bool {
        guard let dash = ink.dash else { return true }
        let period = dash.on + dash.off
        guard period > 0 else { return true }
        var phase = along.truncatingRemainder(dividingBy: period)
        if phase < 0 { phase += period }
        return phase <= dash.on
    }

    private mutating func fill(_ rect: BoardRect, red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        let minX = max(0, Int(rect.x.rounded(.up)))
        let maxX = min(width - 1, Int((rect.x + rect.width).rounded(.down)) - 1)
        let minY = max(0, Int(rect.y.rounded(.up)))
        let maxY = min(height - 1, Int((rect.y + rect.height).rounded(.down)) - 1)
        guard maxX >= minX, maxY >= minY else { return }
        var y = minY
        while y <= maxY {
            var x = minX
            while x <= maxX {
                plot(x, y, red: red, green: green, blue: blue, alpha: alpha)
                x += 1
            }
            y += 1
        }
    }

    private mutating func fillTriangle(_ a: BoardPoint, _ b: BoardPoint, _ c: BoardPoint, red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        let minX = Int((min(a.x, min(b.x, c.x)) - 1).rounded(.down))
        let maxX = Int((max(a.x, max(b.x, c.x)) + 1).rounded(.up))
        let minY = Int((min(a.y, min(b.y, c.y)) - 1).rounded(.down))
        let maxY = Int((max(a.y, max(b.y, c.y)) + 1).rounded(.up))
        var y = minY
        while y <= maxY {
            var x = minX
            while x <= maxX {
                let sample = BoardPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
                if WhiteboardGeometry.inTriangle(sample, a, b, c) {
                    plot(x, y, red: red, green: green, blue: blue, alpha: alpha)
                }
                x += 1
            }
            y += 1
        }
    }

    private mutating func plot(_ x: Int, _ y: Int, red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        guard x >= 0, y >= 0, x < width, y < height, alpha > 0 else { return }
        let index = (y * width + x) * 4
        if alpha == 255 {
            bytes[index] = red
            bytes[index + 1] = green
            bytes[index + 2] = blue
            bytes[index + 3] = 255
            return
        }
        let source = Int(alpha)
        let dest = Int(bytes[index + 3])
        let out = source + dest * (255 - source) / 255
        guard out > 0 else { return }
        bytes[index] = UInt8((Int(red) * source + Int(bytes[index]) * dest * (255 - source) / 255) / out)
        bytes[index + 1] = UInt8((Int(green) * source + Int(bytes[index + 1]) * dest * (255 - source) / 255) / out)
        bytes[index + 2] = UInt8((Int(blue) * source + Int(bytes[index + 2]) * dest * (255 - source) / 255) / out)
        bytes[index + 3] = UInt8(out)
    }
}
