import AppKit
import SwiftUI
import ZeusCore

/// Transparent click-through glass for the whiteboard session.
///
/// The panel is nonactivating and non-opaque. Nothing fills the board: the desktop shows through.
/// `ignoresMouseEvents` stays on over empty glass, including while a capturing tool is armed.
/// A stroke that has started to travel, a hit on ink, and the tool chip accept the pointer.
/// A passive badge or pill does not. Empty glass is not an accessibility element; the chip is.
/// A press the window does not own is tracked from the local or the global monitor.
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

    private var session: WhiteboardOverlaySession?
    private var tools = WhiteboardToolRegistry()
    private let model = WhiteboardGlassModel()
    private var panel: WhiteboardGlassPanel?
    private var tracker: Timer?
    private var screenObserver: NSObjectProtocol?
    private var visibleInShare = false
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var visible = WhiteboardRect(x: 0, y: 0, width: 1, height: 1)
    private var lastSample = Date()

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

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func show() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        if usesReferenceTools { WhiteboardHostTools.installReference(into: &tools) }
        let frame = Self.displayFrame(for: screen)
        if session == nil, let opened = WhiteboardOverlaySession.open(on: frame) {
            session = opened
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
        stopMonitors()
        tracker?.invalidate()
        tracker = nil
        session?.disarm()
        session?.pause()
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
        guard isVisible, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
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
        localMonitor = nil
        globalMonitor = nil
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
        if let event {
            let route: WhiteboardPointerRoute = global ? .global : .local
            switch event.type {
            case .leftMouseDown:
                // Click-through glass does not own this mouse-down. Remember the press.
                // The window behind may be this app or another app, so either monitor counts.
                // Entering `.drawing` here would accept later clicks until hide or disarm.
                let hit = session.hit(panel: point, panelSize: size, tools: tools, editorBounds: editor, visible: visible)
                if WhiteboardGlassHost.tracksEmptyGlassPress(
                    route: route,
                    panelIgnoresMouse: panel.ignoresMouseEvents,
                    interaction: session.interaction,
                    capturesEmptyGlass: session.capturesEmptyGlass(tools: tools),
                    hit: hit) {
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
        let editor = editorBounds(session)
        switch event.type {
        case .leftMouseDown:
            commitEditor(into: &session)
            session.pointerDown(at: point, panelSize: size, tools: tools, editorBounds: editor, visible: visible)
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

    private func presentEditorIfNeeded(_ session: WhiteboardOverlaySession, on panel: NSPanel) {
        guard let field = editorBounds(session), let id = session.editingID,
              let root = panel.contentView as? WhiteboardEventView else {
            (panel.contentView as? WhiteboardEventView)?.removeEditor()
            return
        }
        let text = session.marks.first { $0.id == id }?.text ?? ""
        root.showEditor(id: id, text: text.isEmpty ? "Text" : text, frame: field)
    }

    private func commitEditor(into session: inout WhiteboardOverlaySession) {
        guard let root = panel?.contentView as? WhiteboardEventView, let editor = root.editor else { return }
        let text = editor.stringValue
        let id = root.editorMarkID
        root.removeEditor()
        if let id { _ = session.commitText(id: id, text: text) }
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
        // Empty glass stays in the tree only as a container. It is not hidden, so the chip remains reachable.
        panel.setAccessibilityHidden(false)
        let editor = editorBounds(session)
        let hit = session.hit(panel: pointer, panelSize: panelSize(panel), tools: tools,
                              editorBounds: editor, visible: visible)
        switch WhiteboardGlassHost.accessibilityTarget(hit: hit, editingID: session.editingID) {
        case .mark(let id), .editor(let id):
            if let mark = session.marks.first(where: { $0.id == id }) {
                panel.setAccessibilityLabel(mark.accessibleDescription)
            }
        case .chip(let id):
            let title = session.chipLayout(panelSize: panelSize(panel), tools: tools, visible: visible)
                .buttons.first { $0.id == id }?.title ?? "Tool"
            panel.setAccessibilityLabel(title)
        case .desktop:
            panel.setAccessibilityLabel("Whiteboard glass")
        }
        if let root = panel.contentView as? WhiteboardEventView {
            panel.setAccessibilityChildren(root.accessibilityControls)
        }
    }

    private func editorBounds(_ session: WhiteboardOverlaySession) -> WhiteboardRect? {
        guard session.interaction == .editingText, let id = session.editingID,
              let mark = session.presentedMarks().first(where: { $0.id == id }) else { return nil }
        return WhiteboardEditorFrame.bounds(around: mark.bounds)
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
        WhiteboardDisplayFrame(displayID: 1, globalX: Double(panel.frame.origin.x), globalY: Double(panel.frame.origin.y),
                               width: Double(panel.frame.width), height: Double(panel.frame.height), backingScale: 2)
    }
}

private final class WhiteboardGlassPanel: NSPanel {
    var allowsKey = false
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        let windowPoint = convertPoint(fromScreen: point)
        if let root = contentView as? WhiteboardEventView, let control = root.accessibilityTarget(at: windowPoint) {
            return control
        }
        // Empty glass is not an element, including while a tool is armed. The desktop stays reachable.
        let passesThrough = MainActor.assumeIsolated { ignoresMouseEvents }
        return passesThrough ? nil : self
    }
}

@MainActor @Observable
private final class WhiteboardGlassModel {
    var snapshot: WhiteboardOverlaySnapshot?
}

private struct WhiteboardGlassRoot: View {
    let model: WhiteboardGlassModel

    var body: some View {
        let snapshot = model.snapshot
        Canvas { context, _ in
            guard let snapshot else { return }
            for mark in snapshot.marks {
                Self.draw(mark, in: &context)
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
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round,
                                dash: mark.dashed ? [width * 2.2, width * 1.6] : [])
        if mark.fillOpacity > 0, mark.bounds.width > 1, mark.bounds.height > 1 {
            let wash = ink(mark.fill == "clear" ? mark.stroke : mark.fill).opacity(mark.fillOpacity * mark.opacity)
            context.fill(Path(roundedRect: cg(mark.bounds), cornerRadius: mark.kind == .card ? 12 : 8), with: .color(wash))
        }
        if mark.points.count >= 2 {
            var path = Path()
            path.addLines(mark.points.map { CGPoint(x: $0.x, y: $0.y) })
            context.stroke(path, with: .color(Color.black.opacity(0.35 * mark.opacity)),
                           style: StrokeStyle(lineWidth: width + 2.5, lineCap: .round, lineJoin: .round))
            context.stroke(path, with: .color(color.opacity(mark.opacity)), style: style)
            if mark.arrow, mark.points.count >= 2 {
                let tip = mark.points[mark.points.count - 1]
                let before = mark.points[mark.points.count - 2]
                let angle = atan2(tip.y - before.y, tip.x - before.x)
                let length = min(18, max(8, width * 3))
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
            if mark.kind == .label {
                context.fill(Path(roundedRect: cg(mark.bounds), cornerRadius: 6),
                             with: .color(Color.black.opacity(WhiteboardChromePolicy.labelWashOpacity * mark.opacity)))
            }
            context.draw(Text(mark.text).font(.system(size: mark.kind == .card ? 14 : 13, weight: .medium)).foregroundStyle(Color.white),
                         in: cg(mark.bounds.insetBy(dx: 8, dy: 4)))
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

private final class WhiteboardEventView: NSView {
    var onEvent: ((NSEvent) -> Void)?
    var onChip: ((String) -> Void)?
    weak var hosting: ClearGlassHosting?
    private(set) var editorMarkID: String?
    private(set) var editor: NSTextField?
    private var chipButtons: [NSButton] = []

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        if let control = control(atLocal: local) { return control }
        return self
    }

    func accessibilityTarget(at windowPoint: NSPoint) -> NSView? {
        control(atLocal: convert(windowPoint, from: nil))
    }

    var accessibilityControls: [NSView] {
        var controls: [NSView] = chipButtons
        if let editor { controls.append(editor) }
        return controls
    }

    private func control(atLocal local: NSPoint) -> NSView? {
        for button in chipButtons where button.frame.contains(local) { return button }
        if let editor, editor.frame.contains(local) { return editor }
        return nil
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
                button.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
                button.contentTintColor = .white
                button.font = .systemFont(ofSize: 11, weight: .medium)
                button.setAccessibilityRole(.button)
                addSubview(button)
                return button
            }
        }
        for (button, item) in zip(chipButtons, items) {
            button.title = item.title
            button.identifier = NSUserInterfaceItemIdentifier(item.id)
            button.setAccessibilityLabel(item.title)
            button.setAccessibilityElement(true)
            button.frame = CGRect(x: item.frame.x, y: bounds.height - item.frame.maxY,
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
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.textColor = .white
        field.font = .systemFont(ofSize: 14, weight: .medium)
        field.focusRingType = .none
        field.isEditable = true
        field.isSelectable = true
        field.frame = CGRect(x: frame.x, y: bounds.height - frame.maxY, width: frame.width, height: frame.height)
        if editor == nil {
            editor = field
            addSubview(field)
        }
    }

    func removeEditor() {
        editor?.removeFromSuperview()
        editor = nil
        editorMarkID = nil
    }
}
