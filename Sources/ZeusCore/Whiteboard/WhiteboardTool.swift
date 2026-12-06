import Foundation

/// Drawing tools for a transparent overlay. The overlay host owns the window.
/// These tools only decide which mark the pointer is making.
public enum WhiteboardTool: String, CaseIterable, Codable, Sendable, Equatable, Identifiable {
    case selection
    case rect
    case diamond
    case ellipse
    case arrow
    case line
    case ink
    case text
    case sticky
    case eraser

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .selection: "Selection"
        case .rect: "Rectangle"
        case .diamond: "Diamond"
        case .ellipse: "Ellipse"
        case .arrow: "Arrow"
        case .line: "Line"
        case .ink: "Ink"
        case .text: "Text"
        case .sticky: "Sticky note"
        case .eraser: "Eraser"
        }
    }

    /// SF Symbol name. The palette draws it; this type does not load an asset.
    public var symbol: String {
        switch self {
        case .selection: "cursorarrow"
        case .rect: "rectangle"
        case .diamond: "diamond"
        case .ellipse: "circle"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .ink: "scribble"
        case .text: "textformat"
        case .sticky: "note"
        case .eraser: "eraser"
        }
    }

    public var shortcut: String {
        switch self {
        case .selection: "V"
        case .rect: "R"
        case .diamond: "D"
        case .ellipse: "O"
        case .arrow: "A"
        case .line: "L"
        case .ink: "P"
        case .text: "T"
        case .sticky: "N"
        case .eraser: "E"
        }
    }

    /// Keys from the whiteboard inventory. Q is not a tool; it toggles the armed lock.
    public static func tool(for key: Character) -> WhiteboardTool? {
        switch key {
        case "v", "V", "1": .selection
        case "r", "R", "2": .rect
        case "d", "D", "3": .diamond
        case "o", "O", "4": .ellipse
        case "a", "A", "5": .arrow
        case "l", "L", "6": .line
        case "p", "P", "7": .ink
        case "t", "T", "8": .text
        case "n", "N": .sticky
        case "e", "E", "0": .eraser
        default: nil
        }
    }

    public var drawsMark: Bool {
        switch self {
        case .selection, .eraser: false
        default: true
        }
    }
}

/// The tool surface does not take the pointer until the overlay host asks.
public enum WhiteboardOverlaySurface {
    public static let backdrop = WhiteboardBackdrop.transparent
    public static let capturesPointerByDefault = false
}

public enum WhiteboardBackdrop: String, Sendable, Equatable {
    /// Desktop shows through. Tools never lay down an opaque sheet.
    case transparent
}

public struct InkToolMark: Equatable, Sendable, Identifiable {
    public var id: String
    public var tool: WhiteboardTool
    public var start: InkToolPoint
    public var end: InkToolPoint
    public var points: [InkToolPoint]
    public var style: InkToolStyle
    public var text: String

    public init(
        id: String,
        tool: WhiteboardTool,
        start: InkToolPoint,
        end: InkToolPoint,
        points: [InkToolPoint] = [],
        style: InkToolStyle = InkToolStyle(),
        text: String = ""
    ) {
        self.id = id
        self.tool = tool
        self.start = start
        self.end = end
        self.points = points
        self.style = style
        self.text = String(text.prefix(240))
    }

    public var bounds: InkToolBox {
        switch tool {
        case .ink:
            let samples = points.isEmpty ? [start] : points
            let xs = samples.map(\.x)
            let ys = samples.map(\.y)
            return InkToolBox(
                start: InkToolPoint(x: xs.min() ?? start.x, y: ys.min() ?? start.y),
                end: InkToolPoint(x: xs.max() ?? start.x, y: ys.max() ?? start.y)
            )
        case .text:
            let width = max(12, Double(max(text.count, 1)) * 8)
            return InkToolBox(start: start, end: start.offset(dx: width, dy: 18))
        default:
            return InkToolBox(start: start, end: end)
        }
    }

