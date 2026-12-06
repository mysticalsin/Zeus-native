import Foundation

/// A clear glass board on the desktop.
///
/// Rectangles, ovals, arrows, freehand ink, text and stickies sit on the glass.
/// The board fill is clear. With no tool armed, a point on empty glass does not take
/// the pointer, so the click reaches whatever is underneath. The tool strip, a mark,
/// and an armed tool on the screen do take it. An armed tool lets the next stroke
/// start on empty glass; finishing that stroke returns empty glass to click-through.
///
/// Points are global desktop points, origin at the bottom left. This type does not
/// open a window, post an event, or read a screen.
public enum GlassTool: String, Equatable, Sendable, CaseIterable {
    case rectangle, ellipse, arrow, ink, text, sticky
}

public struct GlassPoint: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public var isFinite: Bool { x.isFinite && y.isFinite }

    public func offset(dx: Double, dy: Double) -> GlassPoint {
        GlassPoint(x: x + dx, y: y + dy)
    }
}

public struct GlassRect: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var center: GlassPoint { GlassPoint(x: x + width / 2, y: y + height / 2) }

    public func contains(_ point: GlassPoint) -> Bool {
        guard point.isFinite, width > 0, height > 0, x.isFinite, y.isFinite, width.isFinite, height.isFinite else { return false }
        return point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }
}

public struct GlassMark: Equatable, Sendable, Codable, Identifiable {
    public enum Kind: String, Equatable, Sendable, Codable {
        case rectangle, ellipse, arrow, ink, text, sticky
    }

    public var id: Int
    public var kind: Kind
    /// Rectangle, oval and arrow: one corner or the tail. Text and sticky: the origin.
    public var start: GlassPoint
    /// Rectangle, oval and arrow: the opposite corner or the tip. Text and sticky: width and height.
    public var end: GlassPoint
    public var ink: [GlassPoint]
    public var text: String

    public init(id: Int, kind: Kind, start: GlassPoint, end: GlassPoint, ink: [GlassPoint], text: String) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.ink = ink
        self.text = text
    }

    public var bounds: GlassRect {
        switch kind {
        case .text, .sticky:
            return GlassRect(x: start.x, y: start.y, width: max(0, end.x), height: max(0, end.y))
        case .rectangle, .ellipse:
            return GlassRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        case .arrow:
            return GlassBoardEditor.bounds(of: [start, end])
        case .ink:
            return GlassBoardEditor.bounds(of: ink)
        }
    }

    func contains(_ point: GlassPoint) -> Bool {
        guard point.isFinite else { return false }
        switch kind {
        case .rectangle, .text, .sticky:
            let box = bounds
            guard box.width >= 1, box.height >= 1 else { return false }
            return box.contains(point)
        case .ellipse:
            return GlassBoardEditor.ellipseContains(point, bounds: bounds)
        case .arrow:
            return GlassBoardEditor.strokeContains(point, points: [start, end])
        case .ink:
            return GlassBoardEditor.strokeContains(point, points: ink)
        }
    }
}

public struct GlassToolbarButton: Equatable, Sendable {
    public enum Role: Equatable, Sendable {
        case tool(GlassTool)
        case close
    }

    public var role: Role
    public var title: String
    public var rect: GlassRect

    public init(role: Role, title: String, rect: GlassRect) {
        self.role = role
        self.title = title
        self.rect = rect
    }
}

public enum GlassBoardPointer: Equatable, Sendable {
    /// The point is empty glass. The window must not take the click.
    case clickThrough
    /// A mark, the tool strip, or an armed tool took the point.
    case handled
    /// The close control took the point.
    case close
}

/// The board and the tool that is armed. `screens` are the visible desktop rectangles
/// the caller already measured. The menu bar and Dock stay outside those rectangles,
/// so they stay click-through.
public struct GlassBoardEditor: Equatable, Sendable {
    public static let maxMarks = 64
    public static let maxInkPoints = 256
    public static let maxTextCharacters = 80
    public static let maxStickyCharacters = 280
    public static let strokeSlack = 8.0
    public static let buttonSide = 36.0
    public static let buttonGap = 8.0
    public static let toolbarPad = 10.0
    public static let toolbarHeight = 56.0
    public static let toolbarLift = 24.0
    public static let toolbarWidth = Double(GlassTool.allCases.count + 1) * buttonSide
        + Double(GlassTool.allCases.count) * buttonGap
        + 2 * toolbarPad

