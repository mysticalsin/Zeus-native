import Foundation

/// Sticky ink on a clear glass board.
///
/// Shapes, arrows, freehand ink, and stickies sit on a panel whose fill stays
/// clear. The sticky's letters are a warm near-black ink. A light halo sits
/// under them so they stay readable when the desktop shows through the wash.
/// Reduce Transparency drops the halo and raises the wash. The board fill
/// stays clear either way. This type does not open a window or read a screen.
public enum StickyGlassInk {
    public struct RGBA: Equatable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double
        public var alpha: Double

        public init(red: Double, green: Double, blue: Double, alpha: Double) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }
    }

    /// Warm paper. 140/255 lets the desktop show through.
    public static let washAlpha = 140.0 / 255.0
    /// Reduce Transparency raises the wash. It does not frost the board.
    public static let solidWashAlpha = 0.96
    public static let minimumContrast = 4.5
    public static let haloWidth = 7.0
    public static let coreWidth = 2.5

    /// Near-black warm ink. The glyph itself stays opaque.
    public static let ink = RGBA(red: 28.0 / 255.0, green: 24.0 / 255.0, blue: 20.0 / 255.0, alpha: 1)
    public static let washColor = RGBA(red: 1, green: 236.0 / 255.0, blue: 196.0 / 255.0, alpha: washAlpha)
    public static let haloColor = RGBA(red: 1, green: 1, blue: 1, alpha: 0.92)
    public static let white = RGBA(red: 1, green: 1, blue: 1, alpha: 1)
    public static let black = RGBA(red: 0, green: 0, blue: 0, alpha: 1)

    public static func boardOpacity(reduceTransparency: Bool) -> Double {
        _ = reduceTransparency
        return 0
    }

    /// Shapes stay hollow, so the glass inside a box or oval stays clear.
    public static func shapeFillOpacity(reduceTransparency: Bool) -> Double {
        _ = reduceTransparency
        return 0
    }

    public static func wash(reduceTransparency: Bool) -> RGBA {
        var color = washColor
        color.alpha = reduceTransparency ? solidWashAlpha : washAlpha
        return color
    }

    /// Nil when Reduce Transparency is on. The raised wash carries the ink then.
    public static func halo(reduceTransparency: Bool) -> RGBA? {
        reduceTransparency ? nil : haloColor
    }

    /// The color directly behind a sticky glyph: the halo over the wash over the desktop.
    public static func glyphBacking(reduceTransparency: Bool, underlay: RGBA) -> RGBA {
        let paper = composite(wash(reduceTransparency: reduceTransparency), over: underlay)
        guard let halo = halo(reduceTransparency: reduceTransparency) else { return paper }
        return composite(halo, over: paper)
    }

    public static func inkContrast(reduceTransparency: Bool, underlay: RGBA) -> Double {
        contrast(ink, against: glyphBacking(reduceTransparency: reduceTransparency, underlay: underlay))
    }

    public static func composite(_ source: RGBA, over destination: RGBA) -> RGBA {
        let outAlpha = source.alpha + destination.alpha * (1 - source.alpha)
        func channel(_ sourceChannel: Double, _ destinationChannel: Double) -> Double {
            guard outAlpha > 0 else { return 0 }
            return (sourceChannel * source.alpha + destinationChannel * destination.alpha * (1 - source.alpha)) / outAlpha
        }
        return RGBA(
            red: channel(source.red, destination.red),
            green: channel(source.green, destination.green),
            blue: channel(source.blue, destination.blue),
            alpha: outAlpha
        )
    }

    /// WCAG relative contrast. 21 is black on white.
    public static func contrast(_ foreground: RGBA, against background: RGBA) -> Double {
        let lighter = max(luminance(foreground), luminance(background))
        let darker = min(luminance(foreground), luminance(background))
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// Recorded samples when Reduce Motion is on. Otherwise one midpoint is added on each span.
    public static func strokeSamples(_ points: [StickyGlassPoint], reduceMotion: Bool) -> [StickyGlassPoint] {
        guard !reduceMotion, points.count >= 2, points.allSatisfy(\.isFinite) else { return points }
        var samples = [points[0]]
        for index in 1..<points.count {
            let previous = points[index - 1]
            let next = points[index]
            samples.append(StickyGlassPoint(x: (previous.x + next.x) / 2, y: (previous.y + next.y) / 2))
            samples.append(next)
        }
        return samples
    }

    private static func luminance(_ color: RGBA) -> Double {
        func linear(_ channel: Double) -> Double {
            let value = min(max(channel, 0), 1)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }
}

public enum StickyGlassTool: String, Equatable, Sendable, CaseIterable {
    case rectangle, oval, arrow, ink, sticky
}

public struct StickyGlassPoint: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public var isFinite: Bool { x.isFinite && y.isFinite }

    public func offset(dx: Double, dy: Double) -> StickyGlassPoint {
        StickyGlassPoint(x: x + dx, y: y + dy)
    }
}

