import AppKit
import SwiftUI
import ZeusCore

/// Transparent click-through glass for the whiteboard session.
///
/// The panel is nonactivating and non-opaque. Nothing fills the board: the desktop shows through.
/// `ignoresMouseEvents` stays on over empty glass, including while a capturing tool is armed.
/// A stroke that has started to travel, a hit on ink or a note, and the tool chip accept the pointer.
/// This host does not wrap the explanation overlay
/// or the composer outline. Sibling tools register slots. Sibling scene wiring reads `projection()`
/// and pushes marks back with `adopt(projection:)`.
@MainActor
final class WhiteboardGlassOverlay {
    static let shared = WhiteboardGlassOverlay()

    /// When set, this clock replaces the host's local playhead. A voice sibling can supply the
    /// audio playhead here. Nil keeps the local presentation clock, which is not a speech estimate.
    var externalPlayhead: (@MainActor () -> Double?)?
    /// Reference tools fill slot ids that are still empty. Set this false before `show` when a
    /// sibling has already registered the tools that should appear.
    var usesReferenceTools = true

    /// Persists user-owned `.persistent` marks through `WhiteboardSceneStore` when non-nil.
    var persistentStoreURL: URL? = WhiteboardGlassOverlay.defaultStoreURL()

    private var session: WhiteboardOverlaySession?
    private var tools = WhiteboardToolRegistry()
    private let model = WhiteboardGlassModel()
    private var panel: WhiteboardGlassPanel?
    private var tracker: Timer?
    private var screenObserver: NSObjectProtocol?
    private var visibleInShare = false
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var keyMonitor: Any?
    private var globalKeyMonitor: Any?
    private var visible = WhiteboardRect(x: 0, y: 0, width: 1, height: 1)
    private var lastSample = Date()
    private var restoredPersistent = false

    private init() {}

    var isVisible: Bool { panel?.isVisible == true }
    var ownedWindows: [NSWindow] { panel.map { [$0] } ?? [] }

    func registerTool(_ slot: WhiteboardToolSlot) {
        tools.register(slot, replace: true)
        refresh(pointer: nil)
    }

    func projection() -> WhiteboardSceneProjection? { session?.projection() }

    @discardableResult
    func adopt(_ marks: [WhiteboardMark]) -> WhiteboardAdoptResult {
        guard var session else { return WhiteboardAdoptResult(applied: [], conflicts: marks.map(\.id)) }
        let result = session.adopt(marks)
        self.session = session
        refresh(pointer: nil)
        return result
    }

    @discardableResult
    func adopt(projection: WhiteboardSceneProjection) -> WhiteboardAdoptResult {
        guard var session else { return WhiteboardAdoptResult(applied: [], conflicts: projection.objects.map(\.id)) }
        let result = session.adopt(projection: projection)
        self.session = session
        refresh(pointer: nil)
        return result
    }

    @discardableResult
    func present(scene: VoiceVisualScene, bridge: WhiteboardCueBridge) -> WhiteboardAdoptResult {
        if session == nil { show() }
        guard var session else { return WhiteboardAdoptResult(applied: [], conflicts: Array(scene.objects.keys)) }
        let result = WhiteboardSceneLink.present(scene, bridge: bridge, on: &session)
        self.session = session
        refresh(pointer: nil)
        return result
    }

    func sync(bridge: WhiteboardCueBridge) {
        guard var session else { return }
        WhiteboardSceneLink.sync(bridge, on: &session)
        self.session = session
        refresh(pointer: nil)
    }

    var currentPlayheadMs: Double { session?.playheadMs ?? 0 }

    /// Opens the transparent glass whiteboard for an animated LLM explanation, clearing prior
    /// turn-scoped marks while keeping user-owned persistent marks untouched.
    @discardableResult
    func beginExplanation(title: String) -> WhiteboardDisplayFrame? {
        show()
        guard var session else { return nil }
        _ = session.clear(scope: .turn)
        session.setPlayhead(ms: 0)
        session.setReduceMotion(Motion.reduced)
        session.play()
        self.session = session
        model.explanationTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
        return session.display
    }