    public static func backgroundOpacity(reduceTransparency: Bool) -> Double {
        _ = reduceTransparency
        return 0
    }

    public static func shapeFillOpacity(reduceTransparency: Bool) -> Double {
        reduceTransparency ? 0.28 : 0.10
    }

    public static func cardFillOpacity(reduceTransparency: Bool) -> Double {
        reduceTransparency ? 0.96 : 0.78
    }

    public private(set) var marks: [GlassMark] = []
    public private(set) var tool: GlassTool?
    public private(set) var draft: GlassMark?
    private var nextID = 1
    private var gesture: Gesture = .none

    public init() {}

    private enum Gesture: Equatable {
        case none
        case button
        case moving(id: Int, lastX: Double, lastY: Double)
        case drawing
    }

    public var drawnMarks: [GlassMark] {
        var all = marks
        if let draft { all.append(draft) }
        return all
    }

    /// False only where the glass should take the pointer.
    public func ignoresMouseEvents(at point: GlassPoint, screens: [GlassRect]) -> Bool {
        !capturesPointer(at: point, screens: screens)
    }

    public func capturesPointer(at point: GlassPoint, screens: [GlassRect]) -> Bool {
        guard point.isFinite else { return false }
        if toolbarHit(at: point, screens: screens) != nil { return true }
        if tool != nil, screens.contains(where: { $0.contains(point) }) { return true }
        return hitMark(at: point) != nil
    }

    public func hitMark(at point: GlassPoint) -> GlassMark? {
        guard point.isFinite else { return nil }
        return marks.reversed().first { $0.contains(point) }
    }

    public func toolbarFrame(on screen: GlassRect) -> GlassRect {
        let width = min(Self.toolbarWidth, max(0, screen.width))
        let height = min(Self.toolbarHeight, max(0, screen.height))
        let x = screen.x + max(0, (screen.width - width) / 2)
        let y = screen.y + min(Self.toolbarLift, max(0, screen.height - height))
        return GlassRect(x: x, y: y, width: width, height: height)
    }

    public func buttons(on screen: GlassRect) -> [GlassToolbarButton] {
        let bar = toolbarFrame(on: screen)
        let y = bar.y + (bar.height - Self.buttonSide) / 2
        var x = bar.x + Self.toolbarPad
        var buttons: [GlassToolbarButton] = []
        for tool in GlassTool.allCases {
            let rect = GlassRect(x: x, y: y, width: Self.buttonSide, height: Self.buttonSide)
            guard bar.contains(rect.center), rect.maxX <= bar.maxX else { break }
            buttons.append(GlassToolbarButton(role: .tool(tool), title: Self.title(tool), rect: rect))
            x += Self.buttonSide + Self.buttonGap
        }
        let close = GlassRect(x: x, y: y, width: Self.buttonSide, height: Self.buttonSide)
        if bar.contains(close.center), close.maxX <= bar.maxX + 0.001 {
            buttons.append(GlassToolbarButton(role: .close, title: "Close", rect: close))
        }
        return buttons
    }

    /// Tool names, then the kind of each mark. A note's words stay on the glass and are not spoken.
    public func accessibilityLabel(on screen: GlassRect) -> String {
        var parts = buttons(on: screen).map(\.title)
        parts.append(contentsOf: marks.map(Self.markLabel))
        return parts.joined(separator: ", ")
    }

    public static func title(_ tool: GlassTool) -> String {
        switch tool {
        case .rectangle: "Rectangle"
        case .ellipse: "Oval"
        case .arrow: "Arrow"
        case .ink: "Ink"
        case .text: "Text"
        case .sticky: "Sticky"
        }
    }

    public static func arrowHead(from tail: GlassPoint, to tip: GlassPoint, length: Double = 12) -> [GlassPoint] {
        let dx = tip.x - tail.x, dy = tip.y - tail.y
        let span = (dx * dx + dy * dy).squareRoot()
        guard span > 0.001, length.isFinite, length > 0 else { return [tip] }
        let ux = dx / span, uy = dy / span
        let px = -uy, py = ux
        let wing = length * 0.45
        let baseX = tip.x - ux * length, baseY = tip.y - uy * length
        return [
            tip,
            GlassPoint(x: baseX + px * wing, y: baseY + py * wing),
            GlassPoint(x: baseX - px * wing, y: baseY - py * wing),
        ]
    }