public struct StickyGlassRect: Equatable, Sendable, Codable {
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
    public var center: StickyGlassPoint { StickyGlassPoint(x: x + width / 2, y: y + height / 2) }

    public func contains(_ point: StickyGlassPoint) -> Bool {
        guard point.isFinite, width > 0, height > 0, x.isFinite, y.isFinite, width.isFinite, height.isFinite else { return false }
        return point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }
}

public struct StickyGlassMark: Equatable, Sendable, Codable, Identifiable {
    public enum Kind: String, Equatable, Sendable, Codable {
        case rectangle, oval, arrow, ink, sticky
    }

    public var id: Int
    public var kind: Kind
    public var start: StickyGlassPoint
    public var end: StickyGlassPoint
    public var ink: [StickyGlassPoint]
    public var text: String

    public init(id: Int, kind: Kind, start: StickyGlassPoint, end: StickyGlassPoint, ink: [StickyGlassPoint], text: String) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.ink = ink
        self.text = text
    }

    public var bounds: StickyGlassRect {
        switch kind {
        case .sticky:
            return StickyGlassRect(x: start.x, y: start.y, width: max(0, end.x), height: max(0, end.y))
        case .rectangle, .oval:
            return StickyGlassRect(x: min(start.x, end.x), y: min(start.y, end.y),
                                   width: abs(end.x - start.x), height: abs(end.y - start.y))
        case .arrow:
            return StickyGlassEditor.bounds(of: [start, end])
        case .ink:
            return StickyGlassEditor.bounds(of: ink)
        }
    }

    func contains(_ point: StickyGlassPoint) -> Bool {
        guard point.isFinite else { return false }
        switch kind {
        case .rectangle, .sticky:
            let box = bounds
            guard box.width >= 1, box.height >= 1 else { return false }
            return box.contains(point)
        case .oval:
            return StickyGlassEditor.ovalContains(point, bounds: bounds)
        case .arrow:
            return StickyGlassEditor.strokeContains(point, points: [start, end])
        case .ink:
            return StickyGlassEditor.strokeContains(point, points: ink)
        }
    }
}

public struct StickyGlassButton: Equatable, Sendable {
    public enum Role: Equatable, Sendable {
        case tool(StickyGlassTool)
        case close
    }

    public var role: Role
    public var title: String
    public var rect: StickyGlassRect

    public init(role: Role, title: String, rect: StickyGlassRect) {
        self.role = role
        self.title = title
        self.rect = rect
    }
}

public enum StickyGlassPointer: Equatable, Sendable {
    case clickThrough
    case handled
    case close
}

