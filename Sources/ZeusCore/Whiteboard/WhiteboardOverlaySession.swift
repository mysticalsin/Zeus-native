import Foundation

public enum WhiteboardStoreError: Error, Equatable, Sendable {
    case malformed
    case unknownVersion
    case unsafeValue
}

public struct WhiteboardAdoptResult: Equatable, Sendable {
    public var applied: [String]
    public var conflicts: [String]

    public init(applied: [String], conflicts: [String]) {
        self.applied = applied
        self.conflicts = conflicts
    }
}

public struct WhiteboardToolContext: Sendable {
    public var start: WhiteboardPoint
    public var current: WhiteboardPoint
    public var points: [WhiteboardPoint]
    public var style: WhiteboardStyle
    public var hits: [String]
    public var displayID: UInt32
    public var nextID: String
    public var seed: UInt64

    public init(start: WhiteboardPoint, current: WhiteboardPoint, points: [WhiteboardPoint], style: WhiteboardStyle,
                hits: [String], displayID: UInt32, nextID: String, seed: UInt64) {
        self.start = start
        self.current = current
        self.points = points
        self.style = style
        self.hits = hits
        self.displayID = displayID
        self.nextID = nextID
        self.seed = seed
    }
}

public struct WhiteboardToolEffect: Sendable {
    public var draft: WhiteboardMark?
    public var commit: WhiteboardMark?
    public var removeIDs: [String]
    public var selectIDs: [String]?
    public var pan: WhiteboardPoint?
    public var clearDraft: Bool
    public var editTextID: String?

    public init(draft: WhiteboardMark? = nil, commit: WhiteboardMark? = nil, removeIDs: [String] = [],
                selectIDs: [String]? = nil, pan: WhiteboardPoint? = nil, clearDraft: Bool = false,
                editTextID: String? = nil) {
        self.draft = draft
        self.commit = commit
        self.removeIDs = removeIDs
        self.selectIDs = selectIDs
        self.pan = pan
        self.clearDraft = clearDraft
        self.editTextID = editTextID
    }

    public var changesScene: Bool {
        commit != nil || !removeIDs.isEmpty || pan != nil
    }
}

/// A replaceable drawing tool. Sibling agents register a slot with the same id
/// to take over that tool. The host calls the closures and applies the effect.
public struct WhiteboardToolSlot: Sendable {
    public var id: String
    public var title: String
    public var capturesEmptyGlass: Bool
    /// A stationary click places the mark. Rect, ink, and the other drag tools do not.
    public var placesOnClick: Bool
    public var begin: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect
    public var move: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect
    public var end: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect

    public init(id: String, title: String, capturesEmptyGlass: Bool,
                placesOnClick: Bool = false,
                begin: @escaping @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect,
                move: @escaping @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect,
                end: @escaping @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect) {
        self.id = id
        self.title = title
        self.capturesEmptyGlass = capturesEmptyGlass
        self.placesOnClick = placesOnClick
        self.begin = begin
        self.move = move
        self.end = end
    }
}

public struct WhiteboardToolRegistry: Sendable {
    private var order: [String] = []
    private var slots: [String: WhiteboardToolSlot] = [:]

    public init() {}

    public var isEmpty: Bool { order.isEmpty }
    public var ids: [String] { order }

    public func slot(_ id: String) -> WhiteboardToolSlot? { slots[id] }

    public func titles() -> [(id: String, title: String)] {
        order.compactMap { id in slots[id].map { (id: id, title: $0.title) } }
    }

    /// `replace` false keeps a slot a sibling already registered.
    public mutating func register(_ slot: WhiteboardToolSlot, replace: Bool = true) {
        if slots[slot.id] != nil && !replace { return }
        if slots[slot.id] == nil { order.append(slot.id) }
        slots[slot.id] = slot
    }
}

private struct WhiteboardUndoSnapshot: Equatable, Sendable {
    var marks: [WhiteboardMark]
    var camera: WhiteboardCamera
    var selection: [String]
}

/// The glass session: marks, camera, undo, hit policy, and the scene projection.
/// It does not own a window. The AppKit host reads `snapshot` and applies the policy.
public struct WhiteboardOverlaySession: Equatable, Sendable {
    public private(set) var phase: String
    public private(set) var display: WhiteboardDisplayFrame
    public private(set) var marks: [WhiteboardMark]
    public private(set) var camera: WhiteboardCamera
    public private(set) var style: WhiteboardStyle
    public private(set) var selection: [String]
    public private(set) var interaction: WhiteboardInteraction
    public private(set) var armedToolID: String?
    public private(set) var playheadMs: Double
    public private(set) var clockRunning: Bool
    public private(set) var cues: [WhiteboardCue]
    public private(set) var reduceMotion: Bool
    public private(set) var draft: WhiteboardMark?
    public private(set) var editingID: String?

    private var nextNumber = 1
    private var undoStack: [WhiteboardUndoSnapshot] = []
    private var redoStack: [WhiteboardUndoSnapshot] = []
    private var undoArmed = false
    private var gestureStart = WhiteboardPoint.zero
    private var gesturePoints: [WhiteboardPoint] = []
    private var gestureID = ""
    private var gestureSeed: UInt64 = 1
    private var movingSelection = false
    private var moveAnchor = WhiteboardPoint.zero
    private var gestureHits: [String] = []
    private var gestureUndo = false
    /// One undo entry covers a run of scroll-wheel zooms. The next real edit starts a new entry.
    private var cameraUndoOpen = false
    /// Mouse-down on empty glass while a capturing tool is armed. Not a stroke yet.
    private var latentPress: WhiteboardPoint?

