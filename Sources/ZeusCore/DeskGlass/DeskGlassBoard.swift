import Foundation

/// Zeus's own desktop board: hollow shapes, arrows, freehand ink, and stickies on a clear buffer.
///
/// The glass is the desktop showing through. A stroke does not capture the pointer until it
/// travels, a full-canvas sheet is refused, and a sticky is a translucent card. Move, resize,
/// nudge, undo, and edge connectors sit on that same buffer. Nothing here is taken from another
/// product's source.
public enum DeskGlassMetrics {
    public static let travel: Double = 4
    public static let restore: Double = 2
    public static let stickyWash: Double = 140.0 / 255.0
    public static let panelLevel: Int = 25
    public static let weightHitTarget: Double = 28
    public static let selectionRing = "#1B3A4B"
    public static let maxPoints = 64
    public static let snap: Double = 6
    public static let headLength: Double = 16
    public static let headHalf: Double = 7
    public static let bowCap: Double = 6
}

public struct DeskPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct DeskSize: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct DeskRect: Equatable, Sendable {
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

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var center: DeskPoint { DeskPoint(x: x + width / 2, y: y + height / 2) }

    public func contains(_ point: DeskPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func offset(dx: Double, dy: Double) -> DeskRect {
        DeskRect(x: x + dx, y: y + dy, width: width, height: height)
    }
}

public enum DeskTool: String, CaseIterable, Sendable {
    case select, box, oval, diamond, arrow, pen, note, eraser

    public var title: String {
        switch self {
        case .select: "Select"
        case .box: "Box"
        case .oval: "Oval"
        case .diamond: "Diamond"
        case .arrow: "Arrow"
        case .pen: "Pen"
        case .note: "Note"
        case .eraser: "Eraser"
        }
    }

    public var draws: Bool {
        switch self {
        case .box, .oval, .diamond, .arrow, .pen: true
        case .select, .note, .eraser: false
        }
    }
}

public enum DeskWeight: String, CaseIterable, Sendable {
    case fine, medium, bold
    public var points: Double {
        switch self {
        case .fine: 2
        case .medium: 4
        case .bold: 8
        }
    }
    public var title: String {
        switch self {
        case .fine: "Fine"
        case .medium: "Medium"
        case .bold: "Bold"
        }
    }
}

public enum DeskSwatch: String, CaseIterable, Sendable {
    case ink, clay, leaf, sea, amber, white
    public var hex: String {
        switch self {
        case .ink: "#243044"
        case .clay: "#C46B4A"
        case .leaf: "#3E7A62"
        case .sea: "#3A6F8F"
        case .amber: "#C4923A"
        case .white: "#FFFFFF"
        }
    }
    public var title: String { rawValue }
}

public enum DeskPattern: String, Equatable, Sendable {
    case solid, dashed, dotted

    public var mark: Double {
        switch self {
        case .solid: 0
        case .dashed: 2.2
        case .dotted: 1
        }
    }

    public var gap: Double {
        switch self {
        case .solid: 0
        case .dashed: 2.4
        case .dotted: 2.5
        }
    }

    public func dash(width: Double) -> [Double] {
        guard self != .solid else { return [] }
        return [width * mark, width * gap]
    }
}

public struct DeskStyle: Equatable, Sendable {
    public var swatch: DeskSwatch
    public var weight: DeskWeight
    public var pattern: DeskPattern
    public init(swatch: DeskSwatch = .ink, weight: DeskWeight = .fine, pattern: DeskPattern = .solid) {
        self.swatch = swatch
        self.weight = weight
        self.pattern = pattern
    }
    public var hex: String { swatch.hex }
    public var width: Double { weight.points }
}

public enum DeskShapeKind: String, Equatable, Sendable { case box, oval, diamond }

public struct DeskShape: Equatable, Sendable {
    public var id: String
    public var kind: DeskShapeKind
    public var rect: DeskRect
    public var style: DeskStyle
    public var z: Int
}

public struct DeskArrow: Equatable, Sendable {
    public var id: String
    public var start: DeskPoint
    public var end: DeskPoint
    public var fromId: String?
    public var toId: String?
    public var style: DeskStyle
    public var z: Int
}

public struct DeskInk: Equatable, Sendable {
    public var id: String
    public var points: [DeskPoint]
    public var style: DeskStyle
    public var z: Int
}

public struct DeskSticky: Equatable, Sendable {
    public var id: String
    public var rect: DeskRect
    public var text: String
    public var swatch: DeskSwatch
    public var editing: Bool
    public var z: Int
}

public enum DeskMark: Equatable, Sendable, Identifiable {
    case shape(DeskShape)
    case arrow(DeskArrow)
    case ink(DeskInk)
    case sticky(DeskSticky)

    public var id: String {
        switch self {
        case .shape(let mark): mark.id
        case .arrow(let mark): mark.id
        case .ink(let mark): mark.id
        case .sticky(let mark): mark.id
        }
    }

    public var z: Int {
        switch self {
        case .shape(let mark): mark.z
        case .arrow(let mark): mark.z
        case .ink(let mark): mark.z
        case .sticky(let mark): mark.z
        }
    }
}

public enum DeskMonitor: String, Equatable, Sendable { case local, global }

public enum DeskRoute: String, Equatable, Sendable { case passThrough, capture }

public enum DeskCoverRole: String, Equatable, Sendable {
    case clear, outline, shaft, head, ink, gap, sticky, fold, selection
}

public struct DeskCoverage: Equatable, Sendable {
    public var alpha: Double
    public var role: DeskCoverRole
    public static let clear = DeskCoverage(alpha: 0, role: .clear)
}

public struct DeskStickyLayout: Equatable, Sendable {
    public var textRect: DeskRect
    public var fold: [DeskPoint]
    public var shown: String
    public var wash: Double
}

public struct DeskChipControl: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var frame: DeskRect
    public var tool: DeskTool?
    public var weight: DeskWeight?
    public var swatch: DeskSwatch?
    public var isPill: Bool
    public var selected: Bool
}