    public func hit(_ point: InkToolPoint, slop: Double) -> Bool {
        guard point.isFinite else { return false }
        switch tool {
        case .text, .sticky, .rect:
            return bounds.outset(by: slop).contains(point)
        case .ellipse:
            return ellipseContains(point) || outlineDistance(point) <= slop
        case .diamond:
            return diamondContains(point, slop: slop)
        case .ink:
            return polylineDistance(points.isEmpty ? [start] : points, to: point) <= slop
        case .line, .arrow:
            return segmentDistance(start, end, point) <= slop + (tool == .arrow ? 10 : 0)
        case .selection, .eraser:
            return false
        }
    }

    private func ellipseContains(_ point: InkToolPoint) -> Bool {
        let box = bounds
        let rx = box.width / 2
        let ry = box.height / 2
        guard rx > 0.1, ry > 0.1 else { return false }
        let nx = (point.x - (box.minX + box.maxX) / 2) / rx
        let ny = (point.y - (box.minY + box.maxY) / 2) / ry
        return nx * nx + ny * ny <= 1
    }

    private func diamondContains(_ point: InkToolPoint, slop: Double) -> Bool {
        let box = bounds
        let rx = box.width / 2
        let ry = box.height / 2
        guard rx > 0.1, ry > 0.1 else { return false }
        let nx = abs(point.x - (box.minX + box.maxX) / 2) / rx
        let ny = abs(point.y - (box.minY + box.maxY) / 2) / ry
        if nx + ny <= 1 { return true }
        // The box corner sits at L1 distance 2. Keep the slop inside the gap
        // between the diamond edge and that corner, even when the diamond is smaller than the slop.
        let clearance = (rx * ry) / (rx * rx + ry * ry).squareRoot()
        let allowed = min(max(0, slop), clearance * 0.85)
        return diamondOutlineDistance(point) <= allowed
    }

    private func diamondOutlineDistance(_ point: InkToolPoint) -> Double {
        let box = bounds
        let midX = (box.minX + box.maxX) / 2
        let midY = (box.minY + box.maxY) / 2
        let corners = [
            InkToolPoint(x: midX, y: box.minY),
            InkToolPoint(x: box.maxX, y: midY),
            InkToolPoint(x: midX, y: box.maxY),
            InkToolPoint(x: box.minX, y: midY),
        ]
        return polylineDistance(corners + [corners[0]], to: point)
    }

    private func outlineDistance(_ point: InkToolPoint) -> Double {
        let corners = InkToolSketch.ellipse(start, end, reduceMotion: true)
        guard let first = corners.first else { return .infinity }
        return polylineDistance(corners + [first], to: point)
    }
}

/// Pointer session for the ten whiteboard tools. It stores marks. It does not open a window.
public struct WhiteboardToolSession: Sendable {
    public private(set) var tool: WhiteboardTool
    public var style: InkToolStyle
    public var staysArmed: Bool
    public var reduceMotion: Bool
    public private(set) var marks: [InkToolMark]
    public private(set) var selection: [String]
    public private(set) var draft: InkToolMark?
    public private(set) var marquee: InkToolBox?
    public private(set) var editingMarkID: String?

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var accessibilitySummary: String {
        "\(tool.title), \(marks.count) marks on a clear overlay"
    }

    private var nextID = 0
    private var phase = Phase.idle
    private var anchor = InkToolPoint.zero
    private var baselines: [String: Baseline] = [:]
    private var undoStack: [[InkToolMark]] = []
    private var redoStack: [[InkToolMark]] = []
    private var pushedThisGesture = false

    private enum Phase: Equatable, Sendable {
        case idle
        case drawing
        case moving
        case marquee
        case erasing
        case placingText
    }

    private struct Baseline: Sendable {
        var start: InkToolPoint
        var end: InkToolPoint
        var points: [InkToolPoint]
    }