    /// True after mouse-down on empty glass and before the pointer travels or the button lifts.
    public var hasLatentEmptyPress: Bool { latentPress != nil }
    /// True while dragging a selected mark on the board.
    public var isMovingSelection: Bool { movingSelection }

    public mutating func cancelLatentEmptyPress() {
        latentPress = nil
    }

    public init(display: WhiteboardDisplayFrame) {
        self.phase = "closed"
        self.display = display
        self.marks = []
        self.camera = .identity
        self.style = .glassStroke
        self.selection = []
        self.interaction = .passive
        self.armedToolID = nil
        self.playheadMs = 0
        self.clockRunning = false
        self.cues = []
        self.reduceMotion = false
        self.draft = nil
        self.editingID = nil
    }

    public static func open(on display: WhiteboardDisplayFrame) -> WhiteboardOverlaySession? {
        guard display.isUsable else { return nil }
        var session = WhiteboardOverlaySession(display: display)
        session.phase = "open"
        return session
    }

    public var isOpen: Bool { phase == "open" }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// True while at least one scheduled cue has not yet finished on the presentation clock.
    public var hasActiveCues: Bool {
        guard clockRunning, !cues.isEmpty else { return false }
        return cues.contains { cue in
            if reduceMotion { return playheadMs <= cue.atMs + 16 }
            return playheadMs <= cue.atMs + cue.durationMs + 48
        }
    }

    public mutating func setReduceMotion(_ value: Bool) { reduceMotion = value }

    /// Point new marks at this display. Existing marks keep the display they were drawn on.
    public mutating func focus(_ frame: WhiteboardDisplayFrame) {
        guard frame.isUsable else { return }
        display = frame
    }

    public mutating func setPlayhead(ms: Double) {
        guard ms.isFinite, ms >= 0, ms <= 3_600_000 else { return }
        playheadMs = ms
    }

    public mutating func play() { clockRunning = true }
    public mutating func pause() { clockRunning = false }

    public mutating func advanceClock(byMs delta: Double) {
        guard clockRunning, delta.isFinite, delta > 0, delta < 1_000 else { return }
        setPlayhead(ms: playheadMs + delta)
    }

    /// Prunes already-completed reveal/pulse/fade cues so multi-turn explanations never hit the 128-cue cap.
    public mutating func pruneCompletedCues() {
        let now = playheadMs
        let reduced = reduceMotion
        let liveIDs = Set(marks.map(\.id))
        cues.removeAll { cue in
            if !liveIDs.contains(cue.markID) { return true }
            if cue.kind == .move { return false }
            let endMs = reduced ? (cue.atMs + 16) : (cue.atMs + cue.durationMs + 48)
            return now > endMs
        }
    }

    @discardableResult
    public mutating func addCue(_ cue: WhiteboardCue) -> Bool {
        guard validID(cue.id), validID(cue.markID), cue.atMs.isFinite, cue.durationMs.isFinite,
              cue.durationMs > 0, cue.durationMs <= 60_000 else { return false }
        if cues.count >= 128 { pruneCompletedCues() }
        guard cues.count < 128 else { return false }
        if let from = cue.from, !WhiteboardCoordinates.finite(from) { return false }
        if let to = cue.to, !WhiteboardCoordinates.finite(to) { return false }
        cues.append(cue)
        return true
    }

    public mutating func close() {
        phase = "closed"
        disarm()
        clockRunning = false
    }

    /// Hide and show start passive. An armed tool must not keep capturing after the glass returns.
    public mutating func disarm() {
        armedToolID = nil
        draft = nil
        editingID = nil
        movingSelection = false
        gestureUndo = false
        undoArmed = false
        latentPress = nil
        interaction = .passive
    }

    public func capturesEmptyGlass(tools: WhiteboardToolRegistry) -> Bool {
        guard let id = armedToolID, let slot = tools.slot(id) else { return false }
        return slot.capturesEmptyGlass
    }

    public func hit(panel point: WhiteboardPoint, panelSize: WhiteboardSize, tools: WhiteboardToolRegistry,
                    editorBounds: WhiteboardRect? = nil, visible: WhiteboardRect? = nil) -> WhiteboardHit {
        guard WhiteboardCoordinates.finite(point) else { return .none }
        let chip = chipLayout(panelSize: panelSize, tools: tools, visible: visible)
        if let button = chip.hit(point) { return .chip(button) }
        if let editorBounds, editorBounds.contains(point), let id = editingID {
            return .mark(id)
        }
        let board = camera.boardPoint(fromPanel: point)
        let visible = presentedMarks(panelSize: panelSize).filter { $0.opacity > 0.02 }
        for mark in marks.sorted(by: { $0.z > $1.z }) {
            guard mark.displayID == display.displayID else { continue }
            if interaction == .passive, mark.kind == .highlight || mark.kind == .card || mark.kind == .label {
                continue
            }
            guard visible.contains(where: { $0.id == mark.id }) || draft?.id == mark.id else { continue }
            let tolerance = 3.0 / camera.zoom
            if Self.isCallout(mark.kind) {
                if let shown = visible.first(where: { $0.id == mark.id }),
                   shown.bounds.insetBy(dx: -4, dy: -4).contains(point) {
                    return .mark(mark.id)
                }
                continue
            }
            if mark.kind == .connector {
                if connectorHit(mark, point: board, tolerance: tolerance) { return .mark(mark.id) }
            } else if mark.contains(board, tolerance: tolerance) {
                return .mark(mark.id)
            }
        }
        return .none
    }

