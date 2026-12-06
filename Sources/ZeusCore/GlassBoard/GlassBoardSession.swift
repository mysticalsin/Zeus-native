import Foundation

public enum GlassPhase: Equatable, Sendable {
    case idle
    case armed
    case latent
    case drawing
    case editing
    case moving
    case marquee
    case erasing
}

public struct GlassChromePolicy: Equatable, Sendable {
    public var ignoresMouseEvents: Bool
    public var canBecomeKey: Bool
    public init(ignoresMouseEvents: Bool, canBecomeKey: Bool) {
        self.ignoresMouseEvents = ignoresMouseEvents
        self.canBecomeKey = canBecomeKey
    }
}

public struct GlassA11yElement: Equatable, Sendable {
    public var id: String
    public var label: String
    public var frame: GlassRect
    public init(id: String, label: String, frame: GlassRect) {
        self.id = id
        self.label = label
        self.frame = frame
    }
}

public struct GlassA11yMap: Equatable, Sendable {
    /// Empty glass is out of the accessibility tree. The chip is not.
    public var glassHidden: Bool
    public var chip: [GlassA11yElement]
    public init(glassHidden: Bool, chip: [GlassA11yElement]) {
        self.glassHidden = glassHidden
        self.chip = chip
    }
}

public struct GlassCue: Equatable, Sendable {
    public var markID: String
    public var atMs: Int
    public init(markID: String, atMs: Int) {
        self.markID = markID
        self.atMs = atMs
    }
}

public enum GlassBoardFailure: Error, Equatable, Sendable {
    case emptyStroke
    case collinear
    case oversized
    case executableContent
    case userEditKept
}

/// The glass session: tools, click-through, undo, and the marks that sit on a clear backdrop.
public struct GlassBoardSession: Equatable, Sendable {
    public private(set) var marks: [GlassInkMark] = []
    public private(set) var tool: GlassTool = .select
    public private(set) var style: GlassStrokeStyle = .ink
    public private(set) var phase: GlassPhase = .idle
    public private(set) var editingMarkID: String?
    public private(set) var stayArmed = false
    public private(set) var nextNumber = 1
    public var reducedMotion = false
    public var playheadMs = 0
    public var cues: [GlassCue] = []
    private var gestureOrigin = GlassPoint(x: 0, y: 0)
    private var moveBaseline: [GlassInkMark] = []
    private var movePushed = false
    private var activeID: String?
    private var undoStack: [[GlassInkMark]] = []
    private var redoStack: [[GlassInkMark]] = []

    public init() {}

    public var armedToolID: String? {
        switch phase {
        case .armed, .latent, .drawing, .editing, .moving, .marquee, .erasing:
            return tool.rawValue
        case .idle:
            return nil
        }
    }

    public mutating func hide() {
        finishEditing()
        tool = .select
        phase = .idle
        activeID = nil
    }

    public mutating func show() {
        if phase == .idle { phase = .armed }
    }

    public mutating func selectTool(_ next: GlassTool) {
        finishEditing()
        tool = next
        phase = .armed
        activeID = nil
    }

    public mutating func setStyle(_ next: GlassStrokeStyle) {
        style = next
    }

    public mutating func toggleStayArmed() {
        stayArmed.toggle()
    }

    public mutating func handleKey(_ raw: String) {
        if raw == "q" || raw == "Q" {
            toggleStayArmed()
            return
        }
        if raw == "escape" || raw == "\u{1b}" {
            finishEditing()
            phase = tool.capturesAfterTravel ? .armed : .idle
            return
        }
        if let editingMarkID, let index = marks.firstIndex(where: { $0.id == editingMarkID }) {
            if raw == "backspace" {
                if !marks[index].text.isEmpty { marks[index].text.removeLast() }
            } else if raw.count == 1, !raw.contains("\n") {
                marks[index].text.append(raw)
            }
            return
        }
        if let next = GlassTool.inventory(raw) {
            selectTool(next)
        }
    }