    public init(tool: WhiteboardTool = .ink, style: InkToolStyle = InkToolStyle(), staysArmed: Bool = true) {
        self.tool = tool
        self.style = style
        self.staysArmed = staysArmed
        self.reduceMotion = false
        self.marks = []
        self.selection = []
        self.draft = nil
        self.marquee = nil
        self.editingMarkID = nil
    }

    public mutating func selectTool(_ tool: WhiteboardTool) {
        cancelGesture()
        if editingMarkID != nil { finishEditing(commit: true) }
        self.tool = tool
    }

    /// Returns true when the key changed the session.
    public mutating func handleKey(_ key: Character) -> Bool {
        if key == "q" || key == "Q", editingMarkID == nil, phase == .idle {
            staysArmed.toggle()
            return true
        }
        if let tool = WhiteboardTool.tool(for: key), editingMarkID == nil, phase == .idle {
            selectTool(tool)
            return true
        }
        if key == "\u{1b}" {
            if phase != .idle {
                cancelGesture()
                return true
            }
            if editingMarkID != nil {
                finishEditing(commit: true)
                return true
            }
            return false
        }
        if let id = editingMarkID, let index = marks.firstIndex(where: { $0.id == id }) {
            if key == "\n" || key == "\r" {
                finishEditing(commit: true)
                return true
            }
            if key == "\u{7f}" || key == "\u{8}" {
                if !marks[index].text.isEmpty { marks[index].text.removeLast() }
                return true
            }
            if key.isLetter || key.isNumber || key == " " || key.isPunctuation {
                guard marks[index].text.count < 240 else { return true }
                marks[index].text.append(key)
                return true
            }
        }
        if key == "\u{7f}" || key == "\u{8}" {
            deleteSelection()
            return true
        }
        return false
    }

    public mutating func begin(_ point: InkToolPoint) {
        guard point.isFinite, phase == .idle else { return }
        anchor = point
        pushedThisGesture = false
        switch tool {
        case .selection:
            if let hit = topHit(point) {
                if !selection.contains(hit) { selection = [hit] }
                rememberBaselines()
                phase = .moving
            } else {
                selection = []
                marquee = InkToolBox(start: point, end: point)
                phase = .marquee
            }
        case .eraser:
            phase = .erasing
            erase(at: point)
        case .text:
            phase = .placingText
            placeText(at: point)
        case .sticky, .rect, .diamond, .ellipse, .arrow, .line, .ink:
            var mark = InkToolMark(id: makeID(), tool: tool, start: point, end: point, style: style)
            if tool == .ink { mark.points = [point] }
            draft = mark
            phase = .drawing
        }
    }

    public mutating func move(_ point: InkToolPoint) {
        guard point.isFinite else { return }
        switch phase {
        case .drawing:
            guard var mark = draft else { return }
            if mark.tool == .ink {
                if mark.points.count < 1_500, let last = mark.points.last, last.distance(to: point) >= 1.25 {
                    mark.points.append(point)
                }
            } else {
                mark.end = point
            }
            draft = mark
        case .moving:
            let dx = point.x - anchor.x
            let dy = point.y - anchor.y
            if (dx * dx + dy * dy).squareRoot() < 2 {
                if pushedThisGesture {
                    marks = baselineMarks()
                    if undoStack.last == marks { undoStack.removeLast() }
                    pushedThisGesture = false
                }
                return
            }
            if !pushedThisGesture {
                pushUndo(baselineMarks())
                pushedThisGesture = true
            }
            for index in marks.indices where selection.contains(marks[index].id) {
                guard let base = baselines[marks[index].id] else { continue }
                marks[index].start = base.start.offset(dx: dx, dy: dy)
                marks[index].end = base.end.offset(dx: dx, dy: dy)
                marks[index].points = base.points.map { $0.offset(dx: dx, dy: dy) }
            }
        case .marquee:
            marquee?.end = point
        case .erasing:
            erase(at: point)
        case .placingText:
            guard let id = editingMarkID, let index = marks.firstIndex(where: { $0.id == id }), marks[index].text.isEmpty else { return }
            marks[index].start = point
            marks[index].end = point
        case .idle:
            break
        }
    }