    public func policy(at point: WhiteboardPoint, panelSize: WhiteboardSize, tools: WhiteboardToolRegistry,
                       editorBounds: WhiteboardRect? = nil, visible: WhiteboardRect? = nil) -> WhiteboardChromePolicy {
        let hit = hit(panel: point, panelSize: panelSize, tools: tools, editorBounds: editorBounds, visible: visible)
        return WhiteboardChromePolicy.resolve(
            interaction: interaction, hit: hit, capturesEmptyGlass: capturesEmptyGlass(tools: tools))
    }

    public func chipLayout(panelSize: WhiteboardSize, tools: WhiteboardToolRegistry,
                           visible: WhiteboardRect? = nil) -> WhiteboardChipLayout {
        var buttons: [(id: String, title: String)] = [
            ("done", "Done"), ("undo", "Undo"), ("redo", "Redo"), ("clear", "Clear"),
            ("color", "Ink"), ("weight", "Weight"), ("dash", "Dash"), ("rough", "Rough"),
        ]
        buttons.append(contentsOf: tools.titles().map { ("tool:\($0.id)", $0.title) })
        return WhiteboardChipLayout.layout(panel: panelSize, buttons: buttons, visible: visible)
    }

    public mutating func pointerDown(at point: WhiteboardPoint, panelSize: WhiteboardSize, tools: WhiteboardToolRegistry,
                                    editorBounds: WhiteboardRect? = nil, visible: WhiteboardRect? = nil) {
        guard isOpen, WhiteboardCoordinates.finite(point) else { return }
        switch hit(panel: point, panelSize: panelSize, tools: tools, editorBounds: editorBounds, visible: visible) {
        case .chip(let id):
            latentPress = nil
            performChip(id, tools: tools)
        case .mark(let id):
            latentPress = nil
            beginMark(id, at: point, tools: tools)
        case .none:
            beginEmpty(at: point, tools: tools)
        }
    }

    public mutating func pointerMove(to point: WhiteboardPoint, tools: WhiteboardToolRegistry) {
        guard isOpen, WhiteboardCoordinates.finite(point) else { return }
        if let start = latentPress {
            guard whiteboardDistance(start, point) >= WhiteboardChromePolicy.emptyGlassDrawDistance else { return }
            latentPress = nil
            guard let toolID = armedToolID, let slot = tools.slot(toolID), slot.capturesEmptyGlass else { return }
            beginGesture(at: start, tool: slot, hits: [])
        }
        let board = camera.boardPoint(fromPanel: point)
        guard WhiteboardCoordinates.finite(board) else { return }
        if movingSelection {
            let delta = WhiteboardPoint(x: board.x - moveAnchor.x, y: board.y - moveAnchor.y)
            moveAnchor = board
            translateSelection(by: delta)
            return
        }
        guard interaction == .drawing, let toolID = armedToolID, let slot = tools.slot(toolID) else { return }
        if whiteboardDistance(gesturePoints.last ?? board, board) >= 1.5 / camera.zoom {
            gesturePoints.append(board)
        }
        let touched = marks.filter {
            $0.displayID == display.displayID && $0.id != gestureID && $0.contains(board, tolerance: 6 / camera.zoom)
        }.map(\.id)
        for id in touched where !gestureHits.contains(id) { gestureHits.append(id) }
        let effect = slot.move(toolContext(current: board))
        apply(effect, recordUndo: false)
    }

    public mutating func pointerUp(at point: WhiteboardPoint, tools: WhiteboardToolRegistry) {
        guard isOpen, WhiteboardCoordinates.finite(point) else { return }
        if let start = latentPress {
            latentPress = nil
            if let toolID = armedToolID, let slot = tools.slot(toolID), slot.placesOnClick, slot.capturesEmptyGlass {
                beginGesture(at: start, tool: slot, hits: [])
            } else {
                return
            }
        }
        let board = camera.boardPoint(fromPanel: point)
        guard WhiteboardCoordinates.finite(board) else { return }
        if movingSelection {
            movingSelection = false
            undoArmed = false
            lockSelection()
            if armedToolID == nil { interaction = .passive }
            else { interaction = .armed }
            return
        }
        guard interaction == .drawing, let toolID = armedToolID, let slot = tools.slot(toolID) else { return }
        gesturePoints.append(board)
        let effect = slot.end(toolContext(current: board))
        apply(effect, recordUndo: !gestureUndo)
        draft = nil
        undoArmed = false
        gestureUndo = false
        interaction = .armed
        if let edit = effect.editTextID {
            editingID = edit
            interaction = .editingText
        }
    }