public struct DeskAccessTarget: Equatable, Sendable {
    public var id: String
    public var included: Bool
    public var isGlass: Bool
    public var isPill: Bool
}

public enum DeskCommand: Equatable, Sendable {
    case toolSlot(Int)
    case nudge(dx: Double, dy: Double, shift: Bool)
    case delete
    case undo
    case duplicate
    case forward
}

public struct DeskPanelFlags: Equatable, Sendable {
    public var isOpaque: Bool
    public init() { self.isOpaque = false }
    public mutating func assignOpacity(_ opaque: Bool) { isOpaque = opaque }
}

public struct DeskRenderStroke: Equatable, Sendable, Identifiable {
    public var id: String
    public var points: [DeskPoint]
    public var closed: Bool
    public var filled: Bool
    public var hex: String
    public var width: Double
    public var dash: [Double]
    public var alpha: Double
}

public struct DeskRenderCard: Equatable, Sendable, Identifiable {
    public var id: String
    public var rect: DeskRect
    public var fold: [DeskPoint]
    public var hex: String
    public var alpha: Double
    public var text: String
    public var textRect: DeskRect
    public var editing: Bool
}

public struct DeskGlassSession: Sendable {
    public var canvas: DeskSize
    public var dockHeight: Double
    public var tool: DeskTool
    public var swatch: DeskSwatch
    public var weight: DeskWeight
    public var pattern: DeskPattern
    public var reduceMotion: Bool
    public var reduceTransparency: Bool
    public var playheadMs: Int
    public private(set) var marks: [DeskMark]
    public private(set) var selection: String?
    public private(set) var isArmed: Bool
    public private(set) var lastMonitor: DeskMonitor?
    public let panelFlags: DeskPanelFlags
    public var backdropAlpha: Double { 0 }
    public var paintedWhite: Bool { false }

    private var nextSerial = 1
    private var claimed: Set<String> = []
    private var revealAt: [String: Int] = [:]
    private var undoStack: [DeskSnapshot] = []
    private var gesture: DeskGesture?
    private var zCounter = 1

    public init(canvas: DeskSize = DeskSize(width: 1440, height: 900), dockHeight: Double = 0) {
        self.canvas = canvas
        self.dockHeight = dockHeight
        self.tool = .select
        self.swatch = .ink
        self.weight = .fine
        self.pattern = .solid
        self.reduceMotion = false
        self.reduceTransparency = false
        self.playheadMs = 0
        self.marks = []
        self.selection = nil
        self.isArmed = false
        self.lastMonitor = nil
        self.panelFlags = DeskPanelFlags()
    }

    public var editing: Bool {
        marks.contains { if case .sticky(let note) = $0 { note.editing } else { false } }
    }

    public var editorCanBeKey: Bool { editing }

    public var style: DeskStyle { DeskStyle(swatch: swatch, weight: weight, pattern: pattern) }

    public static func admitsTriangle(_ a: DeskPoint, _ b: DeskPoint, _ c: DeskPoint) -> Bool {
        let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        return abs(area) > 0.5
    }

    public static func isURL(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.contains("://") || trimmed.hasPrefix("www.")
    }

    public mutating func adopt(_ ids: [String]) {
        for id in ids {
            claimed.insert(id)
            if let number = Self.serial(id), number >= nextSerial { nextSerial = number + 1 }
        }
    }

    public mutating func choose(_ tool: DeskTool) {
        dropEmptyStickies()
        self.tool = tool
    }

    public mutating func scheduleReveal(of id: String, atMs: Int) {
        revealAt[id] = atMs
    }

    public func revealedIDs(playheadMs: Int) -> Set<String> {
        Set(marks.map(\.id).filter { playheadMs >= (revealAt[$0] ?? 0) })
    }

    public func shape(_ id: String) -> DeskShape? {
        for mark in marks {
            if case .shape(let shape) = mark, shape.id == id { return shape }
        }
        return nil
    }

    public func arrow(_ id: String) -> DeskArrow? {
        for mark in marks {
            if case .arrow(let arrow) = mark, arrow.id == id { return arrow }
        }
        return nil
    }

    public func sticky(_ id: String) -> DeskSticky? {
        for mark in marks {
            if case .sticky(let note) = mark, note.id == id { return note }
        }
        return nil
    }

    public func route(at point: DeskPoint) -> DeskRoute {
        if let control = control(at: point) { return control.isPill ? .passThrough : .capture }
        if handleHit(point) != nil { return .capture }
        if let mark = hit(point), visible(mark) {
            if case .sticky = mark { return .capture }
            if tool == .select || tool == .eraser || tool == .note { return .capture }
        }
        return .passThrough
    }

    public func hoverCaptures(_ point: DeskPoint) -> Bool { route(at: point) == .capture }

    public mutating func pointerDown(at point: DeskPoint, monitor: DeskMonitor) -> DeskRoute {
        lastMonitor = monitor
        if control(at: point)?.isPill == true { return .passThrough }
        if control(at: point) != nil { return .capture }
        let outsideEditor = editingSticky()?.rect.contains(point) != true
        if outsideEditor { dropEmptyStickies() }
        if let id = handleHit(point) {
            gesture = .resize(id: id, origin: point, snapshot: snapshot())
            selection = id
            return .capture
        }
        if let mark = hit(point), visible(mark) {
            switch tool {
            case .eraser:
                pushUndo()
                remove(mark.id)
                return .capture
            case .select:
                selection = mark.id
                gesture = .move(id: mark.id, origin: point, snapshot: snapshot())
                return .capture
            case .note:
                if case .sticky(var note) = mark {
                    note.editing = true
                    replace(note)
                    selection = note.id
                    return .capture
                }
            case .box, .oval, .diamond, .arrow, .pen:
                break
            }
        }
        if tool == .note {
            gesture = .place(origin: point)
            isArmed = true
            return .passThrough
        }
        if tool.draws {
            gesture = .draw(tool: tool, origin: point, current: point, samples: [point])
            isArmed = true
            return .passThrough
        }
        selection = nil
        return .passThrough
    }