    /// Updates the subtle floating explanation title banner once the model emits its topic title.
    func updateExplanationTitle(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.explanationTitle = trimmed
    }

    /// Adopts one beat's assistant marks and reveal cues onto the live running whiteboard clock.
    @discardableResult
    func revealExplanationMarks(_ marks: [WhiteboardMark], cues: [WhiteboardCue]) -> WhiteboardAdoptResult {
        guard !marks.isEmpty else { return WhiteboardAdoptResult(applied: [], conflicts: []) }
        if session == nil || !isVisible { show() }
        guard var session else { return WhiteboardAdoptResult(applied: [], conflicts: marks.map(\.id)) }
        let result = session.adopt(marks)
        for cue in cues {
            _ = session.addCue(cue)
        }
        session.setReduceMotion(Motion.reduced)
        session.play()
        self.session = session
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
        return result
    }

    /// Clears explanation turn marks and banner without erasing user persistent strokes.
    func endExplanation(hideIfEmpty: Bool = false) {
        model.explanationTitle = nil
        clearTurnMarks()
        if hideIfEmpty, let session, session.marks.isEmpty {
            hide()
        }
    }

    /// Clears assistant/turn-scoped marks (for example on barge-in or turn end) while preserving user persistent marks.
    func clearTurnMarks() {
        guard var session else { return }
        _ = session.clear(scope: .turn)
        self.session = session
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
    }

    func undo() {
        guard var session, session.canUndo else { return }
        session.undo()
        self.session = session
        savePersistentMarks()
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
    }