    public mutating func zoom(by factor: Double, around panelPoint: WhiteboardPoint) {
        guard isOpen, factor.isFinite, factor > 0, WhiteboardCoordinates.finite(panelPoint) else { return }
        let next = camera.zoomed(by: factor, around: panelPoint)
        guard next != camera, next.originX.isFinite, next.originY.isFinite, next.zoom.isFinite else { return }
        if !cameraUndoOpen {
            pushUndo()
            cameraUndoOpen = true
        }
        camera = next
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(captureUndo())
        restore(previous)
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(captureUndo())
        restore(next)
    }

    @discardableResult
    public mutating func clear(scope: WhiteboardScope?) -> Int {
        pushUndo()
        let before = marks.count
        if let scope {
            marks.removeAll { $0.scope == scope }
        } else {
            marks.removeAll()
        }
        let survivingIDs = Set(marks.map(\.id))
        selection.removeAll { !survivingIDs.contains($0) }
        cues.removeAll { !survivingIDs.contains($0.markID) }
        return before - marks.count
    }

    @discardableResult
    public mutating func place(_ mark: WhiteboardMark) -> Bool {
        guard isOpen, accept(mark) else { return false }
        pushUndo()
        upsert(mark)
        claimIssuedID(mark.id)
        return true
    }

    @discardableResult
    public mutating func commitText(id: String, text: String) -> Bool {
        guard let index = marks.firstIndex(where: { $0.id == id }) else { return false }
        let cleaned = sanitize(text)
        guard !cleaned.isEmpty, cleaned.utf8.count <= WhiteboardLimits.textBytes else { return false }
        pushUndo()
        marks[index].text = cleaned
        marks[index].accessibleDescription = cleaned
        marks[index].owner = .user
        marks[index].userLocked = true
        marks[index].revision += 1
        editingID = nil
        interaction = armedToolID == nil ? .passive : .armed
        return true
    }

    public mutating func cancelTextEdit() {
        editingID = nil
        interaction = armedToolID == nil ? .passive : .armed
    }

    public mutating func adopt(_ incoming: [WhiteboardMark]) -> WhiteboardAdoptResult {
        var applied: [String] = []
        var conflicts: [String] = []
        var changed = false
        for mark in incoming {
            guard accept(mark) else { conflicts.append(mark.id); continue }
            if let current = marks.first(where: { $0.id == mark.id }) {
                if current.owner == .user && mark.owner == .assistant {
                    conflicts.append(mark.id)
                    continue
                }
                if current.userLocked || current.owner == .user && mark.owner == .assistant && current.revision != mark.revision - 1 {
                    conflicts.append(mark.id)
                    continue
                }
                if current.owner == .user && mark.owner == .assistant && current.revision == mark.revision {
                    conflicts.append(mark.id)
                    continue
                }
            }
            if !changed { pushUndo(); changed = true }
            var stored = mark
            if stored.owner == .assistant { stored.userLocked = false }
            upsert(stored)
            claimIssuedID(stored.id)
            applied.append(mark.id)
        }
        return WhiteboardAdoptResult(applied: applied, conflicts: conflicts)
    }

    public mutating func adopt(projection: WhiteboardSceneProjection) -> WhiteboardAdoptResult {
        guard projection.type == WhiteboardSceneProjection.typeName,
              projection.version == WhiteboardSceneProjection.version,
              projection.space == "overlayLocalTopLeftYDown" else {
            return WhiteboardAdoptResult(applied: [], conflicts: projection.objects.map(\.id))
        }
        let restored = projection.objects.compactMap { Self.mark(from: $0, displayID: display.displayID) }
        return adopt(restored)
    }

    public func projection() -> WhiteboardSceneProjection {
        WhiteboardSceneProjection(
            displayID: display.displayID, width: display.width, height: display.height,
            backingScale: display.backingScale,
            objects: marks.filter { $0.displayID == display.displayID }.map(WhiteboardProjectedObject.init(mark:)))
    }

    public func snapshot(panelSize: WhiteboardSize, tools: WhiteboardToolRegistry, pointer: WhiteboardPoint?,
                         visible: WhiteboardRect? = nil, editorBounds: WhiteboardRect? = nil) -> WhiteboardOverlaySnapshot {
        let chip = chipLayout(panelSize: panelSize, tools: tools, visible: visible)
        let sample = pointer ?? WhiteboardPoint(x: -10_000, y: -10_000)
        let policy = policy(at: sample, panelSize: panelSize, tools: tools, editorBounds: editorBounds, visible: visible)
        let title = armedToolID.flatMap { tools.slot($0)?.title }
        return WhiteboardOverlaySnapshot(
            displayID: display.displayID, marks: presentedMarks(panelSize: panelSize), chip: chip, policy: policy,
            playheadMs: playheadMs, interaction: interaction, armedToolTitle: title)
    }

    public func presentedMarks(panelSize requested: WhiteboardSize? = nil) -> [WhiteboardPresentedMark] {
        let panel = Self.usablePanel(requested, display: display)
        let resolved = marks.sorted { $0.z < $1.z }.compactMap { resolve($0, revealOverride: nil, opacityOverride: nil) }
        var occupied: [WhiteboardRect] = []
        var frames: [String: WhiteboardRect] = [:]
        for item in resolved where !Self.isCallout(item.mark.kind) {
            occupied.append(panelBounds(of: item.mark))
        }
        for item in resolved where Self.isCallout(item.mark.kind) {
            let placement = placeCallout(item.mark, occupied: occupied, panel: panel)
            frames[item.mark.id] = placement.bounds
            occupied.append(placement.bounds)
        }
        var output = resolved.map { render($0, labelFrame: frames[$0.mark.id]) }
        if let draft, let item = resolve(draft, revealOverride: 1, opacityOverride: 0.9) {
            let frame = Self.isCallout(item.mark.kind)
                ? placeCallout(item.mark, occupied: occupied, panel: panel).bounds
                : nil
            output.append(render(item, labelFrame: frame))
        }
        return output
    }