    public mutating func pointerMove(to point: DeskPoint) -> DeskRoute {
        guard var live = gesture else { return route(at: point) }
        switch live {
        case .draw(let tool, let origin, _, var samples):
            let traveled = distance(origin, point) >= DeskGlassMetrics.travel
            if traveled {
                if samples.last.map({ distance($0, point) >= 1.5 }) ?? true { samples.append(point) }
                live = .draw(tool: tool, origin: origin, current: point, samples: samples)
                gesture = live
                return .capture
            }
            return .passThrough
        case .move(let id, let origin, let snapshot):
            let traveled = distance(origin, point) >= DeskGlassMetrics.travel
            if traveled {
                marks = snapshot.marks
                translate(id, by: point.x - origin.x, dy: point.y - origin.y, snap: true)
                gesture = .move(id: id, origin: origin, snapshot: snapshot)
                return .capture
            }
            return .capture
        case .resize(let id, let origin, let snapshot):
            marks = snapshot.marks
            resize(id, from: origin, to: point)
            gesture = .resize(id: id, origin: origin, snapshot: snapshot)
            return .capture
        case .place:
            return .passThrough
        }
    }

    public mutating func pointerUp(at point: DeskPoint) -> DeskRoute {
        guard let live = gesture else { return route(at: point) }
        gesture = nil
        switch live {
        case .draw(let tool, let origin, _, let samples):
            guard distance(origin, point) >= DeskGlassMetrics.travel else {
                isArmed = true
                return .passThrough
            }
            commitDraw(tool, samples: samples, end: point)
            return .capture
        case .move(let id, let origin, let snapshot):
            let traveled = distance(origin, point)
            if traveled <= DeskGlassMetrics.restore || traveled < DeskGlassMetrics.travel {
                marks = snapshot.marks
                selection = id
                return .capture
            }
            undoStack.append(snapshot)
            return .capture
        case .resize(_, _, let snapshot):
            undoStack.append(snapshot)
            return .capture
        case .place(let origin):
            guard distance(origin, point) < DeskGlassMetrics.travel else { return .passThrough }
            placeSticky(at: point)
            return .passThrough
        }
    }

    @discardableResult
    public mutating func setText(_ text: String, of id: String) -> Bool {
        guard var note = sticky(id) else { return false }
        if Self.isURL(text) {
            remove(id)
            return false
        }
        note.text = text
        note.editing = true
        replace(note)
        return true
    }

    public mutating func finishEditing() {
        dropEmptyStickies()
        for index in marks.indices {
            if case .sticky(var note) = marks[index] {
                note.editing = false
                marks[index] = .sticky(note)
            }
        }
    }

    @discardableResult
    public mutating func perform(_ command: DeskCommand) -> Bool {
        switch command {
        case .undo:
            return undo()
        case .toolSlot, .nudge, .delete, .duplicate, .forward:
            if editing { return false }
        }
        switch command {
        case .toolSlot(let slot):
            guard let tool = Self.tool(slot: slot) else { return false }
            choose(tool)
            return true
        case .nudge(let dx, let dy, let shift):
            guard let id = selection else { return false }
            let step = shift ? 8.0 : 1.0
            pushUndo()
            translate(id, by: dx * step, dy: dy * step, snap: false)
            return true
        case .delete:
            guard let id = selection else { return false }
            pushUndo()
            remove(id)
            selection = nil
            return true
        case .duplicate:
            return duplicateSelection()
        case .forward:
            guard let id = selection, let index = index(of: id) else { return false }
            pushUndo()
            marks[index] = raising(marks[index])
            return true
        case .undo:
            return false
        }
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        marks = previous.marks
        selection = previous.selection
        nextSerial = previous.nextSerial
        claimed = previous.claimed
        revealAt = previous.revealAt
        zCounter = previous.zCounter
        return true
    }

    public func coverage(at point: DeskPoint) -> DeskCoverage {
        let ordered = marks.sorted { $0.z > $1.z }
        for mark in ordered where visible(mark) {
            if let hit = cover(mark, at: point) { return hit }
        }
        return .clear
    }

    public func stickyLayout(_ id: String) -> DeskStickyLayout? {
        guard let note = sticky(id) else { return nil }
        return layout(note)
    }

    public func chipFrame() -> DeskRect {
        let size = chipSize()
        let visibleBottom = canvas.height - dockHeight
        let y = visibleBottom - size.height - 12
        let x = max(8, (canvas.width - size.width) / 2)
        return DeskRect(x: x, y: max(8, y), width: size.width, height: size.height)
    }

    public func chipControls() -> [DeskChipControl] {
        let chip = chipFrame()
        var controls: [DeskChipControl] = []
        var cursor = chip.minX + 8
        let toolY = chip.minY + 8
        for tool in DeskTool.allCases {
            let frame = DeskRect(x: cursor, y: toolY, width: 36, height: 36)
            controls.append(DeskChipControl(id: "tool-\(tool.rawValue)", title: tool.title, frame: frame,
                                            tool: tool, weight: nil, swatch: nil, isPill: false, selected: self.tool == tool))
            cursor += 42
        }
        let pill = DeskRect(x: cursor + 8, y: toolY + 7, width: 64, height: 22)
        controls.append(DeskChipControl(id: "pill-clear", title: "Clear", frame: pill, tool: nil, weight: nil,
                                        swatch: nil, isPill: true, selected: false))
        var weightX = chip.minX + 8
        let weightY = toolY + 36 + 6
        for weight in DeskWeight.allCases {
            let frame = DeskRect(x: weightX, y: weightY, width: DeskGlassMetrics.weightHitTarget, height: DeskGlassMetrics.weightHitTarget)
            controls.append(DeskChipControl(id: "weight-\(weight.rawValue)", title: weight.title, frame: frame,
                                            tool: nil, weight: weight, swatch: nil, isPill: false, selected: self.weight == weight))
            weightX += DeskGlassMetrics.weightHitTarget + 6
        }
        var swatchX = weightX + 8
        for ink in DeskSwatch.allCases {
            let frame = DeskRect(x: swatchX, y: weightY, width: DeskGlassMetrics.weightHitTarget, height: DeskGlassMetrics.weightHitTarget)
            controls.append(DeskChipControl(id: "swatch-\(ink.rawValue)", title: ink.title, frame: frame,
                                            tool: nil, weight: nil, swatch: ink, isPill: false, selected: swatch == ink))
            swatchX += DeskGlassMetrics.weightHitTarget + 6
        }
        return controls
    }