    func redo() {
        guard var session, session.canRedo else { return }
        session.redo()
        self.session = session
        savePersistentMarks()
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
    }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func show() {
        guard let screen = Self.screenUnderPointer() else { return }
        if usesReferenceTools { WhiteboardHostTools.installReference(into: &tools) }
        let frame = Self.displayFrame(for: screen)
        if session == nil, let opened = WhiteboardOverlaySession.open(on: frame) {
            session = opened
        }
        if !restoredPersistent {
            restoredPersistent = true
            restorePersistentMarks()
        }
        session?.disarm()
        session?.play()
        session?.focus(frame)
        session?.setReduceMotion(Motion.reduced)
        visible = Self.visibleRect(on: screen)
        installPanel(on: screen)
        startTracking()
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensChanged() }
            }
        }
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
    }

    func hide() {
        savePersistentMarks()
        stopMonitors()
        tracker?.invalidate()
        tracker = nil
        session?.disarm()
        session?.pause()
        model.explanationTitle = nil
        let retiring = panel
        panel = nil
        model.snapshot = nil
        if let retiring {
            (retiring.contentView as? WhiteboardEventView)?.removeEditor()
            if retiring.isKeyWindow { retiring.resignKey() }
            retiring.orderOut(nil)
            retiring.contentView = nil
            retiring.close()
        }
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        self.visibleInShare = visibleInShare
        if let panel {
            ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }

    private func screensChanged() {
        guard isVisible, let screen = Self.screenUnderPointer() else { return }
        session?.focus(Self.displayFrame(for: screen))
        visible = Self.visibleRect(on: screen)
        installPanel(on: screen)
        refresh(pointer: nil)
    }

    private func installPanel(on screen: NSScreen) {
        let frame = screen.frame
        let glass: WhiteboardGlassPanel
        if let panel {
            glass = panel
            glass.setFrame(frame, display: false)
        } else {
            glass = WhiteboardGlassPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                         backing: .buffered, defer: false)
            glass.backgroundColor = .clear
            glass.hasShadow = false
            glass.animationBehavior = .none
            glass.isReleasedWhenClosed = false
            glass.hidesOnDeactivate = false
            glass.level = .floating
            glass.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            glass.isMovable = false
            glass.becomesKeyOnlyIfNeeded = true
            panel = glass
        }
        // NSWindow.isOpaque is mutable. Assign it; a read-only override does not compile.
        glass.isOpaque = false
        ZeusWindowSharing.apply(to: glass, visibleInShare: visibleInShare, surface: .zeusStandard)
        let root: WhiteboardEventView
        if let existing = glass.contentView as? WhiteboardEventView {
            root = existing
            root.frame = CGRect(origin: .zero, size: frame.size)
        } else {
            root = WhiteboardEventView(frame: CGRect(origin: .zero, size: frame.size))
            root.autoresizingMask = [.width, .height]
            glass.contentView = root
        }
        root.onEvent = { [weak self] event in self?.handle(event) }
        root.onChip = { [weak self] id in self?.pressChip(id) }
        root.onCommitEditor = { [weak self] in self?.finishEditor(commit: true) }
        root.onCancelEditor = { [weak self] in self?.finishEditor(commit: false) }
        glass.setAccessibilityElement(false)
        glass.setAccessibilityHidden(false)
        let canvas = WhiteboardGlassRoot(model: model)
        if let host = root.hosting {
            host.frame = root.bounds
            host.rootView = canvas
        } else {
            let host = ClearGlassHosting(rootView: canvas)
            host.frame = root.bounds
            host.autoresizingMask = [.width, .height]
            host.wantsLayer = true
            host.layer?.backgroundColor = NSColor.clear.cgColor
            host.layer?.isOpaque = false
            root.hosting = host
            root.addSubview(host)
        }
        glass.ignoresMouseEvents = true
        glass.allowsKey = false
        glass.orderFrontRegardless()
    }

    private func startTracking() {
        stopMonitors()
        tracker?.invalidate()
        lastSample = Date()
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.sample(event, global: false) }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.sample(event, global: true) }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleLocalKey(event) ?? false }
            return handled ? nil : event
        }
        if AccessibilityGate.trusted {
            globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53 else { return }
                let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
                guard mods.isEmpty else { return }
                MainActor.assumeIsolated {
                    guard let self, self.isVisible, self.model.explanationTitle != nil else { return }
                    if WhiteboardExplainPresenter.shared.hasActiveSession {
                        WhiteboardExplainPresenter.shared.stop(hideIfEmpty: true)
                    } else {
                        self.hide()
                    }
                }
            }
        }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tracker = timer
        if let panel { applyPointer(localPoint(NSEvent.mouseLocation, on: panel), event: nil, global: true) }
    }

    private func stopMonitors() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        localMonitor = nil
        globalMonitor = nil
        keyMonitor = nil
        globalKeyMonitor = nil
    }

    private func handleLocalKey(_ event: NSEvent) -> Bool {
        guard isVisible, var session else { return false }
        guard session.interaction != .editingText else { return false }
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if event.keyCode == 53, mods.isEmpty {
            if session.interaction != .passive || session.armedToolID != nil {
                session.disarm()
                self.session = session
                refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
            } else {
                if WhiteboardExplainPresenter.shared.hasActiveSession {
                    WhiteboardExplainPresenter.shared.stop(hideIfEmpty: true)
                } else {
                    hide()
                }
            }
            return true
        }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods == .command, key == "z" {
            undo()
            return true
        }
        if mods == [.command, .shift], key == "z" {
            redo()
            return true
        }
        if mods == .command, event.keyCode == 51 {
            clearTurnMarks()
            return true
        }
        return false
    }

    /// Mouse movement updates the hit flag immediately. The 30 Hz timer only advances the clock
    /// and repeats the same sample so a click is not waiting on the next tick.
    private func sample(_ event: NSEvent, global: Bool) {
        guard let panel else { return }
        let point = event.window === panel
            ? localPoint(event.locationInWindow, in: panel)
            : localPoint(NSEvent.mouseLocation, on: panel)
        applyPointer(point, event: event, global: global)
    }

    private func applyPointer(_ point: WhiteboardPoint, event: NSEvent?, global: Bool) {
        guard var session, let panel else { return }
        let size = panelSize(panel)
        let editor = editorBounds(session)
        if let event, global || event.window !== panel {
            switch event.type {
            case .leftMouseDown:
                // Click-through glass does not own this mouse-down. Remember the press.
                // Entering `.drawing` here would accept later clicks until hide or disarm.
                if panel.ignoresMouseEvents, session.interaction == .armed,
                   session.capturesEmptyGlass(tools: tools),
                   session.hit(panel: point, panelSize: size, tools: tools, editorBounds: editor, visible: visible) == .none {
                    session.pointerDown(at: point, panelSize: size, tools: tools, editorBounds: editor, visible: visible)
                }
            case .leftMouseDragged:
                if session.hasLatentEmptyPress || session.interaction == .drawing {
                    session.pointerMove(to: point, tools: tools)
                }
            case .leftMouseUp:
                if session.hasLatentEmptyPress || session.interaction == .drawing {
                    session.pointerUp(at: point, tools: tools)
                    presentEditorIfNeeded(session, on: panel)
                    self.session = session
                    savePersistentMarks()
                }
            case .mouseMoved:
                // A move with the button up is not the stroke. A move with the button down
                // arrives as a drag, so this does not drop a press that is about to travel.
                if session.hasLatentEmptyPress, NSEvent.pressedMouseButtons & 1 == 0 {
                    session.cancelLatentEmptyPress()
                }
            default:
                break
            }
        }
        self.session = session
        let liveEditor = editorBounds(session)
        applyPolicy(session.policy(at: point, panelSize: size, tools: tools, editorBounds: liveEditor, visible: visible), on: panel)
        refresh(pointer: point)
        updateAccessibility(pointer: point)
    }

    private func tick() {
        guard var session, let panel else { return }
        let now = Date()
        let delta = now.timeIntervalSince(lastSample) * 1000
        lastSample = now
        if let external = externalPlayhead?() {
            session.setPlayhead(ms: external)
        } else {
            session.advanceClock(byMs: delta)
        }
        session.setReduceMotion(Motion.reduced)
        self.session = session
        applyPointer(localPoint(NSEvent.mouseLocation, on: panel), event: nil, global: true)
    }

    private func handle(_ event: NSEvent) {
        guard var session, let panel else { return }
        let point = localPoint(event.locationInWindow, in: panel)
        let size = panelSize(panel)
        switch event.type {
        case .leftMouseDown:
            commitEditor(into: &session)
            session.pointerDown(at: point, panelSize: size, tools: tools, editorBounds: editorBounds(session), visible: visible)
            if session.interaction == .editingText,
               session.hit(panel: point, panelSize: size, tools: tools, editorBounds: editorBounds(session), visible: visible) != .none {
                panel.allowsKey = true
                panel.makeKey()
            }
        case .leftMouseDragged:
            session.pointerMove(to: point, tools: tools)
        case .leftMouseUp:
            session.pointerUp(at: point, tools: tools)
            presentEditorIfNeeded(session, on: panel)
            self.session = session
            savePersistentMarks()
        case .scrollWheel:
            let factor = event.scrollingDeltaY > 0 ? 1.08 : 0.92
            session.zoom(by: factor, around: point)
        default:
            break
        }
        self.session = session
        applyPolicy(session.policy(at: point, panelSize: size, tools: tools, editorBounds: editorBounds(session), visible: visible), on: panel)
        refresh(pointer: point)
    }

    private func pressChip(_ id: String) {
        guard var session, let panel else { return }
        let layout = session.chipLayout(panelSize: panelSize(panel), tools: tools, visible: visible)
        guard let button = layout.buttons.first(where: { $0.id == id }) else { return }
        let point = WhiteboardPoint(x: button.frame.midX, y: button.frame.midY)
        commitEditor(into: &session)
        session.pointerDown(at: point, panelSize: panelSize(panel), tools: tools, visible: visible)
        self.session = session
        applyPolicy(session.policy(at: point, panelSize: panelSize(panel), tools: tools, visible: visible), on: panel)
        refresh(pointer: point)
    }

    private func presentEditorIfNeeded(_ session: WhiteboardOverlaySession, on panel: WhiteboardGlassPanel) {
        guard let field = editorBounds(session), let id = session.editingID,
              let root = panel.contentView as? WhiteboardEventView else {
            (panel.contentView as? WhiteboardEventView)?.removeEditor()
            return
        }
        let text = session.marks.first { $0.id == id }?.text ?? ""
        root.showEditor(id: id, text: text.isEmpty ? "Text" : text, frame: field)
        panel.ignoresMouseEvents = false
        panel.allowsKey = true
        panel.makeKey()
        if let editor = root.editor {
            panel.makeFirstResponder(editor)
        }
    }

    private func finishEditor(commit: Bool) {
        guard var session, let panel else { return }
        if commit {
            commitEditor(into: &session)
        } else {
            (panel.contentView as? WhiteboardEventView)?.removeEditor()
            session.cancelTextEdit()
        }
        self.session = session
        if commit { savePersistentMarks() }
        let point = localPoint(NSEvent.mouseLocation, on: panel)
        applyPolicy(session.policy(at: point, panelSize: panelSize(panel), tools: tools, editorBounds: editorBounds(session), visible: visible), on: panel)
        refresh(pointer: point)
    }

    private func commitEditor(into session: inout WhiteboardOverlaySession) {
        guard let root = panel?.contentView as? WhiteboardEventView, let editor = root.editor else { return }
        let text = editor.stringValue
        let id = root.editorMarkID
        root.removeEditor()
        if let id, !session.commitText(id: id, text: text) {
            session.cancelTextEdit()
        }
    }

    private func applyPolicy(_ policy: WhiteboardChromePolicy, on panel: WhiteboardGlassPanel) {
        panel.ignoresMouseEvents = policy.ignoresMouseEvents
        panel.allowsKey = policy.canBecomeKey
        // Empty glass is never the key window. Key and click-through do not overlap.
        if !policy.canBecomeKey, panel.isKeyWindow { panel.resignKey() }
    }

    private func refresh(pointer: WhiteboardPoint?) {
        guard let session, let panel else { return }
        let editor = editorBounds(session)
        model.snapshot = session.snapshot(panelSize: panelSize(panel), tools: tools, pointer: pointer,
                                          visible: visible, editorBounds: editor)
        (panel.contentView as? WhiteboardEventView)?.syncChips(model.snapshot?.chip)
    }

    private func updateAccessibility(pointer: WhiteboardPoint) {
        guard let panel, let session else { return }
        panel.setAccessibilityElement(false)
        panel.setAccessibilityHidden(false)
        let editor = editorBounds(session)
        if case .mark(let id) = session.hit(panel: pointer, panelSize: panelSize(panel), tools: tools,
                                            editorBounds: editor, visible: visible),
           let mark = session.marks.first(where: { $0.id == id }) {
            panel.setAccessibilityLabel(mark.accessibleDescription)
        }
    }

    private func editorBounds(_ session: WhiteboardOverlaySession) -> WhiteboardRect? {
        guard session.interaction == .editingText, let id = session.editingID,
              let mark = session.presentedMarks().first(where: { $0.id == id }) else { return nil }
        return WhiteboardEditorFrame.bounds(around: mark.bounds)
    }

    private func savePersistentMarks() {
        guard !TopBarStyle.isSnapshot, let url = persistentStoreURL, let session else { return }
        let persistentOnly = session.projection().objects.filter { $0.scope == "persistent" }
        let projection = WhiteboardSceneProjection(
            displayID: session.display.displayID,
            width: session.display.width,
            height: session.display.height,
            backingScale: session.display.backingScale,
            objects: persistentOnly
        )
        let base = VoiceVisualScene(sessionId: "whiteboard", turnId: "persistent", generationId: "persistent")
        guard let merged = try? WhiteboardSceneLink.merge(projection, into: base) else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? WhiteboardSceneStore.save(merged, to: url)
    }

    private func restorePersistentMarks() {
        guard !TopBarStyle.isSnapshot, let url = persistentStoreURL,
              FileManager.default.fileExists(atPath: url.path),
              var session,
              let loaded = try? WhiteboardSceneStore.load(from: url) else { return }
        _ = WhiteboardSceneLink.adopt(loaded, on: &session)
        self.session = session
    }

    private static func defaultStoreURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Zeus/whiteboard-scene.json")
    }

    private static func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(pointer) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private static func visibleRect(on screen: NSScreen) -> WhiteboardRect {
        let full = screen.frame
        let live = screen.visibleFrame
        let x = Double(live.minX - full.minX)
        let y = Double(full.maxY - live.maxY)
        return WhiteboardRect(x: max(0, x), y: max(0, y), width: Double(live.width), height: Double(live.height))
    }

    private func panelSize(_ panel: NSPanel) -> WhiteboardSize {
        WhiteboardSize(width: Double(panel.frame.width), height: Double(panel.frame.height))
    }

    private func localPoint(_ global: NSPoint, on panel: NSPanel) -> WhiteboardPoint {
        WhiteboardCoordinates.local(
            fromGlobal: WhiteboardPoint(x: Double(global.x), y: Double(global.y)),
            display: Self.displayFrame(panel: panel))
    }

    private func localPoint(_ windowPoint: NSPoint, in panel: NSPanel) -> WhiteboardPoint {
        WhiteboardPoint(x: Double(windowPoint.x), y: Double(panel.frame.height) - Double(windowPoint.y))
    }

    private static func displayFrame(for screen: NSScreen) -> WhiteboardDisplayFrame {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return WhiteboardDisplayFrame(
            displayID: number?.uint32Value ?? 1,
            globalX: Double(screen.frame.origin.x), globalY: Double(screen.frame.origin.y),
            width: Double(screen.frame.width), height: Double(screen.frame.height),
            backingScale: Double(screen.backingScaleFactor))
    }

    private static func displayFrame(panel: NSPanel) -> WhiteboardDisplayFrame {
        if let screen = panel.screen
            ?? NSScreen.screens.first(where: { $0.frame.equalTo(panel.frame) })
            ?? NSScreen.main
            ?? NSScreen.screens.first {
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return WhiteboardDisplayFrame(
                displayID: number?.uint32Value ?? 1,
                globalX: Double(panel.frame.origin.x), globalY: Double(panel.frame.origin.y),
                width: Double(panel.frame.width), height: Double(panel.frame.height),
                backingScale: Double(screen.backingScaleFactor))
        }
        return WhiteboardDisplayFrame(
            displayID: 1,
            globalX: Double(panel.frame.origin.x), globalY: Double(panel.frame.origin.y),
            width: Double(panel.frame.width), height: Double(panel.frame.height),
            backingScale: Double(panel.backingScaleFactor))
    }
}