    public func encode() -> Data? {
        let payload = WhiteboardStoredScene(
            type: WhiteboardSceneProjection.typeName, version: WhiteboardSceneProjection.version,
            display: display, camera: camera, style: style, marks: marks)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(payload)
    }

    public static func restore(_ data: Data) -> Result<WhiteboardOverlaySession, WhiteboardStoreError> {
        let decoder = JSONDecoder()
        guard let stored = try? decoder.decode(WhiteboardStoredScene.self, from: data) else {
            return .failure(.malformed)
        }
        guard stored.type == WhiteboardSceneProjection.typeName else { return .failure(.unknownVersion) }
        guard stored.version == WhiteboardSceneProjection.version else { return .failure(.unknownVersion) }
        guard var session = WhiteboardOverlaySession.open(on: stored.display) else { return .failure(.unsafeValue) }
        guard stored.camera.zoom.isFinite, (WhiteboardLimits.minZoom...WhiteboardLimits.maxZoom).contains(stored.camera.zoom),
              WhiteboardCoordinates.finite(stored.camera.originX), WhiteboardCoordinates.finite(stored.camera.originY),
              stored.style.isValid else { return .failure(.unsafeValue) }
        session.camera = stored.camera
        session.style = stored.style
        for mark in stored.marks {
            guard session.accept(mark) else { return .failure(.unsafeValue) }
            session.marks.append(mark)
            if let number = Int(mark.id.drop(while: { $0 == "w" })), String(number) == String(mark.id.drop(while: { $0 == "w" })) {
                session.nextNumber = max(session.nextNumber, number + 1)
            }
        }
        return .success(session)
    }

    public func normalized(_ point: WhiteboardPoint) -> WhiteboardPoint {
        WhiteboardCoordinates.normalized(fromLocal: point, display: display)
    }

    public func global(_ point: WhiteboardPoint) -> WhiteboardPoint {
        WhiteboardCoordinates.global(fromLocal: point, display: display)
    }

    // MARK: - Private

    private mutating func performChip(_ id: String, tools: WhiteboardToolRegistry) {
        switch id {
        case "done":
            armedToolID = nil
            draft = nil
            editingID = nil
            interaction = .passive
        case "undo":
            undo()
        case "redo":
            redo()
        case "clear":
            _ = clear(scope: nil)
        case "color":
            pushUndo(); style = style.cycledColor()
        case "weight":
            pushUndo(); style = style.cycledWeight()
        case "dash":
            pushUndo(); style.dashed.toggle()
        case "rough":
            pushUndo(); style.roughness = style.roughness > 0 ? 0 : 0.55
        default:
            guard id.hasPrefix("tool:") else { return }
            let toolID = String(id.dropFirst(5))
            guard tools.slot(toolID) != nil else { return }
            armedToolID = toolID
            editingID = nil
            interaction = .armed
        }
    }

    private mutating func beginMark(_ id: String, at point: WhiteboardPoint, tools: WhiteboardToolRegistry) {
        if let toolID = armedToolID, let slot = tools.slot(toolID),
           toolID == "hand" || toolID == "eraser" || (slot.capturesEmptyGlass && toolID != "select") {
            beginGesture(at: point, tool: slot, hits: [id])
            return
        }
        selection = [id]
        movingSelection = true
        moveAnchor = camera.boardPoint(fromPanel: point)
        pushUndo()
        undoArmed = true
        interaction = .drawing
    }

    /// Remember the press. The glass stays `.armed` and click-through until the pointer travels
    /// or a tool that places on a stationary click receives mouse-up.
    private mutating func beginEmpty(at point: WhiteboardPoint, tools: WhiteboardToolRegistry) {
        guard interaction == .armed, let toolID = armedToolID, let slot = tools.slot(toolID), slot.capturesEmptyGlass else {
            latentPress = nil
            return
        }
        latentPress = point
    }

    private mutating func beginGesture(at point: WhiteboardPoint, tool: WhiteboardToolSlot, hits: [String]) {
        let board = camera.boardPoint(fromPanel: point)
        gestureStart = board
        gesturePoints = [board]
        gestureHits = hits
        gestureID = allocateID()
        gestureSeed = UInt64(nextNumber &* 17 &+ 3)
        interaction = .drawing
        pushUndo()
        gestureUndo = true
        var context = toolContext(current: board)
        context.hits = gestureHits
        let effect = tool.begin(context)
        apply(effect, recordUndo: false)
    }

    private func toolContext(current: WhiteboardPoint) -> WhiteboardToolContext {
        return WhiteboardToolContext(
            start: gestureStart, current: current, points: gesturePoints, style: style,
            hits: gestureHits, displayID: display.displayID, nextID: gestureID, seed: gestureSeed)
    }