    public func accessTargets() -> [DeskAccessTarget] {
        var targets = chipControls().map { control in
            DeskAccessTarget(id: control.id, included: !control.isPill, isGlass: false, isPill: control.isPill)
        }
        targets.append(DeskAccessTarget(id: "glass", included: false, isGlass: true, isPill: false))
        return targets
    }

    public func visualObject(id: String) -> VoiceVisualObject? {
        guard let mark = marks.first(where: { $0.id == id }) else { return nil }
        return object(for: mark)
    }

    public func lockUserMarks(into scene: inout VoiceVisualScene) {
        for mark in marks {
            let object = object(for: mark)
            scene.objects[object.id] = object
        }
    }

    public func renderStrokes() -> [DeskRenderStroke] {
        var drawn: [DeskRenderStroke] = []
        for mark in marks.sorted(by: { $0.z < $1.z }) where visible(mark) {
            drawn.append(contentsOf: renderPieces(for: mark))
        }
        return drawn
    }

    public func renderCards() -> [DeskRenderCard] {
        marks.compactMap { mark -> DeskRenderCard? in
            guard case .sticky(let note) = mark, visible(mark) else { return nil }
            let laid = layout(note)
            return DeskRenderCard(id: note.id, rect: note.rect, fold: laid.fold, hex: note.swatch.hex,
                                  alpha: laid.wash, text: laid.shown, textRect: laid.textRect, editing: note.editing)
        }
    }

    public mutating func pressChip(_ id: String) {
        guard let control = chipControls().first(where: { $0.id == id }), !control.isPill else { return }
        if let tool = control.tool { choose(tool) }
        if let weight = control.weight { self.weight = weight }
        if let swatch = control.swatch { self.swatch = swatch }
    }

    // MARK: - Commit

    private mutating func commitDraw(_ tool: DeskTool, samples: [DeskPoint], end: DeskPoint) {
        var points = samples
        if points.last.map({ distance($0, end) >= 1 }) ?? true { points.append(end) }
        switch tool {
        case .pen:
            guard points.count >= 2, points.count <= DeskGlassMetrics.maxPoints else { return }
            pushUndo()
            marks.append(.ink(DeskInk(id: mint(), points: points, style: style, z: nextZ())))
        case .arrow:
            guard let first = points.first else { return }
            let length = distance(first, end)
            guard length >= 1 else { return }
            pushUndo()
            var arrow = DeskArrow(id: mint(), start: first, end: end, fromId: nil, toId: nil, style: style, z: nextZ())
            attach(&arrow)
            marks.append(.arrow(arrow))
            refreshConnectors()
        case .box, .oval, .diamond:
            let rect = normalized(points[0], end)
            guard rect.width >= 1, rect.height >= 1, !coversCanvas(rect) else { return }
            pushUndo()
            let kind: DeskShapeKind = tool == .oval ? .oval : (tool == .diamond ? .diamond : .box)
            marks.append(.shape(DeskShape(id: mint(), kind: kind, rect: rect, style: style, z: nextZ())))
        case .select, .note, .eraser:
            break
        }
    }

    private mutating func placeSticky(at point: DeskPoint) {
        let rect = DeskRect(x: min(point.x, canvas.width - 188), y: min(point.y, canvas.height - 168), width: 180, height: 152)
        guard !coversCanvas(rect) else { return }
        pushUndo()
        let note = DeskSticky(id: mint(), rect: rect, text: "", swatch: swatch == .ink ? .amber : swatch, editing: true, z: nextZ())
        marks.append(.sticky(note))
        selection = note.id
    }