private final class WhiteboardGlassPanel: NSPanel {
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        let passesThrough = MainActor.assumeIsolated { ignoresMouseEvents }
        return passesThrough ? nil : super.accessibilityHitTest(point)
    }
}

@MainActor @Observable
private final class WhiteboardGlassModel {
    var snapshot: WhiteboardOverlaySnapshot?
    var explanationTitle: String?
}

private struct WhiteboardGlassRoot: View {
    let model: WhiteboardGlassModel

    var body: some View {
        let snapshot = model.snapshot
        let bannerTitle = model.explanationTitle
        Canvas { context, size in
            guard let snapshot else { return }
            for mark in snapshot.marks {
                Self.draw(mark, in: &context)
            }
            if let bannerTitle, !bannerTitle.isEmpty {
                let text = "\(bannerTitle)  \u{00B7}  Esc to clear"
                let pillWidth = min(max(Double(text.count) * 7.6 + 28, 180), max(220, Double(size.width) * 0.45))
                let pillRect = CGRect(x: (Double(size.width) - pillWidth) / 2, y: 54, width: pillWidth, height: 30)
                let pill = Path(roundedRect: pillRect, cornerRadius: 15)
                context.fill(pill, with: .color(Color.black.opacity(0.74)))
                context.stroke(pill, with: .color(Color.white.opacity(0.18)), lineWidth: 1)
                context.draw(
                    Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.white.opacity(0.95)),
                    in: pillRect.insetBy(dx: 12, dy: 6)
                )
            }
            let chip = snapshot.chip
            guard chip.frame.width > 1, chip.frame.height > 1 else { return }
            let plate = Path(roundedRect: Self.cg(chip.frame), cornerRadius: 14)
            context.fill(plate, with: .color(Color.black.opacity(WhiteboardChromePolicy.chipFillOpacity)))
            for button in chip.buttons {
                let selected = snapshot.armedToolTitle == button.title
                let pill = Path(roundedRect: Self.cg(button.frame), cornerRadius: 8)
                context.fill(pill, with: .color(Color.white.opacity(selected ? 0.16 : 0.06)))
                context.draw(Text(button.title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white),
                             in: Self.cg(button.frame.insetBy(dx: 4, dy: 4)))
            }
        }
        .background(Color.clear)
        .allowsHitTesting(false)
    }

    private static func draw(_ mark: WhiteboardPresentedMark, in context: inout GraphicsContext) {
        let color = ink(mark.stroke)
        let width = max(1, mark.lineWidth)
        let strokeWidth = CGFloat(width)
        let style = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round,
                                dash: mark.dashed ? [strokeWidth * 2.2, strokeWidth * 1.6] : [])
        if mark.fillOpacity > 0, mark.bounds.width > 1, mark.bounds.height > 1 {
            let wash = ink(mark.fill == "clear" ? mark.stroke : mark.fill).opacity(mark.fillOpacity * mark.opacity)
            context.fill(Path(roundedRect: cg(mark.bounds), cornerRadius: mark.kind == .card ? 12 : 8), with: .color(wash))
        }
        if mark.points.count >= 2 {
            var path = Path()
            path.addLines(mark.points.map { CGPoint(x: $0.x, y: $0.y) })
            context.stroke(path, with: .color(Color.black.opacity(0.45 * mark.opacity)),
                           style: StrokeStyle(lineWidth: strokeWidth + 3.0, lineCap: .round, lineJoin: .round))
            context.stroke(path, with: .color(color.opacity(mark.opacity)), style: style)
            if mark.arrow, mark.points.count >= 2 {
                let tip = mark.points[mark.points.count - 1]
                let before = mark.points[mark.points.count - 2]
                let angle = atan2(tip.y - before.y, tip.x - before.x)
                let length = min(20, max(9, width * 3.2))
                var head = Path()
                head.move(to: CGPoint(x: tip.x, y: tip.y))
                head.addLine(to: CGPoint(x: tip.x - length * cos(angle - 0.45), y: tip.y - length * sin(angle - 0.45)))
                head.addLine(to: CGPoint(x: tip.x - length * cos(angle + 0.45), y: tip.y - length * sin(angle + 0.45)))
                head.closeSubpath()
                context.fill(head, with: .color(color.opacity(mark.opacity)))
            }
        } else if mark.kind == .point, let center = mark.points.first {
            let radius = 5.0
            context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(color.opacity(mark.opacity)))
        }
        if !mark.text.isEmpty, mark.kind == .label || mark.kind == .badge || mark.kind == .pill || mark.kind == .card {
            let radius: CGFloat = mark.kind == .card ? 12 : (mark.kind == .pill || mark.kind == .badge ? 14 : 7)
            let box = Path(roundedRect: cg(mark.bounds), cornerRadius: radius)
            context.fill(box, with: .color(Color.black.opacity(0.76 * mark.opacity)))
            context.stroke(box, with: .color(color.opacity(0.7 * mark.opacity)), lineWidth: 1.25)
            context.draw(Text(mark.text).font(.system(size: mark.kind == .card ? 13.5 : 12.5, weight: .semibold)).foregroundStyle(Color.white.opacity(mark.opacity)),
                         in: cg(mark.bounds.insetBy(dx: 10, dy: 5)))
        }
    }

    private static func cg(_ rect: WhiteboardRect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: max(0, rect.width), height: max(0, rect.height))
    }

    private static func ink(_ name: String) -> Color {
        switch name {
        case "red": Theme.danger
        case "blue": Theme.sky
        case "green": Theme.leaf
        case "orange": Theme.ember
        case "purple": Theme.accent
        case "cyan": Color(red: 0.35, green: 0.85, blue: 0.9)
        case "clear": Color.white.opacity(0)
        default: Color.white
        }
    }
}