/// The board. Points are global desktop points, origin at the bottom left.
/// `screens` are visible desktop rectangles the caller already measured.
/// The menu bar and the Dock stay outside those rectangles.
public struct StickyGlassEditor: Equatable, Sendable {
    public static let maxMarks = 64
    public static let maxInkPoints = 256
    public static let maxStickyCharacters = 280
    public static let minimumSpan = 4.0
    public static let strokeSlack = 8.0
    public static let buttonSide = 36.0
    public static let buttonGap = 8.0
    public static let toolbarPad = 10.0
    public static let toolbarHeight = 56.0
    public static let toolbarLift = 24.0
    /// A mark this large on both axes is a sheet over the glass, and is refused.
    public static let sheetFraction = 0.98
    public static let toolbarWidth = Double(StickyGlassTool.allCases.count + 1) * buttonSide
        + Double(StickyGlassTool.allCases.count) * buttonGap
        + 2 * toolbarPad

    public private(set) var marks: [StickyGlassMark] = []
    public private(set) var tool: StickyGlassTool?
    public private(set) var draft: StickyGlassMark?
    private var nextID = 1
    private var gesture: Gesture = .none

    public init() {}

    private enum Gesture: Equatable {
        case none
        case button
        case moving(id: Int, lastX: Double, lastY: Double)
        case drawing
    }

    public var drawnMarks: [StickyGlassMark] {
        var all = marks
        if let draft { all.append(draft) }
        return all
    }

    public var bufferIsClear: Bool {
        marks.isEmpty && draft == nil && StickyGlassInk.boardOpacity(reduceTransparency: false) == 0
    }

    public func ignoresMouseEvents(at point: StickyGlassPoint, screens: [StickyGlassRect]) -> Bool {
        !capturesPointer(at: point, screens: screens)
    }

    public func capturesPointer(at point: StickyGlassPoint, screens: [StickyGlassRect]) -> Bool {
        guard point.isFinite else { return false }
        if toolbarHit(at: point, screens: screens) != nil { return true }
        if tool != nil, screens.contains(where: { $0.contains(point) }) { return true }
        return hitMark(at: point) != nil
    }

    public func hitMark(at point: StickyGlassPoint) -> StickyGlassMark? {
        guard point.isFinite else { return nil }
        return marks.reversed().first { $0.contains(point) }
    }

    public func toolbarFrame(on screen: StickyGlassRect) -> StickyGlassRect {
        let width = min(Self.toolbarWidth, max(0, screen.width))
        let height = min(Self.toolbarHeight, max(0, screen.height))
        let x = screen.x + max(0, (screen.width - width) / 2)
        let y = screen.y + min(Self.toolbarLift, max(0, screen.height - height))
        return StickyGlassRect(x: x, y: y, width: width, height: height)
    }

    public func buttons(on screen: StickyGlassRect) -> [StickyGlassButton] {
        let bar = toolbarFrame(on: screen)
        let y = bar.y + (bar.height - Self.buttonSide) / 2
        var x = bar.x + Self.toolbarPad
        var buttons: [StickyGlassButton] = []
        for tool in StickyGlassTool.allCases {
            let rect = StickyGlassRect(x: x, y: y, width: Self.buttonSide, height: Self.buttonSide)
            guard bar.contains(rect.center), rect.maxX <= bar.maxX else { break }
            buttons.append(StickyGlassButton(role: .tool(tool), title: Self.title(tool), rect: rect))
            x += Self.buttonSide + Self.buttonGap
        }
        let close = StickyGlassRect(x: x, y: y, width: Self.buttonSide, height: Self.buttonSide)
        if bar.contains(close.center), close.maxX <= bar.maxX + 0.001 {
            buttons.append(StickyGlassButton(role: .close, title: "Close", rect: close))
        }
        return buttons
    }

    /// Tool names, then the kind of each mark. A sticky's words stay on the glass.
    public func accessibilityLabel(on screen: StickyGlassRect) -> String {
        var parts = buttons(on: screen).map(\.title)
        parts.append(contentsOf: marks.map(Self.markLabel))
        return parts.joined(separator: ", ")
    }