    private mutating func apply(_ effect: WhiteboardToolEffect, recordUndo: Bool) {
        if let pan = effect.pan, WhiteboardCoordinates.finite(pan) {
            if recordUndo { pushUndo() }
            camera.originX += pan.x
            camera.originY += pan.y
        }
        if !effect.removeIDs.isEmpty {
            if recordUndo { pushUndo() }
            marks.removeAll { effect.removeIDs.contains($0.id) }
        }
        if let draft = effect.draft, accept(draft) {
            self.draft = draft
        }
        if effect.clearDraft { draft = nil }
        if let commit = effect.commit, accept(commit) {
            if recordUndo { pushUndo() }
            upsert(commit)
            nextNumber = max(nextNumber, number(in: commit.id) + 1)
        }
        if let ids = effect.selectIDs { selection = ids }
        if let edit = effect.editTextID { editingID = edit }
    }

    private mutating func translateSelection(by delta: WhiteboardPoint) {
        guard WhiteboardCoordinates.finite(delta) else { return }
        for index in marks.indices where selection.contains(marks[index].id) {
            marks[index].origin = marks[index].origin.moved(by: delta)
            marks[index].points = marks[index].points.map { $0.moved(by: delta) }
        }
    }

    private mutating func lockSelection() {
        for index in marks.indices where selection.contains(marks[index].id) {
            marks[index].owner = .user
            marks[index].userLocked = true
            marks[index].revision += 1
        }
    }

    private mutating func upsert(_ mark: WhiteboardMark) {
        if let index = marks.firstIndex(where: { $0.id == mark.id }) {
            marks[index] = mark
        } else if marks.count < WhiteboardLimits.marks {
            marks.append(mark)
        }
    }

    private func accept(_ mark: WhiteboardMark) -> Bool {
        guard validID(mark.id), mark.revision >= 1, mark.revision <= 1_000_000_000, mark.style.isValid,
              mark.text.utf8.count <= WhiteboardLimits.textBytes, mark.points.count <= WhiteboardLimits.points,
              mark.accessibleDescription.utf8.count <= WhiteboardLimits.textBytes else { return false }
        guard WhiteboardCoordinates.finite(mark.origin), WhiteboardCoordinates.finite(mark.radius),
              mark.radius >= 0, mark.size.width.isFinite, mark.size.height.isFinite,
              mark.size.width >= 0, mark.size.height >= 0,
              mark.size.width <= WhiteboardLimits.coordinate, mark.size.height <= WhiteboardLimits.coordinate else { return false }
        guard mark.points.allSatisfy(WhiteboardCoordinates.finite) else { return false }
        if mark.kind == .connector {
            guard let from = mark.fromID, let to = mark.toID, validID(from), validID(to), from != to else { return false }
        }
        return true
    }

    private struct ResolvedMark {
        var mark: WhiteboardMark
        var reveal: Double
        var opacity: Double
    }

    private func resolve(_ mark: WhiteboardMark, revealOverride: Double?, opacityOverride: Double?) -> ResolvedMark? {
        guard mark.displayID == display.displayID else { return nil }
        let cue = WhiteboardMotion.activeCue(for: mark.id, cues: cues, nowMs: playheadMs)
        let waiting = cue == nil && cues.contains { $0.markID == mark.id && playheadMs < $0.atMs }
        var reveal = revealOverride ?? (waiting ? 0.0 : 1.0)
        var opacity = opacityOverride ?? mark.style.opacity
        var drawn = mark
        if let cue, revealOverride == nil {
            let fraction = WhiteboardMotion.fraction(nowMs: playheadMs, cue: cue, reduceMotion: reduceMotion)
            switch cue.kind {
            case .reveal:
                reveal = fraction
                if drawn.kind.isTextBox {
                    opacity *= min(1.0, fraction * 1.45)
                }
            case .fade:
                opacity *= fraction
                reveal = fraction <= 0 ? 0 : 1
            case .move:
                if let from = cue.from, let to = cue.to {
                    let delta = WhiteboardPoint(x: (to.x - from.x) * fraction, y: (to.y - from.y) * fraction)
                    drawn.origin = from.moved(by: delta)
                    if !mark.points.isEmpty {
                        let shift = WhiteboardPoint(x: drawn.origin.x - from.x, y: drawn.origin.y - from.y)
                        drawn.points = mark.points.map { $0.moved(by: shift) }
                    }
                }
            case .pulse:
                if !reduceMotion {
                    let wave = min(1, max(0, sin(fraction * .pi)))
                    opacity *= 0.75 + 0.25 * wave
                }
            }
        }
        guard reveal > 0, opacity > 0 else { return nil }
        return ResolvedMark(mark: drawn, reveal: reveal, opacity: opacity)
    }

