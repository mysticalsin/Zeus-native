import Foundation

/// A transparent whiteboard slab on one display.
///
/// Explain-draw marks (ring, arrow, ink, card) land here when the spoken
/// explanation is a diagram, not a sheet of paper. The board fill stays clear.
/// Empty glass does not take a click. A capturing tool stays armed until the
/// pointer travels four points. Cue time is the cue's `atMs`. This type does
/// not open a window, play speech, or measure a display.
public struct ClearGlassPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct ClearGlassFrame: Equatable, Sendable {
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

    public func contains(_ point: ClearGlassPoint) -> Bool {
        point.x >= x && point.y >= y && point.x <= maxX && point.y <= maxY
    }
}

/// Display-local coordinates, top-left origin, y down.
/// `minX` and `minY` are the AppKit origin of that display so a host can place the slab.
public struct ClearGlassDisplay: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public var visibleX: Double
    public var visibleY: Double
    public var visibleWidth: Double
    public var visibleHeight: Double
    public var minX: Double
    public var minY: Double

    public init(width: Double, height: Double, visibleX: Double, visibleY: Double,
                visibleWidth: Double, visibleHeight: Double, minX: Double = 0, minY: Double = 0) {
        self.width = width
        self.height = height
        self.visibleX = visibleX
        self.visibleY = visibleY
        self.visibleWidth = visibleWidth
        self.visibleHeight = visibleHeight
        self.minX = minX
        self.minY = minY
    }
}

public struct ClearGlassMark: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case ring, arrow, ink, card
    }

    public var id: String
    public var kind: Kind
    public var points: [ClearGlassPoint]
    public var radius: Double
    public var boxWidth: Double
    public var boxHeight: Double
    public var text: String
    public var sentence: Int
    public var dueMs: Int
    public var reveal: Double
    public var owner: VoiceVisualOwner
    /// Explain marks and stickies do not click, type, or send.
    public var performsAction: Bool

    public init(id: String, kind: Kind, points: [ClearGlassPoint], radius: Double = 0,
                boxWidth: Double = 0, boxHeight: Double = 0, text: String = "",
                sentence: Int = 0, dueMs: Int = 0, reveal: Double = 0,
                owner: VoiceVisualOwner = .assistant, performsAction: Bool = false) {
        self.id = id
        self.kind = kind
        self.points = points
        self.radius = radius
        self.boxWidth = boxWidth
        self.boxHeight = boxHeight
        self.text = text
        self.sentence = sentence
        self.dueMs = dueMs
        self.reveal = reveal
        self.owner = owner
        self.performsAction = performsAction
    }
}

public enum ClearGlassTool: String, Equatable, Sendable {
    case none, select, pen, text
}

public struct ClearGlassPointer: Equatable, Sendable {
    public var tool: ClearGlassTool
    public var armed: Bool
    public var anchor: ClearGlassPoint?
    public var travel: Double
    public var strokeOpen: Bool
    public var ignoresMouse: Bool
    public var hitID: String?
    public var placedText: String?

    public init(tool: ClearGlassTool = .none, armed: Bool = false, anchor: ClearGlassPoint? = nil,
                travel: Double = 0, strokeOpen: Bool = false, ignoresMouse: Bool = true,
                hitID: String? = nil, placedText: String? = nil) {
        self.tool = tool
        self.armed = armed
        self.anchor = anchor
        self.travel = travel
        self.strokeOpen = strokeOpen
        self.ignoresMouse = ignoresMouse
        self.hitID = hitID
        self.placedText = placedText
    }
}

/// The app shows this board. The core type does not open a window.
@MainActor
public protocol ClearGlassPresenting: AnyObject {
    func show(_ board: ClearGlassBoard)
    func hide()
}

public struct ClearGlassBoard: Equatable, Sendable {
    public static let canvasWidth = 1280.0
    public static let canvasHeight = 720.0
    public static let margin = 24.0
    public static let travelPoints = 4.0
    public static let sentenceMilliseconds = 1_000
    public static let minimumSlabWidth = 160.0
    public static let minimumSlabHeight = 120.0
    /// The board itself is clear. A card wash is a mark, not this fill.
    public static let fillOpacity = 0.0

    public var display: ClearGlassDisplay
    public var slab: ClearGlassFrame
    public var marks: [ClearGlassMark]
    public var token: String
    public var closedByOwner: Bool
    public var pointer: ClearGlassPointer