    public mutating func pointerDown(at point: GlassPoint, screens: [GlassRect]) -> GlassBoardPointer {
        guard point.isFinite else { return .clickThrough }
        if let hit = toolbarHit(at: point, screens: screens) {
            gesture = .button
            switch hit {
            case .tool(let picked):
                tool = tool == picked ? nil : picked
                draft = nil
                return .handled
            case .close:
                tool = nil
                draft = nil
                return .close
            case .padding:
                return .handled
            }
        }
        if let tool, screens.contains(where: { $0.contains(point) }) {
            guard marks.count < Self.maxMarks else {
                self.tool = nil
                return .handled
            }
            switch tool {
            case .text, .sticky:
                placeCard(tool, at: point, screens: screens)
                self.tool = nil
                gesture = .none
                return .handled
            case .rectangle, .ellipse, .arrow, .ink:
                beginDraft(tool, at: point)
                return .handled
            }
        }
        if let mark = hitMark(at: point) {
            gesture = .moving(id: mark.id, lastX: point.x, lastY: point.y)
            return .handled
        }
        return .clickThrough
    }

    public mutating func pointerDrag(to point: GlassPoint) {
        guard point.isFinite else { return }
        switch gesture {
        case .moving(let id, let lastX, let lastY):
            translate(id, dx: point.x - lastX, dy: point.y - lastY)
            gesture = .moving(id: id, lastX: point.x, lastY: point.y)
        case .drawing:
            updateDraft(to: point)
        case .button, .none:
            break
        }
    }

    public mutating func pointerUp(at point: GlassPoint) {
        _ = point
        if gesture == .drawing {
            commitDraft()
            tool = nil
            draft = nil
        }
        gesture = .none
    }

    public mutating func setText(_ text: String, of id: Int) {
        guard let index = marks.firstIndex(where: { $0.id == id }) else { return }
        switch marks[index].kind {
        case .text:
            marks[index].text = String(text.prefix(Self.maxTextCharacters))
        case .sticky:
            marks[index].text = String(text.prefix(Self.maxStickyCharacters))
        case .rectangle, .ellipse, .arrow, .ink:
            break
        }
    }

    private enum ToolbarHit: Equatable {
        case tool(GlassTool)
        case close
        case padding
    }

    private func toolbarHit(at point: GlassPoint, screens: [GlassRect]) -> ToolbarHit? {
        for screen in screens {
            let bar = toolbarFrame(on: screen)
            guard bar.contains(point) else { continue }
            for button in buttons(on: screen) where button.rect.contains(point) {
                switch button.role {
                case .tool(let tool): return .tool(tool)
                case .close: return .close
                }
            }
            return .padding
        }
        return nil
    }

    private mutating func beginDraft(_ tool: GlassTool, at point: GlassPoint) {
        switch tool {
        case .ink:
            draft = GlassMark(id: 0, kind: .ink, start: point, end: point, ink: [point], text: "")
        case .rectangle, .ellipse, .arrow:
            let kind = tool.markKind
            draft = GlassMark(id: 0, kind: kind, start: point, end: point, ink: [], text: "")
        case .text, .sticky:
            draft = nil
        }
        gesture = .drawing
    }

    private mutating func updateDraft(to point: GlassPoint) {
        guard var draft else { return }
        switch draft.kind {
        case .ink:
            if draft.ink.count < Self.maxInkPoints, let last = draft.ink.last, Self.span(last, point) >= 1.5 {
                draft.ink.append(point)
            }
        case .rectangle, .ellipse, .arrow:
            draft.end = point
        case .text, .sticky:
            break
        }
        self.draft = draft
    }