    public mutating func pointerDown(at point: GlassPoint, chip: GlassRect? = nil) {
        if let chip, chip.contains(point) { return }
        if phase == .editing { finishEditing() }
        gestureOrigin = point
        switch tool {
        case .select:
            if let id = topHit(point) {
                selectOnly(id)
                moveBaseline = marks
                movePushed = false
                phase = .moving
            } else {
                phase = .marquee
            }
        case .eraser:
            erase(at: point, first: true)
        case .text, .sticky, .rectangle, .diamond, .ellipse, .triangle, .arrow, .line, .ink:
            phase = .latent
        }
    }

    public mutating func pointerMove(to point: GlassPoint) {
        switch phase {
        case .latent:
            guard point.distance(to: gestureOrigin) >= GlassInkLimits.travelPoints else { return }
            if tool.placesOnMouseUp { return }
            beginShape(at: gestureOrigin)
            extendShape(to: point)
        case .drawing:
            extendShape(to: point)
        case .moving:
            dragSelection(to: point)
        case .erasing:
            erase(at: point, first: false)
        case .marquee, .armed, .idle, .editing:
            break
        }
    }

    public mutating func pointerUp(at point: GlassPoint) {
        switch phase {
        case .latent:
            if tool == .text || tool == .sticky {
                beginText(at: point)
            } else {
                phase = .armed
            }
        case .drawing:
            finishShape()
            releaseTool()
        case .editing:
            finishEditing()
            releaseTool()
        case .moving:
            dragSelection(to: point)
            phase = .armed
            moveBaseline = []
        case .marquee:
            applyMarquee(to: point)
            phase = .armed
        case .erasing:
            phase = .armed
        case .armed, .idle:
            break
        }
    }

    public mutating func undo() {
        editingMarkID = nil
        guard let previous = undoStack.popLast() else {
            dropBlankText()
            return
        }
        redoStack.append(marks)
        marks = previous
        dropBlankText()
        if phase == .editing { phase = .armed }
    }

    public mutating func redo() {
        editingMarkID = nil
        guard let next = redoStack.popLast() else {
            dropBlankText()
            return
        }
        undoStack.append(marks)
        marks = next
        dropBlankText()
        if phase == .editing { phase = .armed }
    }

    public mutating func adopt(_ incoming: [GlassInkMark]) {
        for mark in incoming {
            upsert(mark)
            claim(mark.id)
        }
    }

    public mutating func place(_ mark: GlassInkMark) {
        upsert(mark)
        claim(mark.id)
    }

    public mutating func restore(_ incoming: [GlassInkMark]) {
        marks = incoming
        for mark in incoming { claim(mark.id) }
    }

    public func chromePolicy(at point: GlassPoint, chip: GlassRect) -> GlassChromePolicy {
        let onChip = chip.contains(point)
        switch phase {
        case .editing:
            let onEditor = marks.contains { $0.id == editingMarkID && $0.hit(point) }
            return GlassChromePolicy(ignoresMouseEvents: !onEditor && !onChip, canBecomeKey: true)
        case .drawing, .moving, .erasing:
            return GlassChromePolicy(ignoresMouseEvents: false, canBecomeKey: onChip)
        case .latent, .armed, .idle, .marquee:
            let onInk = topHit(point) != nil
            return GlassChromePolicy(ignoresMouseEvents: !onChip && !onInk, canBecomeKey: onChip)
        }
    }

    public func accessibilityMap(chip: GlassRect) -> GlassA11yMap {
        let sample = GlassPoint(x: chip.minX - 40, y: chip.minY - 40)
        let policy = chromePolicy(at: sample, chip: chip)
        return GlassA11yMap(glassHidden: policy.ignoresMouseEvents, chip: chipElements(in: chip))
    }

    public func scheduledReveal(id: String) -> Double {
        let waiting = cues.contains { $0.markID == id && playheadMs < $0.atMs }
        return waiting ? 0 : 1
    }

    /// Marks whose cue has started, with callouts shifted off their anchor.
    public func presented(in panel: GlassRect) -> [GlassPresentedMark] {
        marks.compactMap { mark in
            guard scheduledReveal(id: mark.id) > 0 else { return nil }
            let frame = mark.role == .callout ? GlassCalloutPlacement.frame(anchor: mark.center, panel: panel) : nil
            return GlassPresentedMark(mark: mark, reveal: 1, calloutFrame: frame)
        }
    }

    public func topHit(_ point: GlassPoint) -> String? {
        for mark in marks.reversed() where mark.hit(point) {
            return mark.id
        }
        return nil
    }