    public static func title(_ tool: StickyGlassTool) -> String {
        switch tool {
        case .rectangle: "Rectangle"
        case .oval: "Oval"
        case .arrow: "Arrow"
        case .ink: "Ink"
        case .sticky: "Sticky"
        }
    }

    public static func arrowHead(from tail: StickyGlassPoint, to tip: StickyGlassPoint, length: Double = 12) -> [StickyGlassPoint] {
        let dx = tip.x - tail.x, dy = tip.y - tail.y
        let span = (dx * dx + dy * dy).squareRoot()
        guard span > 0.001, length.isFinite, length > 0 else { return [tip] }
        let ux = dx / span, uy = dy / span
        let px = -uy, py = ux
        let wing = length * 0.45
        let baseX = tip.x - ux * length, baseY = tip.y - uy * length
        return [
            tip,
            StickyGlassPoint(x: baseX + px * wing, y: baseY + py * wing),
            StickyGlassPoint(x: baseX - px * wing, y: baseY - py * wing),
        ]
    }

    public mutating func pointerDown(at point: StickyGlassPoint, screens: [StickyGlassRect]) -> StickyGlassPointer {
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
            case .sticky:
                placeSticky(at: point, screens: screens)
                self.tool = nil
                gesture = .none
                return .handled
            case .rectangle, .oval, .arrow, .ink:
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

    public mutating func pointerDrag(to point: StickyGlassPoint) {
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

    public mutating func pointerUp(at point: StickyGlassPoint, screens: [StickyGlassRect]) {
        _ = point
        if gesture == .drawing {
            commitDraft(screens: screens)
            tool = nil
            draft = nil
        }
        gesture = .none
    }

    public mutating func setText(_ text: String, of id: Int) {
        guard let index = marks.firstIndex(where: { $0.id == id }), marks[index].kind == .sticky else { return }
        marks[index].text = String(text.prefix(Self.maxStickyCharacters))
    }

    public mutating func clear() {
        marks = []
        draft = nil
        tool = nil
        gesture = .none
    }

    private enum ToolbarHit: Equatable {
        case tool(StickyGlassTool)
        case close
        case padding
    }

    private func toolbarHit(at point: StickyGlassPoint, screens: [StickyGlassRect]) -> ToolbarHit? {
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

    private mutating func beginDraft(_ tool: StickyGlassTool, at point: StickyGlassPoint) {
        switch tool {
        case .ink:
            draft = StickyGlassMark(id: 0, kind: .ink, start: point, end: point, ink: [point], text: "")
        case .rectangle, .oval, .arrow:
            draft = StickyGlassMark(id: 0, kind: tool.markKind, start: point, end: point, ink: [], text: "")
        case .sticky:
            draft = nil
        }
        gesture = .drawing
    }

    private mutating func updateDraft(to point: StickyGlassPoint) {
        guard var draft else { return }
        switch draft.kind {
        case .ink:
            if draft.ink.count < Self.maxInkPoints, let last = draft.ink.last, Self.span(last, point) >= 1.5 {
                draft.ink.append(point)
            }
        case .rectangle, .oval, .arrow:
            draft.end = point
        case .sticky:
            break
        }
        self.draft = draft
    }

    private mutating func commitDraft(screens: [StickyGlassRect]) {
        guard var draft, marks.count < Self.maxMarks else { return }
        switch draft.kind {
        case .rectangle, .oval:
            guard abs(draft.end.x - draft.start.x) >= Self.minimumSpan,
                  abs(draft.end.y - draft.start.y) >= Self.minimumSpan else { return }
            if coversSheet(draft.bounds, screens: screens) { return }
        case .arrow:
            guard Self.span(draft.start, draft.end) >= Self.minimumSpan else { return }
        case .ink:
            guard Self.length(draft.ink) >= Self.minimumSpan else { return }
        case .sticky:
            return
        }
        draft.id = nextID
        nextID += 1
        marks.append(draft)
    }

    private func coversSheet(_ bounds: StickyGlassRect, screens: [StickyGlassRect]) -> Bool {
        guard let screen = screens.first else { return false }
        return bounds.width >= screen.width * Self.sheetFraction && bounds.height >= screen.height * Self.sheetFraction
    }

    private mutating func placeSticky(at point: StickyGlassPoint, screens: [StickyGlassRect]) {
        guard marks.count < Self.maxMarks else { return }
        let size = StickyGlassPoint(x: 220, y: 160)
        let origin = clamped(point, size: size, screens: screens)
        marks.append(StickyGlassMark(id: nextID, kind: .sticky, start: origin, end: size, ink: [], text: "Note"))
        nextID += 1
    }

    private func clamped(_ point: StickyGlassPoint, size: StickyGlassPoint, screens: [StickyGlassRect]) -> StickyGlassPoint {
        guard let screen = screens.first(where: { $0.contains(point) }) ?? screens.first else { return point }
        let x = min(max(point.x, screen.x), max(screen.x, screen.maxX - size.x))
        let y = min(max(point.y, screen.y), max(screen.y, screen.maxY - size.y))
        return StickyGlassPoint(x: x, y: y)
    }

    private mutating func translate(_ id: Int, dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite, let index = marks.firstIndex(where: { $0.id == id }) else { return }
        marks[index].start = marks[index].start.offset(dx: dx, dy: dy)
        switch marks[index].kind {
        case .sticky:
            break
        case .ink:
            marks[index].ink = marks[index].ink.map { $0.offset(dx: dx, dy: dy) }
        case .rectangle, .oval, .arrow:
            marks[index].end = marks[index].end.offset(dx: dx, dy: dy)
        }
    }

    static func bounds(of points: [StickyGlassPoint]) -> StickyGlassRect {
        let finite = points.filter(\.isFinite)
        guard let first = finite.first else { return StickyGlassRect(x: 0, y: 0, width: 0, height: 0) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in finite.dropFirst() {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        return StickyGlassRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func ovalContains(_ point: StickyGlassPoint, bounds: StickyGlassRect) -> Bool {
        let rx = bounds.width / 2, ry = bounds.height / 2
        guard rx >= 0.5, ry >= 0.5, point.isFinite else { return false }
        let nx = (point.x - (bounds.x + rx)) / rx
        let ny = (point.y - (bounds.y + ry)) / ry
        return nx * nx + ny * ny <= 1
    }

    static func strokeContains(_ point: StickyGlassPoint, points: [StickyGlassPoint]) -> Bool {
        guard point.isFinite, points.count >= 2, points.allSatisfy(\.isFinite), length(points) >= 1 else { return false }
        for index in 1..<points.count {
            if distance(point, points[index - 1], points[index]) <= strokeSlack { return true }
        }
        return false
    }

    private static func length(_ points: [StickyGlassPoint]) -> Double {
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for index in 1..<points.count { total += span(points[index - 1], points[index]) }
        return total
    }

    private static func span(_ a: StickyGlassPoint, _ b: StickyGlassPoint) -> Double {
        let dx = a.x - b.x, dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func distance(_ point: StickyGlassPoint, _ a: StickyGlassPoint, _ b: StickyGlassPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared <= 0.000_001 { return span(point, a) }
        let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return span(point, StickyGlassPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    private static func markLabel(_ mark: StickyGlassMark) -> String {
        switch mark.kind {
        case .rectangle: "Rectangle"
        case .oval: "Oval"
        case .arrow: "Arrow"
        case .ink: "Ink"
        case .sticky: "Sticky"
        }
    }
}

private extension StickyGlassTool {
    var markKind: StickyGlassMark.Kind {
        switch self {
        case .rectangle: .rectangle
        case .oval: .oval
        case .arrow: .arrow
        case .ink: .ink
        case .sticky: .sticky
        }
    }
}