    private func render(_ resolved: ResolvedMark, labelFrame: WhiteboardRect?) -> WhiteboardPresentedMark {
        let drawn = resolved.mark
        let override = labelFrame.map { boardRect(fromPanel: $0) }
        let rawBoardPoints = geometry(of: drawn, overrideBounds: override)
        let smoothBase: [WhiteboardPoint]
        if drawn.style.roughness > 0,
           (drawn.kind == .path || drawn.kind == .arrow || drawn.kind == .ink),
           rawBoardPoints.count >= 3, rawBoardPoints.count <= 28 {
            smoothBase = WhiteboardHandDrawn.smoothPolyline(rawBoardPoints, samplesPerSegment: 6)
        } else {
            smoothBase = rawBoardPoints
        }
        let sketched = WhiteboardSketch.stroke(smoothBase, seed: drawn.seed, roughness: drawn.style.roughness, weight: drawn.style.lineWidth)
        let visible = WhiteboardMotion.prefix(sketched, fraction: resolved.reveal)
        let panelPoints = visible.map { camera.panelPoint(fromBoard: $0) }

        let panelSecondary: [WhiteboardPoint]
        if drawn.style.roughness > 0.05,
           !drawn.kind.isTextBox,
           drawn.kind != .point,
           drawn.kind != .highlight,
           smoothBase.count >= 2 {
            let secondaryReveal = resolved.reveal >= 1.0 ? 1.0 : max(0.0, (resolved.reveal - 0.16) / 0.84)
            if secondaryReveal > 0 {
                let secondPass = WhiteboardHandDrawn.secondaryStroke(
                    smoothBase, seed: drawn.seed, roughness: drawn.style.roughness, weight: drawn.style.lineWidth)
                let visibleSecond = WhiteboardMotion.prefix(secondPass, fraction: secondaryReveal)
                panelSecondary = visibleSecond.map { camera.panelPoint(fromBoard: $0) }
            } else {
                panelSecondary = []
            }
        } else {
            panelSecondary = []
        }

        let bounds = labelFrame ?? panelBounds(of: drawn)
        return WhiteboardPresentedMark(
            id: drawn.id, kind: drawn.kind, points: panelPoints, secondaryPoints: panelSecondary,
            bounds: bounds, text: drawn.text,
            stroke: drawn.style.stroke, fill: drawn.style.fill, lineWidth: drawn.style.lineWidth * camera.zoom,
            dashed: drawn.style.dashed, opacity: resolved.opacity,
            fillOpacity: min(drawn.style.fillOpacity, WhiteboardLimits.maxFillOpacity),
            arrow: drawn.kind == .arrow || drawn.kind == .connector,
            accessibleDescription: drawn.accessibleDescription,
            reveal: resolved.reveal, roughness: drawn.style.roughness, seed: drawn.seed)
    }

    private static func isCallout(_ kind: WhiteboardMarkKind) -> Bool {
        kind == .label || kind == .badge || kind == .pill
    }

    private static func usablePanel(_ requested: WhiteboardSize?, display: WhiteboardDisplayFrame) -> WhiteboardSize {
        if let requested, requested.width.isFinite, requested.height.isFinite, requested.width > 1, requested.height > 1 {
            return requested
        }
        return WhiteboardSize(width: display.width, height: display.height)
    }

    private func placeCallout(_ mark: WhiteboardMark, occupied: [WhiteboardRect], panel: WhiteboardSize) -> WhiteboardLabelPlacement {
        let anchor = camera.panelPoint(fromBoard: mark.origin)
        let text = WhiteboardMark.textSize(mark.text)
        let zoom = camera.zoom.isFinite && camera.zoom > 0 ? camera.zoom : 1
        let size = WhiteboardSize(width: text.width * zoom, height: text.height * zoom)
        let displayRect = WhiteboardRect(x: 0, y: 0, width: panel.width, height: panel.height)
        return WhiteboardLabelPlacement.place(
            anchor: anchor, size: size, display: displayRect, occupied: occupied, reduceMotion: reduceMotion)
    }

    private func boardRect(fromPanel rect: WhiteboardRect) -> WhiteboardRect {
        let origin = camera.boardPoint(fromPanel: WhiteboardPoint(x: rect.x, y: rect.y))
        let far = camera.boardPoint(fromPanel: WhiteboardPoint(x: rect.maxX, y: rect.maxY))
        return WhiteboardRect(x: min(origin.x, far.x), y: min(origin.y, far.y),
                              width: abs(far.x - origin.x), height: abs(far.y - origin.y))
    }

    private func geometry(of mark: WhiteboardMark, overrideBounds: WhiteboardRect? = nil) -> [WhiteboardPoint] {
        switch mark.kind {
        case .point:
            return [mark.origin]
        case .ring:
            let rect = WhiteboardRect(x: mark.origin.x - mark.radius, y: mark.origin.y - mark.radius,
                                      width: mark.radius * 2, height: mark.radius * 2)
            return WhiteboardHandDrawn.sketchyEllipse(in: rect, seed: mark.seed, roughness: mark.style.roughness, samples: 36)
        case .ellipse:
            return WhiteboardHandDrawn.sketchyEllipse(in: mark.bounds, seed: mark.seed, roughness: mark.style.roughness, samples: 44)
        case .diamond:
            return WhiteboardSketch.diamond(in: mark.bounds)
        case .rectangle, .frame:
            return WhiteboardSketch.roundedRectangle(in: mark.bounds, cornerRadius: 8)
        case .highlight, .card:
            return WhiteboardSketch.roundedRectangle(in: mark.bounds, cornerRadius: mark.kind == .card ? 16 : 8)
        case .badge, .pill:
            return WhiteboardSketch.roundedRectangle(in: overrideBounds ?? mark.bounds, cornerRadius: 12)
        case .label:
            return []
        case .connector:
            guard let from = marks.first(where: { $0.id == mark.fromID }),
                  let to = marks.first(where: { $0.id == mark.toID }) else { return [] }
            let fromCenter = WhiteboardPoint(x: from.bounds.midX, y: from.bounds.midY)
            let toCenter = WhiteboardPoint(x: to.bounds.midX, y: to.bounds.midY)
            let start = WhiteboardHandDrawn.edgePoint(of: from.bounds, kind: from.kind, toward: toCenter)
            let end = WhiteboardHandDrawn.edgePoint(of: to.bounds, kind: to.kind, toward: fromCenter)
            let dx = toCenter.x - fromCenter.x
            let dy = toCenter.y - fromCenter.y
            let dot = (end.x - start.x) * dx + (end.y - start.y) * dy
            if dot <= 0 {
                return [fromCenter, toCenter]
            }
            return [start, end]
        case .path, .underline, .arrow, .line, .ink:
            return mark.points
        }
    }