    public init() {
        display = ClearGlassDisplay(width: 0, height: 0, visibleX: 0, visibleY: 0, visibleWidth: 0, visibleHeight: 0)
        slab = ClearGlassFrame(x: 0, y: 0, width: 0, height: 0)
        marks = []
        token = ""
        closedByOwner = false
        pointer = ClearGlassPointer()
    }

    public var fillOpacity: Double { Self.fillOpacity }

    public static func slab(on display: ClearGlassDisplay) -> ClearGlassFrame {
        let left = display.visibleX + margin
        let top = display.visibleY + margin
        let right = display.visibleX + display.visibleWidth - margin
        let bottom = display.visibleY + display.visibleHeight - margin
        let width = right - left
        let height = bottom - top
        guard width >= minimumSlabWidth, height >= minimumSlabHeight,
              width.isFinite, height.isFinite else {
            return ClearGlassFrame(x: 0, y: 0, width: 0, height: 0)
        }
        return ClearGlassFrame(x: left, y: top, width: width, height: height)
    }

    public func presentedMarks() -> [ClearGlassMark] {
        guard !closedByOwner else { return [] }
        return marks.filter { $0.reveal > 0 && $0.performsAction == false }
    }

    /// A sheet that covers the slab is not painted. The fill stays clear.
    public func refusesFill(_ frame: ClearGlassFrame) -> Bool {
        guard slab.width > 0, slab.height > 0 else { return true }
        let covers = frame.x <= slab.x + 0.5 && frame.y <= slab.y + 0.5
            && frame.maxX >= slab.maxX - 0.5 && frame.maxY >= slab.maxY - 0.5
        return covers
    }

    public mutating func eraseMarks() {
        marks = []
    }

    public mutating func closeByOwner() {
        guard !token.isEmpty else { return }
        closedByOwner = true
    }

    /// A person's note. A URL, an empty string, or a point outside the slab is refused.
    @discardableResult
    public mutating func lockUserSticky(id: String, text: String, at point: ClearGlassPoint) -> Bool {
        guard slab.width > 0, id.count > 0, id.count <= VoiceVisualLimits.maxIdLength else { return false }
        guard slab.contains(point) else { return false }
        guard let cleaned = Self.note(text) else { return false }
        let mark = ClearGlassMark(
            id: id, kind: .card, points: [point], boxWidth: 180, boxHeight: 72,
            text: cleaned, sentence: 0, dueMs: 0, reveal: 1, owner: .user, performsAction: false)
        marks.removeAll { $0.id == id }
        marks.append(mark)
        return true
    }

    /// Talk-draw marks for one explanation. A closed board ignores the same token.
    /// User marks stay. A wire object with `owner: user` is not this path.
    @discardableResult
    public mutating func adoptDraw(_ draw: TalkDraw, token: String, display: ClearGlassDisplay, playheadMs: Int,
                                   dueMs: [Int: Int] = [:]) -> Bool {
        guard open(token) else { return false }
        self.display = display
        slab = Self.slab(on: display)
        let projected = Self.project(draw, into: slab, playheadMs: playheadMs, dueMs: dueMs)
        let locked = marks.filter { $0.owner == .user }
        let taken = Set(locked.map(\.id))
        marks = locked + projected.filter { !taken.contains($0.id) }
        return true
    }

    /// The local explain plan, using each cue's `atMs` as the moment that mark may show.
    @discardableResult
    public mutating func adoptTurn(_ turn: VoiceVisualExplainTurn, token: String, display: ClearGlassDisplay,
                                   playheadMs: Int) -> Bool {
        adoptDraw(turn.overlay, token: token, display: display, playheadMs: playheadMs, dueMs: Self.dueMilliseconds(turn))
    }

    /// A cue upsert that names `owner: user` does not become a user mark.
    public static func markFromWire(_ object: VoiceVisualObject, sentence: Int, index: Int,
                                    slab: ClearGlassFrame, playheadMs: Int) -> ClearGlassMark? {
        guard object.owner == .assistant else { return nil }
        let drawPoint = Self.canvasPoint(for: object)
        let mark = TalkDraw.Mark(shape: drawPoint, at: sentence)
        return projectOne(mark, index: index, into: slab, playheadMs: playheadMs, dueMs: max(0, sentence) * sentenceMilliseconds)
    }