    private mutating func commitDraft() {
        guard var draft, marks.count < Self.maxMarks else { return }
        switch draft.kind {
        case .rectangle, .ellipse:
            guard abs(draft.end.x - draft.start.x) >= 4, abs(draft.end.y - draft.start.y) >= 4 else { return }
        case .arrow:
            guard Self.span(draft.start, draft.end) >= 4 else { return }
        case .ink:
            guard Self.length(draft.ink) >= 4 else { return }
        case .text, .sticky:
            return
        }
        draft.id = nextID
        nextID += 1
        marks.append(draft)
    }

    private mutating func placeCard(_ tool: GlassTool, at point: GlassPoint, screens: [GlassRect]) {
        guard marks.count < Self.maxMarks else { return }
        let size = tool == .sticky ? GlassPoint(x: 220, y: 160) : GlassPoint(x: 180, y: 44)
        let origin = clamped(point, size: size, screens: screens)
        let text = tool == .sticky ? "Note" : "Text"
        marks.append(GlassMark(id: nextID, kind: tool.markKind, start: origin, end: size, ink: [], text: text))
        nextID += 1
    }

    private func clamped(_ point: GlassPoint, size: GlassPoint, screens: [GlassRect]) -> GlassPoint {
        guard let screen = screens.first(where: { $0.contains(point) }) ?? screens.first else { return point }
        let x = min(max(point.x, screen.x), max(screen.x, screen.maxX - size.x))
        let y = min(max(point.y, screen.y), max(screen.y, screen.maxY - size.y))
        return GlassPoint(x: x, y: y)
    }

    private mutating func translate(_ id: Int, dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite, let index = marks.firstIndex(where: { $0.id == id }) else { return }
        marks[index].start = marks[index].start.offset(dx: dx, dy: dy)
        switch marks[index].kind {
        case .text, .sticky:
            break
        case .ink:
            marks[index].ink = marks[index].ink.map { $0.offset(dx: dx, dy: dy) }
        case .rectangle, .ellipse, .arrow:
            marks[index].end = marks[index].end.offset(dx: dx, dy: dy)
        }
    }

    static func bounds(of points: [GlassPoint]) -> GlassRect {
        let finite = points.filter(\.isFinite)
        guard let first = finite.first else { return GlassRect(x: 0, y: 0, width: 0, height: 0) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in finite.dropFirst() {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        return GlassRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func ellipseContains(_ point: GlassPoint, bounds: GlassRect) -> Bool {
        let rx = bounds.width / 2, ry = bounds.height / 2
        guard rx >= 0.5, ry >= 0.5, point.isFinite else { return false }
        let nx = (point.x - (bounds.x + rx)) / rx
        let ny = (point.y - (bounds.y + ry)) / ry
        return nx * nx + ny * ny <= 1
    }

    static func strokeContains(_ point: GlassPoint, points: [GlassPoint]) -> Bool {
        guard point.isFinite, points.count >= 2, points.allSatisfy(\.isFinite), length(points) >= 1 else { return false }
        for index in 1..<points.count {
            if distance(point, points[index - 1], points[index]) <= strokeSlack { return true }
        }
        return false
    }

    private static func length(_ points: [GlassPoint]) -> Double {
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for index in 1..<points.count { total += span(points[index - 1], points[index]) }
        return total
    }

    private static func span(_ a: GlassPoint, _ b: GlassPoint) -> Double {
        let dx = a.x - b.x, dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func distance(_ point: GlassPoint, _ a: GlassPoint, _ b: GlassPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared <= 0.000_001 { return span(point, a) }
        let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return span(point, GlassPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    private static func markLabel(_ mark: GlassMark) -> String {
        switch mark.kind {
        case .rectangle: "Rectangle"
        case .ellipse: "Oval"
        case .arrow: "Arrow"
        case .ink: "Ink"
        case .text: "Text"
        case .sticky: "Sticky"
        }
    }
}

private extension GlassTool {
    var markKind: GlassMark.Kind {
        switch self {
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .arrow: .arrow
        case .ink: .ink
        case .text: .text
        case .sticky: .sticky
        }
    }
}

/// `zeus://board` shows the glass board. Other Zeus links stay with their own parser.
public enum GlassBoardLink {
    public static func requestsShow(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "zeus",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        var parts = components.path.split(separator: "/").map { $0.lowercased() }
        if let host = components.host?.lowercased(), !host.isEmpty { parts.insert(host, at: 0) }
        return parts.first == "board"
    }
}