    private func panelBounds(of mark: WhiteboardMark) -> WhiteboardRect {
        let board = mark.bounds
        let origin = camera.panelPoint(fromBoard: WhiteboardPoint(x: board.x, y: board.y))
        let far = camera.panelPoint(fromBoard: WhiteboardPoint(x: board.maxX, y: board.maxY))
        return WhiteboardRect(x: min(origin.x, far.x), y: min(origin.y, far.y),
                              width: abs(far.x - origin.x), height: abs(far.y - origin.y))
    }

    private func connectorHit(_ mark: WhiteboardMark, point: WhiteboardPoint, tolerance: Double) -> Bool {
        let line = geometry(of: mark)
        guard line.count == 2 else { return false }
        return mark.contains(point, tolerance: tolerance) || distanceToSegment(point, line[0], line[1]) <= max(6, tolerance)
    }

    private func distanceToSegment(_ point: WhiteboardPoint, _ a: WhiteboardPoint, _ b: WhiteboardPoint) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared <= 0.000_001 { return whiteboardDistance(point, a) }
        let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return whiteboardDistance(point, WhiteboardPoint(x: a.x + dx * t, y: a.y + dy * t))
    }

    private mutating func claimIssuedID(_ id: String) {
        guard id.hasPrefix("w"), let value = Int(id.dropFirst()), id == "w\(value)" else { return }
        nextNumber = max(nextNumber, value + 1)
    }

    private mutating func allocateID() -> String {
        let id = "w\(nextNumber)"
        nextNumber += 1
        return id
    }

    private func number(in id: String) -> Int {
        guard id.hasPrefix("w"), let value = Int(id.dropFirst()) else { return nextNumber }
        return value
    }

    private mutating func pushUndo() {
        guard !undoArmed else { return }
        undoStack.append(captureUndo())
        if undoStack.count > WhiteboardLimits.undoDepth { undoStack.removeFirst() }
        redoStack.removeAll()
        undoArmed = false
        cameraUndoOpen = false
    }

    private func captureUndo() -> WhiteboardUndoSnapshot {
        WhiteboardUndoSnapshot(marks: marks, camera: camera, selection: selection)
    }

    private mutating func restore(_ snapshot: WhiteboardUndoSnapshot) {
        marks = snapshot.marks
        camera = snapshot.camera
        selection = snapshot.selection
        draft = nil
    }

    private static func mark(from object: WhiteboardProjectedObject, displayID: UInt32) -> WhiteboardMark? {
        guard let kind = WhiteboardMarkKind(rawValue: object.hostKind),
              let owner = WhiteboardOwner(rawValue: object.owner),
              let scope = WhiteboardScope(rawValue: object.scope),
              object.origin.count == 2, object.size.count == 2 else { return nil }
        let points = object.points.compactMap { pair -> WhiteboardPoint? in
            guard pair.count == 2 else { return nil }
            return WhiteboardPoint(x: pair[0], y: pair[1])
        }
        guard points.count == object.points.count else { return nil }
        return WhiteboardMark(
            id: object.id, revision: object.revision, owner: owner, scope: scope, kind: kind,
            displayID: displayID, origin: WhiteboardPoint(x: object.origin[0], y: object.origin[1]),
            size: WhiteboardSize(width: object.size[0], height: object.size[1]), points: points,
            radius: object.radius, text: object.text, fromID: object.fromID, toID: object.toID,
            style: WhiteboardStyle(stroke: object.stroke, fill: object.fill, lineWidth: object.lineWidth,
                                   dashed: object.dashed, roughness: object.roughness,
                                   fillOpacity: object.fillOpacity, opacity: object.opacity),
            z: object.z, seed: object.seed, userLocked: object.userLocked,
            accessibleDescription: object.accessibleDescription)
    }

    private func sanitize(_ text: String) -> String {
        String(text.unicodeScalars.filter { scalar in
            scalar == "\n" || scalar == "\t" || scalar.value >= 32 && scalar.value != 127
        }).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private func validID(_ id: String) -> Bool {
    let bytes = Array(id.utf8)
    return (1...64).contains(bytes.count) && bytes.allSatisfy { byte in
        (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
    }
}

private struct WhiteboardStoredScene: Codable {
    var type: String
    var version: Int
    var display: WhiteboardDisplayFrame
    var camera: WhiteboardCamera
    var style: WhiteboardStyle
    var marks: [WhiteboardMark]
}