    public mutating func end(_ point: InkToolPoint) {
        if point.isFinite { move(point) }
        switch phase {
        case .drawing:
            commitDraft()
        case .marquee:
            if let marquee {
                selection = marks.filter { selected($0, by: marquee) }.map(\.id)
            }
            self.marquee = nil
        case .placingText:
            finishEditing(commit: true)
        case .moving, .erasing, .idle:
            break
        }
        baselines = [:]
        phase = .idle
        if !staysArmed, tool != .selection {
            tool = .selection
        }
    }

    public mutating func cancelGesture() {
        if phase == .moving, !pushedThisGesture {
            // The marks still match the baselines.
        } else if phase == .moving {
            marks = baselineMarks()
            if pushedThisGesture, undoStack.last == marks { undoStack.removeLast() }
        }
        if phase == .placingText {
            finishEditing(commit: true)
        }
        draft = nil
        marquee = nil
        baselines = [:]
        pushedThisGesture = false
        phase = .idle
    }

    public mutating func commitText(_ text: String) {
        guard let id = editingMarkID, let index = marks.firstIndex(where: { $0.id == id }) else { return }
        marks[index].text = String(text.prefix(240))
        finishEditing(commit: true)
    }

    public mutating func clearSelection() {
        selection = []
    }

    public mutating func deleteSelection() {
        guard !selection.isEmpty else { return }
        pushUndo(marks)
        marks.removeAll { selection.contains($0.id) }
        if let editingMarkID, !marks.contains(where: { $0.id == editingMarkID }) {
            self.editingMarkID = nil
        }
        selection = []
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(marks)
        marks = previous
        selection = []
        editingMarkID = nil
        draft = nil
        removeEmptyTextMarks()
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(marks)
        marks = next
        selection = []
        editingMarkID = nil
        draft = nil
        removeEmptyTextMarks()
    }

    public func renderCommands() -> [WhiteboardDrawCommand] {
        WhiteboardToolRender.commands(
            marks: marks,
            draft: draft,
            marquee: marquee,
            selection: selection,
            reduceMotion: reduceMotion
        )
    }

    private mutating func placeText(at point: InkToolPoint) {
        if editingMarkID != nil { finishEditing(commit: true) }
        pushUndo(marks)
        pushedThisGesture = true
        let mark = InkToolMark(id: makeID(), tool: .text, start: point, end: point, style: style)
        marks.append(mark)
        selection = [mark.id]
        editingMarkID = mark.id
    }

    private mutating func commitDraft() {
        guard var mark = draft else { return }
        draft = nil
        if mark.tool == .ink {
            guard !mark.points.isEmpty else { return }
        } else if mark.tool == .sticky {
            let box = InkToolBox(start: mark.start, end: mark.end)
            if box.width < InkToolSketch.minimumShape || box.height < InkToolSketch.minimumShape {
                mark.end = mark.start.offset(dx: 140, dy: 100)
            }
        } else {
            let box = InkToolBox(start: mark.start, end: mark.end)
            guard box.width >= InkToolSketch.minimumShape || box.height >= InkToolSketch.minimumShape else { return }
        }
        pushUndo(marks)
        marks.append(mark)
        if marks.count > 400 { marks.removeFirst(marks.count - 400) }
        selection = [mark.id]
        if mark.tool == .sticky || mark.tool == .text {
            editingMarkID = mark.id
        }
    }