    private mutating func dropEmptyStickies() {
        let ids = marks.compactMap { mark -> String? in
            if case .sticky(let note) = mark, note.editing, note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return note.id
            }
            return nil
        }
        for id in ids { remove(id) }
    }

    private func editingSticky() -> DeskSticky? {
        for mark in marks {
            if case .sticky(let note) = mark, note.editing { return note }
        }
        return nil
    }

    // MARK: - Geometry edits

    private mutating func translate(_ id: String, by dx: Double, dy: Double, snap: Bool) {
        guard let index = index(of: id) else { return }
        switch marks[index] {
        case .shape(var shape):
            var rect = shape.rect.offset(dx: dx, dy: dy)
            if snap { rect = snapped(rect, ignoring: id) }
            shape.rect = rect
            marks[index] = .shape(shape)
        case .arrow(var arrow):
            arrow.start = DeskPoint(x: arrow.start.x + dx, y: arrow.start.y + dy)
            arrow.end = DeskPoint(x: arrow.end.x + dx, y: arrow.end.y + dy)
            arrow.fromId = nil
            arrow.toId = nil
            marks[index] = .arrow(arrow)
        case .ink(var ink):
            ink.points = ink.points.map { DeskPoint(x: $0.x + dx, y: $0.y + dy) }
            marks[index] = .ink(ink)
        case .sticky(var note):
            var rect = note.rect.offset(dx: dx, dy: dy)
            if snap { rect = snapped(rect, ignoring: id) }
            note.rect = rect
            marks[index] = .sticky(note)
        }
        refreshConnectors()
    }

    private mutating func resize(_ id: String, from origin: DeskPoint, to point: DeskPoint) {
        guard let index = index(of: id) else { return }
        let dx = point.x - origin.x
        let dy = point.y - origin.y
        switch marks[index] {
        case .shape(var shape):
            shape.rect.width = max(24, shape.rect.width + dx)
            shape.rect.height = max(24, shape.rect.height + dy)
            marks[index] = .shape(shape)
        case .sticky(var note):
            note.rect.width = max(96, note.rect.width + dx)
            note.rect.height = max(72, note.rect.height + dy)
            marks[index] = .sticky(note)
        case .arrow, .ink:
            break
        }
        refreshConnectors()
    }

    private func snapped(_ rect: DeskRect, ignoring id: String) -> DeskRect {
        var moved = rect
        let frames = marks.compactMap { mark -> DeskRect? in
            guard mark.id != id else { return nil }
            switch mark {
            case .shape(let shape): return shape.rect
            case .sticky(let note): return note.rect
            case .arrow, .ink: return nil
            }
        }
        let xs = frames.flatMap { [$0.minX, $0.maxX] }
        let ys = frames.flatMap { [$0.minY, $0.maxY] }
        if let match = xs.filter({ abs($0 - moved.minX) <= DeskGlassMetrics.snap && abs($0 - moved.minX) > 0.01 }).min(by: { abs($0 - moved.minX) < abs($1 - moved.minX) }) {
            moved.x += match - moved.minX
        } else if let match = xs.filter({ abs($0 - moved.maxX) <= DeskGlassMetrics.snap && abs($0 - moved.maxX) > 0.01 }).min(by: { abs($0 - moved.maxX) < abs($1 - moved.maxX) }) {
            moved.x += match - moved.maxX
        }
        if let match = ys.filter({ abs($0 - moved.minY) <= DeskGlassMetrics.snap && abs($0 - moved.minY) > 0.01 }).min(by: { abs($0 - moved.minY) < abs($1 - moved.minY) }) {
            moved.y += match - moved.minY
        } else if let match = ys.filter({ abs($0 - moved.maxY) <= DeskGlassMetrics.snap && abs($0 - moved.maxY) > 0.01 }).min(by: { abs($0 - moved.maxY) < abs($1 - moved.maxY) }) {
            moved.y += match - moved.maxY
        }
        return moved
    }

    private mutating func refreshConnectors() {
        for index in marks.indices {
            guard case .arrow(var arrow) = marks[index] else { continue }
            if let from = arrow.fromId, let rect = shape(from)?.rect {
                arrow.start = borderPoint(of: rect, toward: arrow.end)
            }
            if let to = arrow.toId, let rect = shape(to)?.rect {
                arrow.end = borderPoint(of: rect, toward: arrow.start)
            }
            marks[index] = .arrow(arrow)
        }
    }

    private mutating func attach(_ arrow: inout DeskArrow) {
        let shapes = marks.compactMap { mark -> DeskShape? in
            if case .shape(let shape) = mark { return shape }
            return nil
        }
        if let shape = shapes.min(by: { outlineDistance(arrow.start, $0.rect) < outlineDistance(arrow.start, $1.rect) }),
           outlineDistance(arrow.start, shape.rect) <= 16 {
            arrow.fromId = shape.id
            arrow.start = borderPoint(of: shape.rect, toward: arrow.end)
        }
        if let shape = shapes.min(by: { outlineDistance(arrow.end, $0.rect) < outlineDistance(arrow.end, $1.rect) }),
           outlineDistance(arrow.end, shape.rect) <= 16 {
            arrow.toId = shape.id
            arrow.end = borderPoint(of: shape.rect, toward: arrow.start)
        }
    }

    private mutating func duplicateSelection() -> Bool {
        guard let id = selection, let mark = marks.first(where: { $0.id == id }) else { return false }
        pushUndo()
        let copy = duplicated(mark)
        marks.append(copy)
        selection = copy.id
        return true
    }

    private mutating func duplicated(_ mark: DeskMark) -> DeskMark {
        switch mark {
        case .shape(var shape):
            shape.id = mint()
            shape.rect.x += 16
            shape.rect.y += 16
            shape.z = nextZ()
            return .shape(shape)
        case .arrow(var arrow):
            arrow.id = mint()
            arrow.start.x += 16
            arrow.start.y += 16
            arrow.end.x += 16
            arrow.end.y += 16
            arrow.fromId = nil
            arrow.toId = nil
            arrow.z = nextZ()
            return .arrow(arrow)
        case .ink(var ink):
            ink.id = mint()
            ink.points = ink.points.map { DeskPoint(x: $0.x + 16, y: $0.y + 16) }
            ink.z = nextZ()
            return .ink(ink)
        case .sticky(var note):
            note.id = mint()
            note.rect.x += 16
            note.rect.y += 16
            note.editing = false
            note.z = nextZ()
            return .sticky(note)
        }
    }

    // MARK: - Hit and cover

    private func hit(_ point: DeskPoint) -> DeskMark? {
        for mark in marks.sorted(by: { $0.z > $1.z }) where visible(mark) {
            if cover(mark, at: point) != nil { return mark }
        }
        return nil
    }

    private func handleHit(_ point: DeskPoint) -> String? {
        guard tool == .select, let id = selection else { return nil }
        let rect: DeskRect?
        switch marks.first(where: { $0.id == id }) {
        case .shape(let shape): rect = shape.rect
        case .sticky(let note): rect = note.rect
        default: rect = nil
        }
        guard let rect else { return nil }
        let handle = DeskRect(x: rect.maxX - 7, y: rect.maxY - 7, width: 14, height: 14)
        return handle.contains(point) ? id : nil
    }

    private func control(at point: DeskPoint) -> DeskChipControl? {
        chipControls().first { $0.frame.contains(point) }
    }

    private func cover(_ mark: DeskMark, at point: DeskPoint) -> DeskCoverage? {
        switch mark {
        case .shape(let shape):
            return shapeCover(shape, at: point)
        case .arrow(let arrow):
            return arrowCover(arrow, at: point)
        case .ink(let ink):
            let poly = bowed(ink.points)
            return band(poly, style: ink.style, at: point, inkRole: .ink)
        case .sticky(let note):
            guard note.rect.contains(point) else { return nil }
            let laid = layout(note)
            if pointInTriangle(point, laid.fold[0], laid.fold[1], laid.fold[2]) {
                return DeskCoverage(alpha: laid.wash, role: .fold)
            }
            return DeskCoverage(alpha: laid.wash, role: .sticky)
        }
    }

    private func shapeCover(_ shape: DeskShape, at point: DeskPoint) -> DeskCoverage? {
        let half = shape.style.width / 2
        switch shape.kind {
        case .box:
            return band(boxPoints(shape.rect), style: shape.style, at: point, inkRole: .outline)
        case .diamond:
            let rect = shape.rect
            let points = [
                DeskPoint(x: rect.center.x, y: rect.minY),
                DeskPoint(x: rect.maxX, y: rect.center.y),
                DeskPoint(x: rect.center.x, y: rect.maxY),
                DeskPoint(x: rect.minX, y: rect.center.y),
            ]
            return band(points + [points[0]], style: shape.style, at: point, inkRole: .outline, closedHalf: half)
        case .oval:
            return band(ellipsePoints(shape.rect), style: shape.style, at: point, inkRole: .outline)
        }
    }

    private func arrowCover(_ arrow: DeskArrow, at point: DeskPoint) -> DeskCoverage? {
        let delta = DeskPoint(x: arrow.end.x - arrow.start.x, y: arrow.end.y - arrow.start.y)
        let length = hypot(delta.x, delta.y)
        guard length >= 1 else { return nil }
        let dir = DeskPoint(x: delta.x / length, y: delta.y / length)
        let head = min(DeskGlassMetrics.headLength, length * 0.45)
        let base = DeskPoint(x: arrow.end.x - dir.x * head, y: arrow.end.y - dir.y * head)
        let perp = DeskPoint(x: -dir.y, y: dir.x)
        let wingA = DeskPoint(x: base.x + perp.x * DeskGlassMetrics.headHalf, y: base.y + perp.y * DeskGlassMetrics.headHalf)
        let wingB = DeskPoint(x: base.x - perp.x * DeskGlassMetrics.headHalf, y: base.y - perp.y * DeskGlassMetrics.headHalf)
        if pointInTriangle(point, arrow.end, wingA, wingB) {
            return DeskCoverage(alpha: 1, role: .head)
        }
        return band([arrow.start, base], style: arrow.style, at: point, inkRole: .shaft)
    }

    private func band(_ points: [DeskPoint], style: DeskStyle, at point: DeskPoint, inkRole: DeskCoverRole, closedHalf: Double? = nil) -> DeskCoverage? {
        let half = closedHalf ?? style.width / 2
        let periodMark = style.pattern == .solid ? .greatestFiniteMagnitude : style.width * style.pattern.mark
        let periodGap = style.pattern == .solid ? 0 : style.width * style.pattern.gap
        let period = periodMark + periodGap
        var bestInk: Double?
        var bestGap: Double?
        guard points.count >= 2 else { return nil }
        for index in 0..<(points.count - 1) {
            guard let hit = projection(point, points[index], points[index + 1]) else { continue }
            guard hit.perp <= half + 0.05 else { continue }
            let phase = style.pattern == .solid ? 0 : hit.along.truncatingRemainder(dividingBy: period)
            if phase < periodMark {
                if bestInk == nil || hit.perp < bestInk! { bestInk = hit.perp }
            } else if bestGap == nil || hit.perp < bestGap! {
                bestGap = hit.perp
            }
        }
        if bestInk != nil { return DeskCoverage(alpha: 1, role: inkRole) }
        if bestGap != nil { return DeskCoverage(alpha: 0, role: .gap) }
        return nil
    }

    private func bowed(_ points: [DeskPoint]) -> [DeskPoint] {
        guard !reduceMotion, points.count >= 2 else { return points }
        var drawn = [points[0]]
        for index in 1..<points.count {
            let start = points[index - 1]
            let end = points[index]
            let length = distance(start, end)
            guard length > 1 else {
                drawn.append(end)
                continue
            }
            let offset = min(DeskGlassMetrics.bowCap, length * 0.15)
            let dir = DeskPoint(x: (end.x - start.x) / length, y: (end.y - start.y) / length)
            let mid = DeskPoint(x: (start.x + end.x) / 2 - dir.y * offset, y: (start.y + end.y) / 2 + dir.x * offset)
            drawn.append(mid)
            drawn.append(end)
        }
        return drawn
    }

    private func layout(_ note: DeskSticky) -> DeskStickyLayout {
        let foldSize = 16.0
        let inset = 12.0
        let fold = [
            DeskPoint(x: note.rect.maxX - foldSize, y: note.rect.minY),
            DeskPoint(x: note.rect.maxX, y: note.rect.minY),
            DeskPoint(x: note.rect.maxX, y: note.rect.minY + foldSize),
        ]
        let textRect = DeskRect(x: note.rect.minX + inset, y: note.rect.minY + inset,
                                width: max(24, note.rect.width - inset * 2 - foldSize),
                                height: max(24, note.rect.height - inset * 2))
        let wash = reduceTransparency ? 1 : DeskGlassMetrics.stickyWash
        return DeskStickyLayout(textRect: textRect, fold: fold, shown: fitted(note.text, in: textRect), wash: wash)
    }

    private func fitted(_ text: String, in rect: DeskRect) -> String {
        let chars = max(4, Int(rect.width / 7))
        let lines = max(1, Int(rect.height / 18))
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        var rows: [String] = []
        var line = ""
        for word in words {
            let next = line.isEmpty ? word : line + " " + word
            if next.count <= chars { line = next }
            else {
                if !line.isEmpty { rows.append(line) }
                line = String(word.prefix(chars))
            }
            if rows.count == lines { break }
        }
        if rows.count < lines, !line.isEmpty { rows.append(line) }
        let consumed = rows.joined(separator: " ")
        let clipped = consumed.count < text.count || rows.count >= lines && text.count > consumed.count
        guard clipped, var last = rows.last else { return rows.joined(separator: "\n") }
        if last.count > chars - 1 { last = String(last.prefix(max(1, chars - 1))) }
        last += "…"
        if rows.isEmpty { return last }
        rows[rows.count - 1] = last
        return rows.prefix(lines).joined(separator: "\n")
    }

    private func renderPieces(for mark: DeskMark) -> [DeskRenderStroke] {
        switch mark {
        case .shape(let shape):
            let points: [DeskPoint]
            switch shape.kind {
            case .box: points = boxPoints(shape.rect)
            case .diamond:
                let rect = shape.rect
                points = [
                    DeskPoint(x: rect.center.x, y: rect.minY), DeskPoint(x: rect.maxX, y: rect.center.y),
                    DeskPoint(x: rect.center.x, y: rect.maxY), DeskPoint(x: rect.minX, y: rect.center.y),
                    DeskPoint(x: rect.center.x, y: rect.minY),
                ]
            case .oval: points = ellipsePoints(shape.rect)
            }
            return [DeskRenderStroke(id: shape.id, points: points, closed: true, filled: false, hex: shape.style.hex,
                                     width: shape.style.width, dash: shape.style.pattern.dash(width: shape.style.width), alpha: 1)]
        case .arrow(let arrow):
            let shaft = arrowCoverPoints(arrow)
            var drawn = [DeskRenderStroke(id: arrow.id + "-shaft", points: [arrow.start, shaft.base], closed: false, filled: false,
                                          hex: arrow.style.hex, width: arrow.style.width,
                                          dash: arrow.style.pattern.dash(width: arrow.style.width), alpha: 1)]
            drawn.append(DeskRenderStroke(id: arrow.id + "-head", points: [arrow.end, shaft.wingA, shaft.wingB], closed: true,
                                          filled: true, hex: arrow.style.hex, width: 1, dash: [], alpha: 1))
            return drawn
        case .ink(let ink):
            return [DeskRenderStroke(id: ink.id, points: bowed(ink.points), closed: false, filled: false, hex: ink.style.hex,
                                     width: ink.style.width, dash: ink.style.pattern.dash(width: ink.style.width), alpha: 1)]
        case .sticky:
            return []
        }
    }

    private func arrowCoverPoints(_ arrow: DeskArrow) -> (base: DeskPoint, wingA: DeskPoint, wingB: DeskPoint) {
        let delta = DeskPoint(x: arrow.end.x - arrow.start.x, y: arrow.end.y - arrow.start.y)
        let length = max(1, hypot(delta.x, delta.y))
        let dir = DeskPoint(x: delta.x / length, y: delta.y / length)
        let head = min(DeskGlassMetrics.headLength, length * 0.45)
        let base = DeskPoint(x: arrow.end.x - dir.x * head, y: arrow.end.y - dir.y * head)
        let perp = DeskPoint(x: -dir.y, y: dir.x)
        let wingA = DeskPoint(x: base.x + perp.x * DeskGlassMetrics.headHalf, y: base.y + perp.y * DeskGlassMetrics.headHalf)
        let wingB = DeskPoint(x: base.x - perp.x * DeskGlassMetrics.headHalf, y: base.y - perp.y * DeskGlassMetrics.headHalf)
        return (base, wingA, wingB)
    }

    private func object(for mark: DeskMark) -> VoiceVisualObject {
        let kind: VoiceVisualKind
        let text: String?
        let points: [VoiceVisualPoint]?
        let anchor: VoiceVisualAnchor
        let style: VoiceVisualStyle
        let label: String
        switch mark {
        case .shape(let shape):
            kind = .frame
            text = nil
            points = nil
            anchor = normalized(shape.rect.center)
            style = VoiceVisualStyle(stroke: shape.style.hex, strokeWidthPt: shape.style.width, cornerRadiusPt: shape.kind == .box ? 2 : 0)
            label = "\(shape.kind.rawValue) \(shape.id)"
        case .arrow(let arrow):
            kind = .arrow
            text = nil
            points = [unit(arrow.start), unit(arrow.end)]
            anchor = normalized(arrow.start)
            style = VoiceVisualStyle(stroke: arrow.style.hex, strokeWidthPt: arrow.style.width, cornerRadiusPt: 0)
            label = "arrow \(arrow.id)"
        case .ink(let ink):
            kind = .path
            text = nil
            points = ink.points.prefix(DeskGlassMetrics.maxPoints).map(unit)
            anchor = normalized(ink.points.first ?? DeskPoint(x: 0, y: 0))
            style = VoiceVisualStyle(stroke: ink.style.hex, strokeWidthPt: ink.style.width, cornerRadiusPt: 0)
            label = "ink \(ink.id)"
        case .sticky(let note):
            kind = .card
            text = note.text
            points = nil
            anchor = normalized(note.rect.center)
            style = VoiceVisualStyle(stroke: note.swatch.hex, strokeWidthPt: 1, cornerRadiusPt: 8, opacity: reduceTransparency ? 1 : DeskGlassMetrics.stickyWash)
            label = "sticky \(note.id)"
        }
        return VoiceVisualObject(id: mark.id, revision: 1, owner: .user, scope: .persistent, kind: kind,
                                 anchor: anchor, style: style, text: text, points: points, zOrder: mark.z,
                                 accessibleDescription: label)
    }

    // MARK: - Records

    private mutating func pushUndo() { undoStack.append(snapshot()) }

    private func snapshot() -> DeskSnapshot {
        DeskSnapshot(marks: marks, selection: selection, nextSerial: nextSerial, claimed: claimed, revealAt: revealAt, zCounter: zCounter)
    }

    private mutating func mint() -> String {
        var id = "g\(nextSerial)"
        while claimed.contains(id) {
            nextSerial += 1
            id = "g\(nextSerial)"
        }
        claimed.insert(id)
        nextSerial += 1
        return id
    }

    private mutating func nextZ() -> Int {
        let value = zCounter
        zCounter += 1
        return value
    }

    private func index(of id: String) -> Int? { marks.firstIndex { $0.id == id } }

    private mutating func remove(_ id: String) {
        marks.removeAll { $0.id == id }
        if selection == id { selection = nil }
        for index in marks.indices {
            if case .arrow(var arrow) = marks[index] {
                if arrow.fromId == id { arrow.fromId = nil }
                if arrow.toId == id { arrow.toId = nil }
                marks[index] = .arrow(arrow)
            }
        }
    }

    private mutating func replace(_ note: DeskSticky) {
        guard let index = index(of: note.id) else { return }
        marks[index] = .sticky(note)
    }

    private func raising(_ mark: DeskMark) -> DeskMark {
        let z = (marks.map(\.z).max() ?? 0) + 1
        switch mark {
        case .shape(var shape):
            shape.z = z
            return .shape(shape)
        case .arrow(var arrow):
            arrow.z = z
            return .arrow(arrow)
        case .ink(var ink):
            ink.z = z
            return .ink(ink)
        case .sticky(var note):
            note.z = z
            return .sticky(note)
        }
    }

    private func visible(_ mark: DeskMark) -> Bool {
        playheadMs >= (revealAt[mark.id] ?? 0)
    }

    private func coversCanvas(_ rect: DeskRect) -> Bool {
        rect.width >= canvas.width * 0.98 && rect.height >= canvas.height * 0.98
    }

    private func chipSize() -> DeskSize {
        let tools = 8.0 + 8.0 * 36.0 + 7.0 * 6.0 + 8.0 + 64.0 + 8.0
        let height = 8.0 + 36.0 + 6.0 + DeskGlassMetrics.weightHitTarget + 8.0
        return DeskSize(width: tools, height: height)
    }

    private func normalized(_ a: DeskPoint, _ b: DeskPoint) -> DeskRect {
        DeskRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private func normalized(_ point: DeskPoint) -> VoiceVisualAnchor {
        let u = canvas.width == 0 ? 0 : min(1, max(0, point.x / canvas.width))
        let v = canvas.height == 0 ? 0 : min(1, max(0, point.y / canvas.height))
        return VoiceVisualAnchor(kind: .normalized, u: u, v: v)
    }

    private func unit(_ point: DeskPoint) -> VoiceVisualPoint {
        let u = canvas.width == 0 ? 0 : min(1, max(0, point.x / canvas.width))
        let v = canvas.height == 0 ? 0 : min(1, max(0, point.y / canvas.height))
        return VoiceVisualPoint(u: u, v: v)
    }

    private static func serial(_ id: String) -> Int? {
        guard id.hasPrefix("g"), let number = Int(id.dropFirst()), number > 0 else { return nil }
        return number
    }

    private static func tool(slot: Int) -> DeskTool? {
        let tools = DeskTool.allCases
        guard slot >= 1, slot <= tools.count else { return nil }
        return tools[slot - 1]
    }
}