    private func chipElements(in chip: GlassRect) -> [GlassA11yElement] {
        let labels = ["Select", "Rectangle", "Diamond", "Ellipse", "Triangle", "Arrow", "Line", "Ink", "Text", "Sticky", "Eraser", "Done"]
        let width = chip.width / Double(labels.count)
        return labels.enumerated().map { index, label in
            GlassA11yElement(
                id: "chip-\(label.lowercased())",
                label: label,
                frame: GlassRect(x: chip.x + Double(index) * width, y: chip.y, width: width, height: chip.height)
            )
        }
    }

    private mutating func beginShape(at origin: GlassPoint) {
        pushUndo()
        let id = allocateID()
        let mark = GlassInkMark(id: id, kind: tool, points: [origin, origin], style: style)
        marks.append(mark)
        activeID = id
        phase = .drawing
    }

    private mutating func extendShape(to point: GlassPoint) {
        guard let id = activeID, let index = marks.firstIndex(where: { $0.id == id }) else { return }
        if tool == .ink {
            marks[index].points.append(point)
            if marks[index].points.count > GlassInkLimits.maxPoints {
                marks[index].points = GlassInkMark.decimate(marks[index].points, limit: GlassInkLimits.maxPoints)
            }
        } else {
            marks[index].points = [gestureOrigin, point]
        }
    }

    private mutating func finishShape() {
        guard let id = activeID, let index = marks.firstIndex(where: { $0.id == id }) else { return }
        let box = marks[index].bounds
        if tool != .ink && (box.width < GlassInkLimits.minShape && box.height < GlassInkLimits.minShape) {
            marks.remove(at: index)
            if undoStack.last != nil { undoStack.removeLast() }
        }
        activeID = nil
    }

    private mutating func beginText(at point: GlassPoint) {
        pushUndo()
        let id = allocateID()
        let end = GlassPoint(x: point.x + 120, y: point.y + (tool == .sticky ? 88 : 28))
        let mark = GlassInkMark(id: id, kind: tool, points: [point, end], text: "", style: style)
        marks.append(mark)
        editingMarkID = id
        phase = .editing
        activeID = id
    }

    private mutating func finishEditing() {
        guard let id = editingMarkID else {
            if phase == .editing { phase = .armed }
            return
        }
        if let index = marks.firstIndex(where: { $0.id == id }) {
            let blank = marks[index].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && (marks[index].kind == .text || marks[index].kind == .sticky)
            if blank {
                marks.remove(at: index)
                if let last = undoStack.last, !last.contains(where: { $0.id == id }) {
                    undoStack.removeLast()
                }
            }
        }
        editingMarkID = nil
        activeID = nil
        if phase == .editing { phase = .armed }
    }

    private mutating func dropBlankText() {
        marks.removeAll { $0.isBlankText || ($0.kind == .sticky && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.id == editingMarkID) }
    }

    private mutating func dragSelection(to point: GlassPoint) {
        let distance = point.distance(to: gestureOrigin)
        if distance < GlassInkLimits.moveSlop {
            if movePushed {
                marks = moveBaseline
                if !undoStack.isEmpty { undoStack.removeLast() }
                movePushed = false
            }
            return
        }
        if !movePushed {
            undoStack.append(moveBaseline)
            redoStack.removeAll()
            movePushed = true
        }
        let dx = point.x - gestureOrigin.x
        let dy = point.y - gestureOrigin.y
        marks = moveBaseline.map { mark in
            guard mark.selected else { return mark }
            var moved = mark
            moved.points = mark.points.map { GlassPoint(x: $0.x + dx, y: $0.y + dy) }
            return moved
        }
    }

    private mutating func applyMarquee(to point: GlassPoint) {
        let rect = GlassRect.spanning(gestureOrigin, point)
        if rect.width < 1, rect.height < 1 {
            if let id = topHit(point) { selectOnly(id) } else { clearSelection() }
            return
        }
        for index in marks.indices {
            let mark = marks[index]
            if mark.role == .callout {
                marks[index].selected = false
                continue
            }
            switch mark.kind {
            case .diamond, .ellipse, .triangle:
                marks[index].selected = rect.contains(mark.center)
            default:
                marks[index].selected = rect.intersects(mark.bounds)
            }
        }
    }

