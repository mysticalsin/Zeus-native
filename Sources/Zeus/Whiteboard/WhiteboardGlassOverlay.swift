import AppKit
import QuartzCore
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

    /// Invoked with the live global AppKit screen coordinate of the currently drawing pen tip during
    /// an explanation animation, or `nil` once strokes settle. `WhiteboardExplainPresenter` uses this
    /// to glide Zeus's buddy spark right alongside the active ink.
    var onActiveDrawTip: (@MainActor (CGPoint?) -> Void)?

    /// Invoked when the glass panel hides so active explanation tasks cancel instead of re-opening it.
    var onOverlayHidden: (@MainActor () -> Void)?

    private var session: WhiteboardOverlaySession?
    private var tools = WhiteboardToolRegistry()
    private let model = WhiteboardGlassModel()
    private var panel: WhiteboardGlassPanel?
    private var tracker: Timer?
    private var displayLink: CADisplayLink?
    private var displayLinkProxy: WhiteboardDisplayLinkProxy?
    private var screenObserver: NSObjectProtocol?
    private var visibleInShare = false
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var keyMonitor: Any?
    private var globalKeyMonitor: Any?
    private var visible = WhiteboardRect(x: 0, y: 0, width: 1, height: 1)
    private var lastSample = Date()
    private var restoredPersistent = false
    private var lastSentDrawTipNil = true
    private var lastResolvedHit: WhiteboardHit = .none
    private var lastResolvedPolicy: WhiteboardChromePolicy?

    private init() {}

    var isVisible: Bool { panel?.isVisible == true }
    var ownedWindows: [NSWindow] { panel.map { [$0] } ?? [] }

    /// Concise summary of currently visible assistant turn marks for follow-up explanations.
    func activeTurnMarkSummaries() -> [String] {
        guard let session else { return [] }
        return session.marks
            .filter { $0.scope == .turn && $0.owner == .assistant }
            .prefix(16)
            .map { mark in
                if !mark.text.isEmpty {
                    return "\(mark.id) (\(mark.kind.rawValue): \(mark.text.prefix(32)))"
                }
                return "\(mark.id) (\(mark.kind.rawValue))"
            }
    }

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
        wakeClock()
        refresh(pointer: nil)
        return result
    }

    func sync(bridge: WhiteboardCueBridge) {
        guard var session else { return }
        WhiteboardSceneLink.sync(bridge, on: &session)
        self.session = session
        wakeClock()
        refresh(pointer: nil)
    }

    var currentPlayheadMs: Double { session?.playheadMs ?? 0 }

    /// Opens the transparent glass whiteboard for an animated LLM explanation, clearing prior
    /// turn-scoped marks while keeping user-owned persistent marks untouched.
    @discardableResult
    func beginExplanation(title: String, keepExisting: Bool = false) -> WhiteboardDisplayFrame? {
        show()
        guard var session else { return nil }
        if !keepExisting {
            _ = session.clear(scope: .turn)
            session.setPlayhead(ms: 0)
        } else {
            session.pruneCompletedCues()
        }
        session.setReduceMotion(Motion.reduced)
        session.play()
        self.session = session
        model.explanationTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        model.showToolbarDuringExplanation = false
        wakeClock()
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
        return session.display
    }

    /// Updates the subtle floating explanation title banner once the model emits its topic title.
    func updateExplanationTitle(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.explanationTitle = trimmed
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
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
        wakeClock()
        refresh(pointer: panel.map { localPoint(NSEvent.mouseLocation, on: $0) })
        return result
    }

    /// Clears explanation turn marks and banner without erasing user persistent strokes.
    func endExplanation(hideIfEmpty: Bool = false) {
        model.explanationTitle = nil
        model.showToolbarDuringExplanation = false
        model.bannerLayout = nil
        clearActiveDrawTip()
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
        stopClock()
        clearActiveDrawTip()
        session?.disarm()
        session?.pause()
        model.explanationTitle = nil
        model.showToolbarDuringExplanation = false
        model.bannerLayout = nil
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
        onOverlayHidden?()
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
        startClock()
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
            ZeusWindowSharing.applyCurrent(to: glass)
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
        startClock()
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
        if let panel { applyPointer(localPoint(NSEvent.mouseLocation, on: panel), event: nil, global: true) }
    }

    private func startClock() {
        stopClock()
        lastSample = Date()
        if let screen = panel?.screen ?? Self.screenUnderPointer() {
            let proxy = WhiteboardDisplayLinkProxy { [weak self] in
                self?.tick()
            }
            let link = screen.displayLink(target: proxy, selector: #selector(WhiteboardDisplayLinkProxy.step(_:)))
            link.add(to: .main, forMode: .common)
            displayLinkProxy = proxy
            displayLink = link
        } else {
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            tracker = timer
        }
    }

    private func wakeClock() {
        lastSample = Date()
        if let link = displayLink {
            if link.isPaused { link.isPaused = false }
        } else if tracker == nil, panel != nil {
            startClock()
        }
    }

    private func stopClock() {
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
        tracker?.invalidate()
        tracker = nil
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

    /// True while showing a pure distraction-free HeyClicky explanation (manual bottom toolbar tucked away).
    private func isExplanationToolbarHidden(_ session: WhiteboardOverlaySession) -> Bool {
        guard let title = model.explanationTitle, !title.isEmpty else { return false }
        return !model.showToolbarDuringExplanation && session.interaction == .passive && session.armedToolID == nil
    }

    private func computeBannerLayout(panelSize: WhiteboardSize) -> ExplanationBannerLayout? {
        guard let title = model.explanationTitle, !title.isEmpty else { return nil }
        let displayTitle = String(title.prefix(44))
        let clearW: Double = 68
        let drawW: Double = 54
        let dotAndGaps: Double = 44
        let textW = min(max(Double(displayTitle.count) * 7.4, 72), max(140, panelSize.width * 0.34))
        let pillW = min(panelSize.width - 40, dotAndGaps + textW + drawW + clearW + 24)
        let pillH: Double = 34
        let pillX = (panelSize.width - pillW) / 2
        let pillY = max(48.0, visible.y + 12.0)
        let pillRect = WhiteboardRect(x: pillX, y: pillY, width: pillW, height: pillH)
        let clearRect = WhiteboardRect(x: pillRect.maxX - clearW - 6, y: pillY + 4, width: clearW, height: pillH - 8)
        let drawRect = WhiteboardRect(x: clearRect.x - drawW - 6, y: pillY + 4, width: drawW, height: pillH - 8)
        let titleRect = WhiteboardRect(x: pillX + 26, y: pillY + 6, width: max(40, drawRect.x - (pillX + 32)), height: pillH - 12)
        return ExplanationBannerLayout(
            title: displayTitle,
            pillFrame: pillRect,
            titleFrame: titleRect,
            drawButtonFrame: drawRect,
            clearButtonFrame: clearRect,
            toolbarShown: model.showToolbarDuringExplanation
        )
    }

    private func bannerHit(at point: WhiteboardPoint, layout: ExplanationBannerLayout?) -> String? {
        guard let layout else { return nil }
        if layout.clearButtonFrame.contains(point) { return "explain:clear" }
        if layout.drawButtonFrame.contains(point) { return "explain:draw" }
        return nil
    }

    private func resolveHitAndPolicy(
        at point: WhiteboardPoint,
        session: WhiteboardOverlaySession,
        panelSize: WhiteboardSize,
        editorBounds: WhiteboardRect?
    ) -> (hit: WhiteboardHit, policy: WhiteboardChromePolicy) {
        let banner = computeBannerLayout(panelSize: panelSize)
        if let bannerID = bannerHit(at: point, layout: banner) {
            return (.chip(bannerID), WhiteboardChromePolicy(ignoresMouseEvents: false, canBecomeKey: false))
        }
        let hit = session.hit(panel: point, panelSize: panelSize, tools: tools, editorBounds: editorBounds, visible: visible)
        if isExplanationToolbarHidden(session), case .chip = hit {
            return (.none, WhiteboardChromePolicy(ignoresMouseEvents: true, canBecomeKey: false))
        }
        let policy = WhiteboardChromePolicy.resolve(
            interaction: session.interaction,
            hit: hit,
            capturesEmptyGlass: session.capturesEmptyGlass(tools: tools)
        )
        return (hit, policy)
    }

    /// Mouse movement updates the hit flag immediately. The display link advances the clock
    /// at display refresh rate while cues animate and sleeps once all cues settle.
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
                if (NSEvent.pressedMouseButtons & 1) == 0 {
                    if session.hasLatentEmptyPress {
                        session.cancelLatentEmptyPress()
                    }
                    if session.interaction == .drawing || session.isMovingSelection {
                        session.pointerUp(at: point, tools: tools)
                        presentEditorIfNeeded(session, on: panel)
                        self.session = session
                        savePersistentMarks()
                    }
                }
            default:
                break
            }
        }
        self.session = session
        let liveEditor = editorBounds(session)
        let resolved = resolveHitAndPolicy(at: point, session: session, panelSize: size, editorBounds: liveEditor)
        applyPolicy(resolved.policy, on: panel)
        let hoverChanged = resolved.hit != lastResolvedHit || resolved.policy != lastResolvedPolicy
        lastResolvedHit = resolved.hit
        lastResolvedPolicy = resolved.policy
        let isMouseMovedOnly = event?.type == .mouseMoved
        let shouldRefresh = !isMouseMovedOnly
            || hoverChanged
            || session.hasActiveCues
            || session.interaction == .drawing
            || session.isMovingSelection
            || model.snapshot == nil
        if shouldRefresh {
            refresh(pointer: point)
        }
        if hoverChanged {
            updateAccessibility(hit: resolved.hit)
        }
    }

    private func tick() {
        guard var session, let panel else { return }
        let now = Date()
        let delta = now.timeIntervalSince(lastSample) * 1000
        lastSample = now
        let hasExternal = externalPlayhead != nil
        if let external = externalPlayhead?() {
            session.setPlayhead(ms: external)
        } else {
            session.advanceClock(byMs: delta)
        }
        let pointer = localPoint(NSEvent.mouseLocation, on: panel)
        if (session.interaction == .drawing || session.isMovingSelection), (NSEvent.pressedMouseButtons & 1) == 0 {
            session.pointerUp(at: pointer, tools: tools)
            presentEditorIfNeeded(session, on: panel)
            savePersistentMarks()
        }
        session.setReduceMotion(Motion.reduced)
        self.session = session
        let size = panelSize(panel)
        let liveEditor = editorBounds(session)
        let resolved = resolveHitAndPolicy(at: pointer, session: session, panelSize: size, editorBounds: liveEditor)
        applyPolicy(resolved.policy, on: panel)
        lastResolvedHit = resolved.hit
        lastResolvedPolicy = resolved.policy
        refresh(pointer: pointer)
        publishActiveDrawTip(on: panel)
        if !hasExternal, !session.hasActiveCues, session.interaction != .drawing, !session.isMovingSelection {
            displayLink?.isPaused = true
            tracker?.invalidate()
            tracker = nil
        }
    }

    private func publishActiveDrawTip(on panel: NSPanel) {
        guard model.explanationTitle != nil, let snapshot = model.snapshot else {
            clearActiveDrawTip()
            return
        }
        if let active = snapshot.marks.last(where: { !$0.kind.isTextBox && $0.reveal > 0.01 && $0.reveal < 0.995 && !$0.points.isEmpty }),
           let tip = active.points.last {
            let global = WhiteboardCoordinates.global(fromLocal: tip, display: Self.displayFrame(panel: panel))
            lastSentDrawTipNil = false
            onActiveDrawTip?(CGPoint(x: global.x, y: global.y))
        } else {
            clearActiveDrawTip()
        }
    }

    private func clearActiveDrawTip() {
        guard !lastSentDrawTipNil else { return }
        lastSentDrawTipNil = true
        onActiveDrawTip?(nil)
    }

    private func handle(_ event: NSEvent) {
        guard var session, let panel else { return }
        let point = localPoint(event.locationInWindow, in: panel)
        let size = panelSize(panel)
        switch event.type {
        case .leftMouseDown:
            if let bannerID = bannerHit(at: point, layout: computeBannerLayout(panelSize: size)) {
                pressChip(bannerID)
                return
            }
            if isExplanationToolbarHidden(session),
               case .chip = session.hit(panel: point, panelSize: size, tools: tools, editorBounds: editorBounds(session), visible: visible) {
                return
            }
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
        let resolved = resolveHitAndPolicy(at: point, session: session, panelSize: size, editorBounds: editorBounds(session))
        applyPolicy(resolved.policy, on: panel)
        refresh(pointer: point)
    }

    private func pressChip(_ id: String) {
        if id == "explain:clear" {
            if WhiteboardExplainPresenter.shared.hasActiveSession {
                WhiteboardExplainPresenter.shared.stop(hideIfEmpty: true)
            } else {
                endExplanation(hideIfEmpty: true)
            }
            return
        }
        if id == "explain:draw" {
            model.showToolbarDuringExplanation.toggle()
            if var session, let panel {
                if !model.showToolbarDuringExplanation {
                    commitEditor(into: &session)
                    (panel.contentView as? WhiteboardEventView)?.removeEditor()
                    session.disarm()
                    self.session = session
                }
                let size = panelSize(panel)
                let pointer = localPoint(NSEvent.mouseLocation, on: panel)
                let resolved = resolveHitAndPolicy(at: pointer, session: session, panelSize: size, editorBounds: editorBounds(session))
                applyPolicy(resolved.policy, on: panel)
                refresh(pointer: pointer)
            }
            return
        }
        guard var session, let panel else { return }
        let size = panelSize(panel)
        let layout = session.chipLayout(panelSize: size, tools: tools, visible: visible)
        guard let button = layout.buttons.first(where: { $0.id == id }) else { return }
        let point = WhiteboardPoint(x: button.frame.midX, y: button.frame.midY)
        commitEditor(into: &session)
        session.pointerDown(at: point, panelSize: size, tools: tools, visible: visible)
        self.session = session
        let resolved = resolveHitAndPolicy(at: point, session: session, panelSize: size, editorBounds: editorBounds(session))
        applyPolicy(resolved.policy, on: panel)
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
        let size = panelSize(panel)
        let point = localPoint(NSEvent.mouseLocation, on: panel)
        let resolved = resolveHitAndPolicy(at: point, session: session, panelSize: size, editorBounds: editorBounds(session))
        applyPolicy(resolved.policy, on: panel)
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
        let size = panelSize(panel)
        let editor = editorBounds(session)
        let snapshot = session.snapshot(panelSize: size, tools: tools, pointer: pointer,
                                        visible: visible, editorBounds: editor)
        let hideToolbar = isExplanationToolbarHidden(session)
        let banner = computeBannerLayout(panelSize: size)
        if model.snapshot != snapshot { model.snapshot = snapshot }
        if model.bannerLayout != banner { model.bannerLayout = banner }
        if model.hideToolbar != hideToolbar { model.hideToolbar = hideToolbar }

        var interactiveButtons: [WhiteboardChipButton] = []
        if !hideToolbar {
            interactiveButtons.append(contentsOf: snapshot.chip.buttons)
        }
        if let banner {
            interactiveButtons.append(WhiteboardChipButton(id: "explain:draw", title: banner.toolbarShown ? "Done" : "Draw", frame: banner.drawButtonFrame))
            interactiveButtons.append(WhiteboardChipButton(id: "explain:clear", title: "Clear", frame: banner.clearButtonFrame))
        }
        (panel.contentView as? WhiteboardEventView)?.syncButtons(interactiveButtons)
    }

    private func updateAccessibility(hit: WhiteboardHit) {
        guard let panel, let session else { return }
        panel.setAccessibilityElement(false)
        panel.setAccessibilityHidden(false)
        if case .mark(let id) = hit,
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

@MainActor
private final class WhiteboardDisplayLinkProxy: NSObject {
    private let onStep: @MainActor () -> Void

    init(onStep: @escaping @MainActor () -> Void) {
        self.onStep = onStep
    }

    @objc func step(_ link: CADisplayLink) {
        onStep()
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

private struct ExplanationBannerLayout: Equatable {
    var title: String
    var pillFrame: WhiteboardRect
    var titleFrame: WhiteboardRect
    var drawButtonFrame: WhiteboardRect
    var clearButtonFrame: WhiteboardRect
    var toolbarShown: Bool
}

@MainActor @Observable
private final class WhiteboardGlassModel {
    var snapshot: WhiteboardOverlaySnapshot?
    var explanationTitle: String?
    var showToolbarDuringExplanation = false
    var hideToolbar = false
    var bannerLayout: ExplanationBannerLayout?
}

private struct WhiteboardGlassRoot: View {
    let model: WhiteboardGlassModel

    var body: some View {
        let snapshot = model.snapshot
        let banner = model.bannerLayout
        let hideToolbar = model.hideToolbar
        let reduced = Motion.reduced
        Canvas { context, _ in
            guard let snapshot else { return }
            for mark in snapshot.marks {
                Self.draw(mark, in: &context, reducedMotion: reduced)
            }
            if let banner {
                Self.drawBanner(banner, in: &context)
            }
            if !hideToolbar {
                Self.drawToolbar(snapshot, in: &context)
            }
        }
        .background(Color.clear)
        .allowsHitTesting(false)
    }

    private static func drawBanner(_ banner: ExplanationBannerLayout, in context: inout GraphicsContext) {
        let pillRect = cg(banner.pillFrame)
        let pill = Path(roundedRect: pillRect, cornerRadius: pillRect.height / 2)
        // Soft diffused elevation shadow so the pill floats crisply below the notch.
        context.stroke(pill, with: .color(Color.black.opacity(0.28)), lineWidth: 5)
        context.fill(pill, with: .color(Color(hex: 0x0B0E14).opacity(0.86)))
        context.stroke(pill, with: .color(Color.white.opacity(0.15)), lineWidth: 1)

        // Glowing Zeus ink indicator dot.
        let dotCenter = CGPoint(x: pillRect.minX + 15, y: pillRect.midY)
        context.fill(Path(ellipseIn: CGRect(x: dotCenter.x - 5.5, y: dotCenter.y - 5.5, width: 11, height: 11)),
                     with: .color(Theme.glow.opacity(0.28)))
        context.fill(Path(ellipseIn: CGRect(x: dotCenter.x - 3.2, y: dotCenter.y - 3.2, width: 6.4, height: 6.4)),
                     with: .color(Theme.glow))

        context.draw(
            Text(banner.title)
                .font(Glass.font(12, .semibold))
                .foregroundStyle(Color.white.opacity(0.94)),
            in: cg(banner.titleFrame)
        )

        let drawRect = cg(banner.drawButtonFrame)
        let drawPill = Path(roundedRect: drawRect, cornerRadius: drawRect.height / 2)
        context.fill(drawPill, with: .color(Color.white.opacity(banner.toolbarShown ? 0.20 : 0.09)))
        context.draw(
            Text(banner.toolbarShown ? "Done" : "Draw")
                .font(Glass.font(11, .semibold))
                .foregroundStyle(Color.white.opacity(0.90)),
            in: drawRect.insetBy(dx: 4, dy: 4)
        )

        let clearRect = cg(banner.clearButtonFrame)
        let clearPill = Path(roundedRect: clearRect, cornerRadius: clearRect.height / 2)
        context.fill(clearPill, with: .color(Color(hex: 0xFB7185).opacity(0.22)))
        context.stroke(clearPill, with: .color(Color(hex: 0xFB7185).opacity(0.48)), lineWidth: 0.9)
        context.draw(
            Text("\u{00D7} Clear")
                .font(Glass.font(11, .semibold))
                .foregroundStyle(Color.white.opacity(0.96)),
            in: clearRect.insetBy(dx: 4, dy: 4)
        )
    }

    private static func drawToolbar(_ snapshot: WhiteboardOverlaySnapshot, in context: inout GraphicsContext) {
        let chip = snapshot.chip
        guard chip.frame.width > 1, chip.frame.height > 1 else { return }
        let plate = Path(roundedRect: cg(chip.frame), cornerRadius: 14)
        context.fill(plate, with: .color(Color.black.opacity(WhiteboardChromePolicy.chipFillOpacity)))
        context.stroke(plate, with: .color(Color.white.opacity(0.12)), lineWidth: 1)
        for button in chip.buttons {
            let selected = snapshot.armedToolTitle == button.title
            let pill = Path(roundedRect: cg(button.frame), cornerRadius: 8)
            context.fill(pill, with: .color(Color.white.opacity(selected ? 0.20 : 0.07)))
            context.draw(Text(button.title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.white),
                         in: cg(button.frame.insetBy(dx: 4, dy: 4)))
        }
    }

    private static func draw(_ mark: WhiteboardPresentedMark, in context: inout GraphicsContext, reducedMotion: Bool) {
        let color = ink(mark.stroke)
        let width = max(1.0, mark.lineWidth)
        let strokeWidth = CGFloat(width)

        if mark.kind.isTextBox {
            drawTextMark(mark, color: color, in: &context, reducedMotion: reducedMotion)
            return
        }

        // 1. Translucent tint wash + Excalidraw diagonal hachure sketch fill for closed shapes.
        if mark.fillOpacity > 0 {
            drawFillAndHachure(mark, color: color, width: width, in: &context)
        }

        // 2. Smooth Excalidraw-style hand-drawn primary + secondary ink strokes.
        if mark.points.count >= 2 {
            let primaryPath = smoothPath(mark.points)
            let dashPattern: [CGFloat] = mark.dashed ? [max(6, strokeWidth * 2.4), max(5, strokeWidth * 1.9)] : []
            let primaryStyle = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round, dash: dashPattern)

            // Dual-layer soft dark contrast halo keeps ink razor-sharp on both light and dark macOS desktops.
            context.stroke(primaryPath, with: .color(Color.black.opacity(0.20 * mark.opacity)),
                           style: StrokeStyle(lineWidth: strokeWidth + 6.5, lineCap: .round, lineJoin: .round, dash: dashPattern))
            context.stroke(primaryPath, with: .color(Color.black.opacity(0.52 * mark.opacity)),
                           style: StrokeStyle(lineWidth: strokeWidth + 2.4, lineCap: .round, lineJoin: .round, dash: dashPattern))
            context.stroke(primaryPath, with: .color(color.opacity(mark.opacity)), style: primaryStyle)

            // Signature Excalidraw second-pass contour stroke.
            if mark.secondaryPoints.count >= 2 {
                let secondaryPath = smoothPath(mark.secondaryPoints)
                let secondStyle = StrokeStyle(lineWidth: max(1.0, strokeWidth * 0.65), lineCap: .round, lineJoin: .round, dash: dashPattern)
                context.stroke(secondaryPath, with: .color(color.opacity(0.56 * mark.opacity)), style: secondStyle)
            }

            // Crisp hand-drawn open V-chevron arrowhead (flicks in smoothly as the arrow tip finishes).
            if mark.arrow, mark.points.count >= 2 {
                drawOpenArrowhead(mark, color: color, width: width, in: &context)
            }

            // Luminous pen-nib glow at the leading edge while a stroke is actively drawing.
            if !reducedMotion, mark.reveal > 0.01, mark.reveal < 0.995, let tip = mark.points.last {
                drawPenNib(at: tip, color: color, opacity: mark.opacity, in: &context)
            }
        } else if mark.kind == .point, let center = mark.points.first {
            let radius = 5.5
            let outer = CGRect(x: center.x - radius - 2, y: center.y - radius - 2, width: (radius + 2) * 2, height: (radius + 2) * 2)
            context.fill(Path(ellipseIn: outer), with: .color(Color.black.opacity(0.48 * mark.opacity)))
            let dot = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: dot), with: .color(color.opacity(mark.opacity)))
        }
    }

    private static func drawFillAndHachure(_ mark: WhiteboardPresentedMark, color: Color, width: Double, in context: inout GraphicsContext) {
        _ = color
        let fillInk = ink(mark.fill == "clear" ? mark.stroke : mark.fill)
        let revealAlpha = mark.reveal >= 0.99 ? 1.0 : min(1.0, mark.reveal * 1.15)
        let boundedFill = min(mark.fillOpacity, WhiteboardLimits.maxFillOpacity)

        if mark.kind == .path || mark.kind == .ink {
            guard mark.points.count >= 4, mark.reveal >= 0.90 else { return }
            let closedDistance = whiteboardDistance(mark.points[0], mark.points[mark.points.count - 1])
            let span = max(mark.bounds.width, mark.bounds.height, 1.0)
            guard closedDistance <= span * 0.28 else { return }
            var closedPath = smoothPath(mark.points)
            closedPath.closeSubpath()
            let fillFade = min(1.0, max(0.0, (mark.reveal - 0.90) / 0.10))
            let wash = fillInk.opacity(boundedFill * 0.55 * mark.opacity * fillFade)
            context.fill(closedPath, with: .color(wash))
            return
        }

        guard mark.bounds.width > 2, mark.bounds.height > 2 else { return }
        let shapePath: Path
        switch mark.kind {
        case .ellipse, .ring:
            shapePath = Path(ellipseIn: cg(mark.bounds))
        case .diamond:
            let pts = WhiteboardSketch.diamond(in: mark.bounds)
            var diamond = Path()
            if let first = pts.first {
                diamond.move(to: CGPoint(x: first.x, y: first.y))
                for p in pts.dropFirst() { diamond.addLine(to: CGPoint(x: p.x, y: p.y)) }
                diamond.closeSubpath()
            }
            shapePath = diamond
        default:
            shapePath = Path(roundedRect: cg(mark.bounds), cornerRadius: mark.kind == .highlight ? 8 : 10)
        }

        let washScale = mark.kind == .highlight ? 0.80 : 0.40
        context.fill(shapePath, with: .color(fillInk.opacity(boundedFill * washScale * mark.opacity * revealAlpha)))

        // Diagonal Excalidraw hachure shading inside filled geometric shapes.
        if mark.roughness > 0.05, mark.kind != .highlight {
            let lines = WhiteboardHandDrawn.hachureLines(
                in: mark.bounds,
                kind: mark.kind,
                seed: mark.seed,
                spacing: max(9.5, width * 3.5),
                roughness: mark.roughness
            )
            let visibleCount = mark.reveal >= 0.99 ? lines.count : Int((Double(lines.count) * mark.reveal).rounded(.up))
            guard visibleCount > 0 else { return }
            var hatch = Path()
            for (start, end) in lines.prefix(visibleCount) {
                hatch.move(to: CGPoint(x: start.x, y: start.y))
                hatch.addLine(to: CGPoint(x: end.x, y: end.y))
            }
            let hatchAlpha = min(0.42, boundedFill * 1.35) * mark.opacity
            context.stroke(hatch, with: .color(fillInk.opacity(hatchAlpha)),
                           style: StrokeStyle(lineWidth: max(1.1, CGFloat(width) * 0.45), lineCap: .round))
        }
    }

    private static func drawOpenArrowhead(_ mark: WhiteboardPresentedMark, color: Color, width: Double, in context: inout GraphicsContext) {
        let headFade = mark.reveal >= 0.99 ? 1.0 : max(0.0, min(1.0, (mark.reveal - 0.68) / 0.30))
        guard headFade > 0.01, mark.points.count >= 2, let tip = mark.points.last else { return }

        // Look back along the curve (~14pt) for tangent direction while passing total shaft arc length for wing scale.
        var totalLength = 0.0
        for index in 1..<mark.points.count {
            totalLength += whiteboardDistance(mark.points[index - 1], mark.points[index])
        }
        var before = mark.points[mark.points.count - 2]
        let lookbackTarget = max(12.0, width * 3.2)
        for index in stride(from: mark.points.count - 2, through: 0, by: -1) {
            let candidate = mark.points[index]
            if whiteboardDistance(candidate, tip) >= lookbackTarget {
                before = candidate
                break
            }
            before = candidate
        }
        let wings = WhiteboardHandDrawn.openArrowhead(
            tip: tip, before: before, width: width, seed: mark.seed, roughness: mark.roughness, shaftLength: totalLength)
        guard wings.left.count >= 2, wings.right.count >= 2 else { return }

        let leftPath = smoothPath(wings.left)
        let rightPath = smoothPath(wings.right)
        let alpha = mark.opacity * headFade
        let headWidth = CGFloat(width) * 1.02
        let haloStyle = StrokeStyle(lineWidth: headWidth + 2.6, lineCap: .round, lineJoin: .round)
        let inkStyle = StrokeStyle(lineWidth: headWidth, lineCap: .round, lineJoin: .round)

        context.stroke(leftPath, with: .color(Color.black.opacity(0.50 * alpha)), style: haloStyle)
        context.stroke(rightPath, with: .color(Color.black.opacity(0.50 * alpha)), style: haloStyle)
        context.stroke(leftPath, with: .color(color.opacity(alpha)), style: inkStyle)
        context.stroke(rightPath, with: .color(color.opacity(alpha)), style: inkStyle)
    }

    private static func drawPenNib(at point: WhiteboardPoint, color: Color, opacity: Double, in context: inout GraphicsContext) {
        let glowRect = CGRect(x: point.x - 10, y: point.y - 10, width: 20, height: 20)
        context.fill(Path(ellipseIn: glowRect), with: .color(color.opacity(0.28 * opacity)))
        let ringRect = CGRect(x: point.x - 5.2, y: point.y - 5.2, width: 10.4, height: 10.4)
        context.stroke(Path(ellipseIn: ringRect), with: .color(color.opacity(0.92 * opacity)), lineWidth: 2.0)
        let coreRect = CGRect(x: point.x - 2.3, y: point.y - 2.3, width: 4.6, height: 4.6)
        context.fill(Path(ellipseIn: coreRect), with: .color(Color.white.opacity(0.96 * opacity)))
    }

    private static func drawTextMark(_ mark: WhiteboardPresentedMark, color: Color, in context: inout GraphicsContext, reducedMotion: Bool) {
        guard !mark.text.isEmpty else { return }
        let rawRect = cg(mark.bounds)
        let scale: CGFloat = (reducedMotion || mark.reveal >= 0.99) ? 1.0 : CGFloat(0.94 + 0.06 * min(1.0, mark.reveal * 1.3))
        let rect = CGRect(
            x: rawRect.midX - rawRect.width * scale / 2,
            y: rawRect.midY - rawRect.height * scale / 2,
            width: rawRect.width * scale,
            height: rawRect.height * scale
        )
        let alpha = mark.opacity
        let showDot = rect.width >= 44

        switch mark.kind {
        case .label:
            // Airy floating whiteboard callout: feathered dark readability scrim with NO heavy box border.
            let scrim = Path(roundedRect: rect.insetBy(dx: -2, dy: -1), cornerRadius: 10)
            context.fill(scrim, with: .color(Color(hex: 0x090C11).opacity(0.62 * alpha)))
            let textRect: CGRect
            if showDot {
                let accentDot = CGRect(x: rect.minX + 8, y: rect.midY - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: accentDot), with: .color(color.opacity(0.95 * alpha)))
                textRect = CGRect(x: rect.minX + 18, y: rect.minY + 4, width: max(8, rect.width - 24), height: max(12, rect.height - 8))
            } else {
                textRect = rect.insetBy(dx: 4, dy: 4)
            }
            context.draw(
                Text(mark.text)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.97 * alpha)),
                in: textRect
            )

        case .badge, .pill:
            // Sleek frosted capsule tag with colored accent dot and crisp border.
            let capsule = Path(roundedRect: rect, cornerRadius: rect.height / 2)
            context.stroke(capsule, with: .color(Color.black.opacity(0.28 * alpha)), lineWidth: 4)
            context.fill(capsule, with: .color(Color(hex: 0x0D1118).opacity(0.86 * alpha)))
            context.stroke(capsule, with: .color(color.opacity(0.62 * alpha)), lineWidth: 1.2)
            let textRect: CGRect
            if showDot {
                let dot = CGRect(x: rect.minX + 10, y: rect.midY - 3.2, width: 6.4, height: 6.4)
                context.fill(Path(ellipseIn: dot), with: .color(color.opacity(alpha)))
                textRect = CGRect(x: rect.minX + 21, y: rect.minY + 4, width: max(8, rect.width - 28), height: max(12, rect.height - 8))
            } else {
                textRect = rect.insetBy(dx: 4, dy: 4)
            }
            context.draw(
                Text(mark.text)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.96 * alpha)),
                in: textRect
            )

        case .card:
            // Elevated HeyClicky floating explanation card with left accent bar and soft elevation.
            let card = Path(roundedRect: rect, cornerRadius: 16)
            context.stroke(card, with: .color(Color.black.opacity(0.24 * alpha)), lineWidth: 7)
            context.fill(card, with: .color(Color(hex: 0x0C1017).opacity(0.90 * alpha)))
            context.stroke(card, with: .color(Color.white.opacity(0.14 * alpha)), lineWidth: 1)
            let accentBar = Path(roundedRect: CGRect(x: rect.minX + 6, y: rect.minY + 10, width: 3.5, height: max(12, rect.height - 20)), cornerRadius: 2)
            context.fill(accentBar, with: .color(color.opacity(0.92 * alpha)))
            let textRect = CGRect(x: rect.minX + 18, y: rect.minY + 9, width: max(16, rect.width - 28), height: max(16, rect.height - 18))
            context.draw(
                Text(mark.text)
                    .font(Glass.font(13, .semibold))
                    .foregroundStyle(Color.white.opacity(0.95 * alpha)),
                in: textRect
            )

        default:
            break
        }
    }

    private static func smoothPath(_ points: [WhiteboardPoint]) -> Path {
        var path = Path()
        guard points.count >= 2 else { return path }
        let cgPoints = points.map { CGPoint(x: $0.x, y: $0.y) }
        path.move(to: cgPoints[0])
        if cgPoints.count == 2 {
            path.addLine(to: cgPoints[1])
            return path
        }
        for index in 1..<(cgPoints.count - 1) {
            let current = cgPoints[index]
            let next = cgPoints[index + 1]
            let mid = CGPoint(x: (current.x + next.x) * 0.5, y: (current.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, control: current)
        }
        if let last = cgPoints.last {
            path.addLine(to: last)
        }
        return path
    }

    private static func cg(_ rect: WhiteboardRect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: max(0, rect.width), height: max(0, rect.height))
    }

    private static func ink(_ name: String) -> Color {
        switch name {
        case "red": Color(hex: 0xFB7185)
        case "blue": Color(hex: 0x38BDF8)
        case "green": Color(hex: 0x34D399)
        case "orange": Color(hex: 0xFF7A45)
        case "purple": Color(hex: 0xB794F4)
        case "cyan": Color(hex: 0x22D3EE)
        case "clear": Color.white.opacity(0)
        default: Color(hex: 0xF8FAFC)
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

    private var lastSyncedButtons: [WhiteboardChipButton] = []
    private var lastSyncedHeight: CGFloat = -1

    func syncButtons(_ items: [WhiteboardChipButton]) {
        if items == lastSyncedButtons && bounds.height == lastSyncedHeight && chipButtons.count == items.count {
            return
        }
        lastSyncedButtons = items
        lastSyncedHeight = bounds.height
        if chipButtons.count != items.count {
            chipButtons.forEach { $0.removeFromSuperview() }
            chipButtons = items.map { _ in
                let button = NSButton(title: "", target: self, action: #selector(chipPressed(_:)))
                button.isBordered = false
                button.wantsLayer = true
                // Canvas draws the visible chip plate, banner pills, and labels; keep the NSButton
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