private struct DeskSnapshot: Equatable {
    var marks: [DeskMark]
    var selection: String?
    var nextSerial: Int
    var claimed: Set<String>
    var revealAt: [String: Int]
    var zCounter: Int
}

private enum DeskGesture {
    case draw(tool: DeskTool, origin: DeskPoint, current: DeskPoint, samples: [DeskPoint])
    case move(id: String, origin: DeskPoint, snapshot: DeskSnapshot)
    case resize(id: String, origin: DeskPoint, snapshot: DeskSnapshot)
    case place(origin: DeskPoint)
}

private func distance(_ a: DeskPoint, _ b: DeskPoint) -> Double {
    hypot(a.x - b.x, a.y - b.y)
}

private func boxPoints(_ rect: DeskRect) -> [DeskPoint] {
    [
        DeskPoint(x: rect.minX, y: rect.minY), DeskPoint(x: rect.maxX, y: rect.minY),
        DeskPoint(x: rect.maxX, y: rect.maxY), DeskPoint(x: rect.minX, y: rect.maxY),
        DeskPoint(x: rect.minX, y: rect.minY),
    ]
}

private func ellipsePoints(_ rect: DeskRect) -> [DeskPoint] {
    let steps = 48
    var points: [DeskPoint] = []
    for step in 0...steps {
        let theta = Double(step) / Double(steps) * Double.pi * 2
        points.append(DeskPoint(x: rect.center.x + cos(theta) * rect.width / 2, y: rect.center.y + sin(theta) * rect.height / 2))
    }
    return points
}