    private mutating func erase(at point: GlassPoint, first: Bool) {
        let hits = marks.enumerated().filter { $0.element.hit(point) }.map(\.offset)
        guard !hits.isEmpty else {
            if first { phase = .armed }
            return
        }
        if first || phase != .erasing { pushUndo() }
        phase = .erasing
        for index in hits.reversed() {
            if marks[index].id == editingMarkID { editingMarkID = nil }
            marks.remove(at: index)
        }
    }

    private mutating func selectOnly(_ id: String) {
        for index in marks.indices {
            marks[index].selected = marks[index].id == id
        }
    }

    private mutating func clearSelection() {
        for index in marks.indices { marks[index].selected = false }
    }

    private mutating func releaseTool() {
        phase = stayArmed ? .armed : .idle
        if !stayArmed { tool = .select }
    }

    private mutating func pushUndo() {
        undoStack.append(marks)
        redoStack.removeAll()
    }

    private mutating func upsert(_ mark: GlassInkMark) {
        if let index = marks.firstIndex(where: { $0.id == mark.id }) {
            marks[index] = mark
        } else {
            marks.append(mark)
        }
    }

    private mutating func allocateID() -> String {
        let id = "g\(nextNumber)"
        nextNumber += 1
        return id
    }

    private mutating func claim(_ id: String) {
        guard id.hasPrefix("g"), let number = Int(id.dropFirst()), number >= nextNumber else { return }
        nextNumber = number + 1
    }
}

extension GlassRect {
    func intersects(_ other: GlassRect) -> Bool {
        maxX >= other.minX && minX <= other.maxX && maxY >= other.minY && minY <= other.maxY
    }
}

extension GlassInkMark {
    static func decimate(_ points: [GlassPoint], limit: Int) -> [GlassPoint] {
        guard points.count > limit, limit >= 2 else { return points }
        var kept: [GlassPoint] = []
        let last = points.count - 1
        for index in 0..<limit {
            let source = Int((Double(index) / Double(limit - 1) * Double(last)).rounded())
            kept.append(points[min(last, source)])
        }
        return kept
    }
}

public struct GlassPresentedMark: Equatable, Sendable {
    public var mark: GlassInkMark
    public var reveal: Double
    public var calloutFrame: GlassRect?
    public init(mark: GlassInkMark, reveal: Double, calloutFrame: GlassRect?) {
        self.mark = mark
        self.reveal = reveal
        self.calloutFrame = calloutFrame
    }
}

public enum GlassCalloutPlacement {
    public static func frame(anchor: GlassPoint, panel: GlassRect) -> GlassRect {
        let width = 120.0
        let height = 36.0
        let roomOnRight = panel.maxX - anchor.x
        let preferredX = roomOnRight > width + 24 ? anchor.x + 16 : anchor.x - width - 16
        let x = min(max(panel.minX + 8, preferredX), max(panel.minX + 8, panel.maxX - width - 8))
        let y = min(max(panel.minY + 8, anchor.y - height - 8), max(panel.minY + 8, panel.maxY - height - 8))
        return GlassRect(x: x, y: y, width: width, height: height)
    }
}

public enum GlassChipLayout {
    /// Pins the tool chip to the bottom of the visible desktop, above a Dock that has already shrunk that rect.
    public static func frame(panel: GlassRect, visible: GlassRect, contentWidth: Double, contentHeight: Double) -> GlassRect {
        let area = GlassRect.intersection(panel, visible)
        let margin = 12.0
        let width = min(contentWidth, max(0, area.width - margin * 2))
        let height = min(contentHeight, max(0, area.height - margin * 2))
        var y = area.maxY - margin - height
        if y < area.minY + margin { y = area.minY + margin }
        var x = area.minX + (area.width - width) / 2
        if x < area.minX + margin { x = area.minX + margin }
        if x + width > area.maxX - margin { x = max(area.minX + margin, area.maxX - margin - width) }
        return GlassRect(x: x, y: y, width: width, height: height)
    }
}