private final class ClearGlassHosting: NSHostingView<WhiteboardGlassRoot> {
    override var isOpaque: Bool { false }
}

private final class WhiteboardEventView: NSView, NSTextFieldDelegate {
    var onEvent: ((NSEvent) -> Void)?
    var onChip: ((String) -> Void)?
    var onCommitEditor: (() -> Void)?
    var onCancelEditor: (() -> Void)?
    weak var hosting: ClearGlassHosting?
    private(set) var editorMarkID: String?
    private(set) var editor: NSTextField?
    private var chipButtons: [NSButton] = []

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        for button in chipButtons where button.frame.contains(local) { return button }
        if let editor, editor.frame.contains(local) { return editor }
        return self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onEvent?(event) }
    override func mouseDragged(with event: NSEvent) { onEvent?(event) }
    override func mouseUp(with event: NSEvent) { onEvent?(event) }
    override func scrollWheel(with event: NSEvent) { onEvent?(event) }

    func syncChips(_ layout: WhiteboardChipLayout?) {
        let items = layout?.buttons ?? []
        if chipButtons.count != items.count {
            chipButtons.forEach { $0.removeFromSuperview() }
            chipButtons = items.map { _ in
                let button = NSButton(title: "", target: self, action: #selector(chipPressed(_:)))
                button.isBordered = false
                button.wantsLayer = true
                // Canvas draws the visible chip plate, selection pill, and label; keep the NSButton
                // hit/accessibility overlay transparent so labels never double-draw.
                button.layer?.backgroundColor = NSColor.clear.cgColor
                button.setAccessibilityRole(.button)
                addSubview(button)
                return button
            }
        }
        for (button, item) in zip(chipButtons, items) {
            button.title = ""
            button.identifier = NSUserInterfaceItemIdentifier(item.id)
            button.setAccessibilityLabel(item.title)
            button.setAccessibilityElement(true)
            button.frame = CGRect(x: item.frame.x, y: Double(bounds.height) - item.frame.maxY,
                                  width: item.frame.width, height: item.frame.height)
        }
    }

    @objc private func chipPressed(_ sender: NSButton) {
        onChip?(sender.identifier?.rawValue ?? "")
    }

    func showEditor(id: String, text: String, frame: WhiteboardRect) {
        let field = editor ?? NSTextField(frame: .zero)
        if editorMarkID != id { field.stringValue = text }
        editorMarkID = id
        field.delegate = self
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.textColor = .white
        field.font = .systemFont(ofSize: 14, weight: .medium)
        field.focusRingType = .none
        field.isEditable = true
        field.isSelectable = true
        field.frame = CGRect(x: frame.x, y: Double(bounds.height) - frame.maxY, width: frame.width, height: frame.height)
        if editor == nil {
            editor = field
            addSubview(field)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onCommitEditor?()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onCancelEditor?()
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard editor != nil else { return }
        onCommitEditor?()
    }

    func removeEditor() {
        editor?.delegate = nil
        editor?.removeFromSuperview()
        editor = nil
        editorMarkID = nil
    }
}