private func projection(_ point: DeskPoint, _ a: DeskPoint, _ b: DeskPoint) -> (along: Double, perp: Double)? {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let length = hypot(dx, dy)
    guard length > 0.001 else { return nil }
    let along = ((point.x - a.x) * dx + (point.y - a.y) * dy) / length
    guard along >= -0.05, along <= length + 0.05 else { return nil }
    let clamped = min(length, max(0, along))
    let px = a.x + dx / length * clamped
    let py = a.y + dy / length * clamped
    return (clamped, hypot(point.x - px, point.y - py))
}

private func pointInTriangle(_ p: DeskPoint, _ a: DeskPoint, _ b: DeskPoint, _ c: DeskPoint) -> Bool {
    let ab = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
    let bc = (c.x - b.x) * (p.y - b.y) - (c.y - b.y) * (p.x - b.x)
    let ca = (a.x - c.x) * (p.y - c.y) - (a.y - c.y) * (p.x - c.x)
    let negative = ab < -0.001 || bc < -0.001 || ca < -0.001
    let positive = ab > 0.001 || bc > 0.001 || ca > 0.001
    return !(negative && positive)
}

private func outlineDistance(_ point: DeskPoint, _ rect: DeskRect) -> Double {
    let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
    let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
    if dx > 0 || dy > 0 { return hypot(dx, dy) }
    return min(point.x - rect.minX, rect.maxX - point.x, point.y - rect.minY, rect.maxY - point.y)
}

private func borderPoint(of rect: DeskRect, toward: DeskPoint) -> DeskPoint {
    let center = rect.center
    let dx = toward.x - center.x
    let dy = toward.y - center.y
    if abs(dx) < 0.001 && abs(dy) < 0.001 { return DeskPoint(x: rect.maxX, y: center.y) }
    let scaleX = abs(dx) < 0.001 ? Double.greatestFiniteMagnitude : (rect.width / 2) / abs(dx)
    let scaleY = abs(dy) < 0.001 ? Double.greatestFiniteMagnitude : (rect.height / 2) / abs(dy)
    let scale = min(scaleX, scaleY)
    return DeskPoint(x: center.x + dx * scale, y: center.y + dy * scale)
}