    public mutating func arm(_ tool: ClearGlassTool) {
        pointer.tool = tool
        pointer.armed = tool == .pen || tool == .text || tool == .select
        pointer.anchor = nil
        pointer.travel = 0
        pointer.strokeOpen = false
        pointer.hitID = nil
        pointer.placedText = nil
        pointer.ignoresMouse = true
    }

    /// Mouse-down on empty glass does not start a stroke and does not accept the click.
    public mutating func pointerDown(at point: ClearGlassPoint) {
        let hit = selectHit(at: point)
        pointer.anchor = point
        pointer.travel = 0
        pointer.strokeOpen = false
        pointer.hitID = hit
        pointer.placedText = nil
        pointer.ignoresMouse = hit == nil
    }

    public mutating func pointerMove(to point: ClearGlassPoint) {
        guard let anchor = pointer.anchor else { return }
        let travel = Self.span(point.x - anchor.x, point.y - anchor.y)
        pointer.travel = travel
        if pointer.tool == .pen, pointer.armed, travel >= Self.travelPoints {
            pointer.strokeOpen = true
            pointer.ignoresMouse = false
        }
    }

    /// A click that does not travel stays armed. Text is placed on mouse-up.
    public mutating func pointerUp(text: String? = nil) {
        if pointer.tool == .text, pointer.armed, !pointer.strokeOpen, pointer.travel < Self.travelPoints,
           let anchor = pointer.anchor, slab.contains(anchor), let note = Self.note(text ?? "") {
            pointer.placedText = note
        }
        if pointer.tool == .pen, pointer.travel < Self.travelPoints {
            pointer.strokeOpen = false
            pointer.ignoresMouse = pointer.hitID == nil
        }
    }

    private mutating func open(_ token: String) -> Bool {
        guard !token.isEmpty else { return false }
        if token == self.token, closedByOwner { return false }
        if token != self.token {
            self.token = token
            closedByOwner = false
            pointer = ClearGlassPointer()
        }
        return true
    }

    private func selectHit(at point: ClearGlassPoint) -> String? {
        guard pointer.tool == .select, pointer.armed else { return nil }
        for mark in marks.reversed() where mark.reveal > 0 {
            if mark.owner == .user, mark.kind == .card, cardContains(mark, point) { return mark.id }
            if mark.kind == .ink, nearStroke(mark.points, point) { return mark.id }
        }
        return nil
    }

    private func cardContains(_ mark: ClearGlassMark, _ point: ClearGlassPoint) -> Bool {
        guard let origin = mark.points.first else { return false }
        let frame = ClearGlassFrame(x: origin.x, y: origin.y, width: mark.boxWidth, height: mark.boxHeight)
        return frame.contains(point)
    }

    private func nearStroke(_ points: [ClearGlassPoint], _ point: ClearGlassPoint) -> Bool {
        guard points.count >= 2 else { return false }
        for index in points.indices.dropFirst() {
            if distance(point, toSegment: points[index - 1], points[index]) <= 8 { return true }
        }
        return false
    }