public enum GlassSceneLink {
    public static func object(for mark: GlassInkMark, panel: GlassRect) throws -> VoiceVisualObject {
        if mark.kind == .sticky || mark.kind == .text {
            try rejectExecutable(mark.text)
        }
        if mark.points.count > GlassInkLimits.maxPoints { throw GlassBoardFailure.oversized }
        switch mark.kind {
        case .ink, .line:
            let points = try normalized(mark.points, panel: panel, minimum: 2)
            try distinct(points)
            return VoiceVisualObject(id: mark.id, revision: 1, owner: .user, scope: .persistent, kind: .path,
                                      points: points, accessibleDescription: mark.kind.rawValue)
        case .arrow:
            let points = try normalized(Array(mark.points.prefix(2)), panel: panel, minimum: 2)
            guard points.count == 2 else { throw GlassBoardFailure.emptyStroke }
            try distinct(points)
            return VoiceVisualObject(id: mark.id, revision: 1, owner: .user, scope: .persistent, kind: .arrow,
                                      points: points, accessibleDescription: "arrow")
        case .triangle:
            guard mark.points.count >= 3 else { throw GlassBoardFailure.emptyStroke }
            try rejectCollinear(mark.points[0], mark.points[1], mark.points[2])
            let points = try normalized(Array(mark.points.prefix(3)), panel: panel, minimum: 3)
            return VoiceVisualObject(id: mark.id, revision: 1, owner: .user, scope: .persistent, kind: .frame,
                                      anchor: anchor(mark.center, panel: panel), points: points,
                                      accessibleDescription: "triangle")
        case .rectangle, .diamond, .ellipse:
            let box = mark.bounds
            if box.width < 0.5 && box.height < 0.5 { throw GlassBoardFailure.emptyStroke }
            return VoiceVisualObject(id: mark.id, revision: 1, owner: .user, scope: .persistent, kind: .frame,
                                      anchor: anchor(mark.center, panel: panel),
                                      accessibleDescription: mark.kind.rawValue)
        case .sticky, .text:
            let text = mark.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw GlassBoardFailure.emptyStroke }
            return VoiceVisualObject(id: mark.id, revision: 1, owner: .user, scope: .persistent, kind: .card,
                                      text: text, accessibleDescription: mark.kind.rawValue)
        case .select, .eraser:
            throw GlassBoardFailure.emptyStroke
        }
    }

    /// A local user stroke. A later assistant patch of that id is refused by the scene reducer.
    public static func commit(_ mark: GlassInkMark, into scene: inout VoiceVisualScene, panel: GlassRect) throws {
        let object = try object(for: mark, panel: panel)
        if let existing = scene.objects[object.id], existing.owner == .assistant {
            throw GlassBoardFailure.userEditKept
        }
        scene.objects[object.id] = object
    }

    private static func normalized(_ points: [GlassPoint], panel: GlassRect, minimum: Int) throws -> [VoiceVisualPoint] {
        guard points.count >= minimum, panel.width > 0, panel.height > 0 else { throw GlassBoardFailure.emptyStroke }
        return points.map { point in
            let u = min(1, max(0, (point.x - panel.minX) / panel.width))
            let v = min(1, max(0, (point.y - panel.minY) / panel.height))
            return VoiceVisualPoint(u: u, v: v)
        }
    }

    private static func distinct(_ points: [VoiceVisualPoint]) throws {
        guard let first = points.first else { throw GlassBoardFailure.emptyStroke }
        if points.allSatisfy({ $0.u == first.u && $0.v == first.v }) { throw GlassBoardFailure.emptyStroke }
    }

    private static func rejectCollinear(_ a: GlassPoint, _ b: GlassPoint, _ c: GlassPoint) throws {
        let area = abs((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y))
        if area < 1 { throw GlassBoardFailure.collinear }
    }

    private static func anchor(_ point: GlassPoint, panel: GlassRect) -> VoiceVisualAnchor {
        VoiceVisualAnchor(kind: .normalized,
                          u: min(1, max(0, (point.x - panel.minX) / panel.width)),
                          v: min(1, max(0, (point.y - panel.minY) / panel.height)))
    }

    private static func rejectExecutable(_ text: String) throws {
        let folded = text.lowercased()
        if folded.contains("://") || folded.contains("javascript:") || folded.contains("<script") || text.contains("\u{0000}") {
            throw GlassBoardFailure.executableContent
        }
    }
}