    private mutating func erase(at point: InkToolPoint) {
        let slop = max(8, style.weight * 2)
        let hit = marks.contains { $0.hit(point, slop: slop) }
        guard hit else { return }
        if !pushedThisGesture {
            pushUndo(marks)
            pushedThisGesture = true
        }
        marks.removeAll { $0.hit(point, slop: slop) }
        selection.removeAll { id in !marks.contains { $0.id == id } }
        if let editingMarkID, !marks.contains(where: { $0.id == editingMarkID }) {
            self.editingMarkID = nil
        }
    }

    private func topHit(_ point: InkToolPoint) -> String? {
        let slop = max(6, style.weight)
        return marks.reversed().first { $0.hit(point, slop: slop) }?.id
    }

    private mutating func finishEditing(commit: Bool) {
        guard let id = editingMarkID, let index = marks.firstIndex(where: { $0.id == id }) else {
            editingMarkID = nil
            return
        }
        if commit, marks[index].tool == .text, marks[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            marks.remove(at: index)
            if undoStack.last == marks { undoStack.removeLast() }
            selection.removeAll { $0 == id }
        }
        editingMarkID = nil
    }

    private mutating func rememberBaselines() {
        baselines = [:]
        for mark in marks where selection.contains(mark.id) {
            baselines[mark.id] = Baseline(start: mark.start, end: mark.end, points: mark.points)
        }
    }

    private func baselineMarks() -> [InkToolMark] {
        marks.map { mark in
            guard let base = baselines[mark.id] else { return mark }
            var copy = mark
            copy.start = base.start
            copy.end = base.end
            copy.points = base.points
            return copy
        }
    }

    private mutating func pushUndo(_ snapshot: [InkToolMark]) {
        undoStack.append(snapshot)
        if undoStack.count > 40 { undoStack.removeFirst(undoStack.count - 40) }
        redoStack.removeAll()
    }

    private mutating func makeID() -> String {
        nextID += 1
        return "w\(nextID)"
    }

    private func boxesIntersect(_ a: InkToolBox, _ b: InkToolBox) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }

    /// A diamond or ellipse is not selected by a click on its box corner.
    private func selected(_ mark: InkToolMark, by marquee: InkToolBox) -> Bool {
        guard boxesIntersect(mark.bounds, marquee) else { return false }
        switch mark.tool {
        case .diamond, .ellipse:
            if marquee.width < 1, marquee.height < 1 {
                return mark.hit(marquee.start, slop: max(6, mark.style.weight))
            }
            let center = InkToolPoint(
                x: (mark.bounds.minX + mark.bounds.maxX) / 2,
                y: (mark.bounds.minY + mark.bounds.maxY) / 2
            )
            return marquee.contains(center)
        default:
            return true
        }
    }

    private mutating func removeEmptyTextMarks() {
        let empty = marks.filter {
            $0.tool == .text && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.map(\.id)
        guard !empty.isEmpty else { return }
        marks.removeAll { empty.contains($0.id) }
        selection.removeAll { empty.contains($0) }
        if let editingMarkID, empty.contains(editingMarkID) {
            self.editingMarkID = nil
        }
    }
}

private extension InkToolBox {
    func outset(by amount: Double) -> InkToolBox {
        InkToolBox(
            start: InkToolPoint(x: minX - amount, y: minY - amount),
            end: InkToolPoint(x: maxX + amount, y: maxY + amount)
        )
    }
}

private func segmentDistance(_ a: InkToolPoint, _ b: InkToolPoint, _ point: InkToolPoint) -> Double {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let lengthSquared = dx * dx + dy * dy
    guard lengthSquared > 0.0001 else { return point.distance(to: a) }
    let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
    return point.distance(to: InkToolPoint(x: a.x + dx * t, y: a.y + dy * t))
}

private func polylineDistance(_ points: [InkToolPoint], to point: InkToolPoint) -> Double {
    guard let first = points.first else { return .infinity }
    if points.count == 1 { return point.distance(to: first) }
    var best = Double.infinity
    for index in 1..<points.count {
        best = min(best, segmentDistance(points[index - 1], points[index], point))
    }
    return best
}