    private func distance(_ point: ClearGlassPoint, toSegment start: ClearGlassPoint, _ end: ClearGlassPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = dx * dx + dy * dy
        guard length > 0 else { return Self.span(point.x - start.x, point.y - start.y) }
        let t = min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / length))
        return Self.span(point.x - (start.x + t * dx), point.y - (start.y + t * dy))
    }

    private static func span(_ dx: Double, _ dy: Double) -> Double {
        (dx * dx + dy * dy).squareRoot()
    }

    public static func dueMilliseconds(_ turn: VoiceVisualExplainTurn) -> [Int: Int] {
        var due: [Int: Int] = [:]
        for event in turn.events {
            guard let cue = event.cue else { continue }
            let beat = turn.phrases.firstIndex { $0.id == cue.phraseId } ?? 0
            if let existing = due[beat] {
                due[beat] = min(existing, cue.atMs)
            } else {
                due[beat] = cue.atMs
            }
        }
        return due
    }

    static func project(_ draw: TalkDraw, into slab: ClearGlassFrame, playheadMs: Int, dueMs: [Int: Int]) -> [ClearGlassMark] {
        guard slab.width > 0, slab.height > 0 else { return [] }
        var marks: [ClearGlassMark] = []
        for (index, mark) in draw.marks.enumerated() {
            let due = dueMs[mark.at] ?? mark.at * sentenceMilliseconds
            if let projected = projectOne(mark, index: index, into: slab, playheadMs: playheadMs, dueMs: due) {
                marks.append(projected)
            }
        }
        return marks
    }

    static func projectOne(_ mark: TalkDraw.Mark, index: Int, into slab: ClearGlassFrame,
                           playheadMs: Int, dueMs: Int) -> ClearGlassMark? {
        guard slab.width > 0 else { return nil }
        let scaleX = slab.width / canvasWidth
        let scaleY = slab.height / canvasHeight
        func map(_ point: TalkDraw.Point) -> ClearGlassPoint? {
            guard point.x.isFinite, point.y.isFinite,
                  point.x >= 0, point.y >= 0, point.x <= canvasWidth, point.y <= canvasHeight else { return nil }
            return ClearGlassPoint(x: slab.x + point.x * scaleX, y: slab.y + point.y * scaleY)
        }
        let reveal = playheadMs >= dueMs ? 1.0 : 0.0
        switch mark.shape {
        case .ring(let center, let radius):
            guard radius.isFinite, radius > 0, let mapped = map(center) else { return nil }
            return ClearGlassMark(id: "explain-\(index)-ring", kind: .ring, points: [mapped],
                                  radius: radius * min(scaleX, scaleY), sentence: mark.at, dueMs: dueMs,
                                  reveal: reveal, performsAction: false)
        case .arrow(let from, let to):
            guard let start = map(from), let end = map(to), start != end else { return nil }
            return ClearGlassMark(id: "explain-\(index)-arrow", kind: .arrow, points: [start, end],
                                  sentence: mark.at, dueMs: dueMs, reveal: reveal, performsAction: false)
        case .ink(let points):
            let mapped = points.compactMap(map)
            guard mapped.count >= 2, mapped.count == points.count else { return nil }
            return ClearGlassMark(id: "explain-\(index)-ink", kind: .ink, points: mapped,
                                  sentence: mark.at, dueMs: dueMs, reveal: reveal, performsAction: false)
        case .card(let origin, let text):
            guard let mapped = map(origin), !text.isEmpty else { return nil }
            return ClearGlassMark(id: "explain-\(index)-card", kind: .card, points: [mapped],
                                  boxWidth: 220 * scaleX, boxHeight: 72 * scaleY, text: text,
                                  sentence: mark.at, dueMs: dueMs, reveal: reveal, performsAction: false)
        }
    }

    static func canvasPoint(for object: VoiceVisualObject) -> TalkDraw.Shape {
        let width = canvasWidth
        let height = canvasHeight
        func point(_ u: Double, _ v: Double) -> TalkDraw.Point {
            TalkDraw.Point(x: min(max(u, 0), 1) * width, y: min(max(v, 0), 1) * height)
        }
        switch object.kind {
        case .arrow, .connector:
            let points = object.points ?? []
            if points.count >= 2 {
                return .arrow(from: point(points[0].u, points[0].v), to: point(points[1].u, points[1].v))
            }
            return .ring(center: point(0.34, 0.46), radius: 28)
        case .path, .underline:
            let points = (object.points ?? []).map { point($0.u, $0.v) }
            if points.count >= 2 { return .ink(points) }
            return .ring(center: point(0.34, 0.46), radius: 28)
        case .label, .badge, .pill, .card:
            return .card(origin: point(0.18, 0.22), text: String((object.text ?? object.accessibleDescription).prefix(TalkDraw.maxTextCharacters)))
        case .ring, .point, .frame, .highlight, .chart, .image, .box, .sphere, .cylinder, .cone, .plane:
            return .ring(center: point(0.34, 0.46), radius: 28)
        }
    }

    static func note(_ raw: String) -> String? {
        let trimmed = trim(raw)
        guard !trimmed.isEmpty, trimmed.count <= VoiceVisualLimits.maxTextLength else { return nil }
        let folded = trimmed.lowercased()
        if folded.contains("://") || folded.hasPrefix("http") { return nil }
        return trimmed
    }

    private static func trim(_ raw: String) -> String {
        let blanks: Set<Character> = [" ", "\t", "\n", "\r"]
        var text = raw
        while let first = text.first, blanks.contains(first) { text.removeFirst() }
        while let last = text.last, blanks.contains(last) { text.removeLast() }
        return text
    }
}
