import AppKit
import SwiftUI
import ZeusCore

/// The desktop board. The panel covers only the screen's visible frame, so the menu bar and the Dock
/// stay outside it. `isOpaque` is assigned on the panel. The subclass does not override it.
@MainActor
final class GlassBoardHost {
    static let shared = GlassBoardHost()

    private var desk = GlassBoardDesk(screen: GlassScreen(
        full: GlassRect(x: 0, y: 0, width: 1, height: 1), menuBar: 0, dock: 0, dockSide: .bottom))
    private var panel: NSPanel?
    private var root: GlassBoardRoot?
    private var moveMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var shareVisible = true
    private(set) var isShown = false

    var needsKey: Bool { selectedStickyText != nil }

    func claim(_ point: GlassPoint) -> GlassClaim { desk.claim(point) }

    func show() {
        let frame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 80, y: 80, width: 960, height: 600)
        let panel = ensurePanel(frame: frame)
        panel.setFrame(frame, display: true)
        layoutDesk(to: frame.size)
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: GlassBoardPolish.panelLevel)
        panel.isOpaque = false
        ZeusWindowSharing.apply(to: panel, visibleInShare: shareVisible, surface: .zeusStandard)
        panel.orderFrontRegardless()
        isShown = true
        installMonitors()
        refresh()
        syncPointer()
    }

    func hide() {
        isShown = false
        desk.finish()
        panel?.orderOut(nil)
        removeMonitors()
    }

    func toggle() {
        if isShown { hide() } else { show() }
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        shareVisible = visibleInShare
        guard let panel else { return }
        ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
    }

    func pointerDown(_ point: GlassPoint) {
        desk.reduceMotion = Motion.reduced
        desk.begin(at: point)
        refresh()
    }

    func pointerDragged(_ point: GlassPoint) {
        desk.move(to: point)
        refresh()
    }

    func pointerUp(_ point: GlassPoint) {
        desk.end(at: point)
        refresh()
        syncPointer()
        if needsKey { panel?.makeKey() }
    }

    func choose(_ tool: GlassTool) {
        desk.choose(tool)
        refresh()
        syncPointer()
    }

    func cancel() {
        desk.finish()
        refresh()
        panel?.makeFirstResponder(nil)
        syncPointer()
    }

    private var selectedStickyText: String? {
        guard let id = desk.selected else { return nil }
        guard let mark = desk.marks.first(where: { $0.id == id }), case .sticky(let note) = mark else { return nil }
        return note.text
    }

    private func layoutDesk(to size: CGSize) {
        desk.relayout(GlassScreen(
            full: GlassRect(x: 0, y: 0, width: size.width, height: size.height),
            menuBar: 0, dock: 0, dockSide: .bottom))
        desk.reduceMotion = Motion.reduced
    }

    private func ensurePanel(frame: NSRect) -> NSPanel {
        if let panel { return panel }
        let panel = GlassBoardPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.animationBehavior = .none
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: GlassBoardPolish.panelLevel)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.acceptsMouseMovedEvents = true
        let root = GlassBoardRoot(frame: CGRect(origin: .zero, size: frame.size))
        panel.contentView = root
        self.panel = panel
        self.root = root
        return panel
    }

    private func installMonitors() {
        if moveMonitor == nil {
            moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { _ in
                MainActor.assumeIsolated { GlassBoardHost.shared.syncPointer() }
            }
        }
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated { GlassBoardHost.shared.screenChanged() }
            }
        }
    }

    private func removeMonitors() {
        if let moveMonitor { NSEvent.removeMonitor(moveMonitor) }
        moveMonitor = nil
    }

    private func screenChanged() {
        guard isShown else { return }
        show()
    }

    fileprivate func syncPointer() {
        guard let panel, let root, isShown else { return }
        let local = root.convert(panel.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let claim = desk.claim(GlassPoint(x: local.x, y: local.y))
        let pass = claim == .pass
        if panel.ignoresMouseEvents != pass { panel.ignoresMouseEvents = pass }
    }

    private func refresh() {
        guard let root else { return }
        root.frame = panel?.contentView?.bounds ?? root.frame
        root.sync(desk: desk, choose: { [weak self] tool in self?.choose(tool) }, done: { [weak self] in self?.hide() },
                  commit: { [weak self] text in self?.commitSticky(text) })
    }

    private func commitSticky(_ text: String) {
        guard let id = desk.selected else { return }
        _ = desk.revise(id: id, text: text)
        refresh()
    }
}

private final class GlassBoardPanel: NSPanel {
    override var canBecomeKey: Bool { MainActor.assumeIsolated { GlassBoardHost.shared.needsKey } }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) {
        MainActor.assumeIsolated { GlassBoardHost.shared.cancel() }
    }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        MainActor.assumeIsolated {
            guard let view = contentView else { return nil }
            let local = view.convert(convertPoint(fromScreen: point), from: nil)
            if GlassBoardHost.shared.claim(GlassPoint(x: local.x, y: local.y)) == .pass { return nil }
            return super.accessibilityHitTest(point)
        }
    }
}

private final class GlassBoardRoot: NSView {
    private let picture = GlassPassHost(rootView: GlassBoardPicture(paint: []))
    private let chip = NSHostingView(rootView: GlassBoardChip(tool: .select, choose: { _ in }, done: {}))
    private var editor: NSHostingView<GlassStickyField>?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        picture.frame = bounds
        picture.autoresizingMask = [.width, .height]
        addSubview(picture)
        addSubview(chip)
    }

    required init?(coder: NSCoder) { return nil }

    func sync(desk: GlassBoardDesk, choose: @escaping (GlassTool) -> Void, done: @escaping () -> Void,
              commit: @escaping (String) -> Void) {
        picture.rootView = GlassBoardPicture(paint: desk.paint())
        chip.rootView = GlassBoardChip(tool: desk.tool, choose: choose, done: done)
        chip.frame = CGRect(x: desk.chip.x, y: desk.chip.y, width: desk.chip.width, height: desk.chip.height)
        if let selected = desk.selected,
           let mark = desk.marks.first(where: { $0.id == selected }),
           case .sticky(let note) = mark {
            let bounds = GlassBoardPolish.textBounds(in: note.rect)
            let field = editor ?? NSHostingView(rootView: GlassStickyField(text: note.text, onCommit: commit))
            field.rootView = GlassStickyField(text: note.text, onCommit: commit)
            field.frame = CGRect(x: bounds.x, y: bounds.y, width: bounds.width, height: min(28, bounds.height))
            if field.superview == nil { addSubview(field) }
            editor = field
        } else {
            editor?.removeFromSuperview()
            editor = nil
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        let claim = MainActor.assumeIsolated { GlassBoardHost.shared.claim(GlassPoint(x: local.x, y: local.y)) }
        switch claim {
        case .pass:
            return nil
        case .chip:
            return chip.hitTest(local) ?? chip
        case .mark, .draw:
            if let editor, editor.frame.contains(local) {
                return editor.hitTest(local) ?? editor
            }
            return self
        }
    }

    override func mouseDown(with event: NSEvent) { send(.down, event) }
    override func mouseDragged(with event: NSEvent) { send(.drag, event) }
    override func mouseUp(with event: NSEvent) { send(.up, event) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private enum Phase { case down, drag, up }

    private func send(_ phase: Phase, _ event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let point = GlassPoint(x: local.x, y: local.y)
        MainActor.assumeIsolated {
            switch phase {
            case .down: GlassBoardHost.shared.pointerDown(point)
            case .drag: GlassBoardHost.shared.pointerDragged(point)
            case .up: GlassBoardHost.shared.pointerUp(point)
            }
        }
    }
}

private final class GlassPassHost<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct GlassBoardPicture: View {
    var paint: [GlassPaint]
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Canvas { context, _ in
            for mark in paint {
                switch mark {
                case .stroke(let points, let weight, let dashOn, let dashOff, let role):
                    glassStroke(points, weight: weight, dashOn: dashOn, dashOff: dashOff, role: role, in: &context)
                case .box(let rect, let radius, let weight, let dashOn, let dashOff):
                    let path = Path(roundedRect: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height),
                                    cornerRadius: radius)
                    context.stroke(path, with: .color(.white.opacity(0.92)), style: glassStrokeStyle(weight, dashOn, dashOff))
                case .oval(let rect, let weight, let dashOn, let dashOff):
                    let path = Path(ellipseIn: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height))
                    context.stroke(path, with: .color(.white.opacity(0.92)), style: glassStrokeStyle(weight, dashOn, dashOff))
                case .sticky(let rect, let fold, let wash, let lines):
                    let card = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
                    context.fill(Path(roundedRect: card, cornerRadius: 8),
                                 with: .color(Color(red: 0.98, green: 0.96, blue: 0.90).opacity(wash)))
                    var foldPath = Path()
                    foldPath.move(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
                    foldPath.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                    foldPath.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
                    foldPath.closeSubpath()
                    context.fill(foldPath, with: .color(Color(red: 0.90, green: 0.86, blue: 0.76).opacity(min(1, wash + 0.2))))
                    let textBounds = GlassBoardPolish.textBounds(in: rect)
                    var y = textBounds.minY
                    for line in lines {
                        context.draw(Text(line).font(.system(size: 13)), at: CGPoint(x: textBounds.minX, y: y), anchor: .topLeading)
                        y += GlassBoardPolish.lineHeight
                    }
                case .selection(let rect):
                    let path = Path(roundedRect: CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height), cornerRadius: 6)
                    context.stroke(path, with: .color(.white.opacity(0.85)),
                                   style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
        }
        .background(Color.white.opacity(GlassBoardPolish.sheetOpacity(reduceTransparency: reduceTransparency)))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private func glassStroke(_ points: [GlassPoint], weight: Double, dashOn: Double, dashOff: Double, role: GlassRole, in context: inout GraphicsContext) {
    guard points.count >= 2 else { return }
    var path = Path()
    path.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
    let color: Color = switch role {
    case .arrow, .head: Theme.bolt
    case .ink: Color.white.opacity(0.9)
    case .shape: Color.white.opacity(0.92)
    }
    context.stroke(path, with: .color(color), style: glassStrokeStyle(weight, dashOn, dashOff))
}

private func glassStrokeStyle(_ weight: Double, _ dashOn: Double, _ dashOff: Double) -> StrokeStyle {
    var stroke = StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round)
    if dashOff > 0 { stroke.dash = [dashOn, dashOff] }
    return stroke
}

private struct GlassBoardChip: View {
    var tool: GlassTool
    var choose: (GlassTool) -> Void
    var done: () -> Void

    var body: some View {
        HStack(spacing: GlassBoardPolish.chipGap) {
            ForEach(GlassTool.allCases, id: \.self) { item in
                Button(item.title) { choose(item) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(item == tool ? Color.black : Color.white)
                    .frame(width: GlassBoardPolish.chipButton, height: GlassBoardPolish.chipButton)
                    .background(item == tool ? Color.white.opacity(0.92) : Color.white.opacity(0.16), in: Capsule())
                    .accessibilityLabel(item.title)
            }
            Button("Done") { done() }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.white)
                .frame(width: GlassBoardPolish.chipButton, height: GlassBoardPolish.chipButton)
                .background(Color.white.opacity(0.16), in: Capsule())
                .accessibilityLabel("Done")
        }
    }
}

private struct GlassStickyField: View {
    @State private var draft: String
    var onCommit: (String) -> Void

    init(text: String, onCommit: @escaping (String) -> Void) {
        _draft = State(initialValue: text)
        self.onCommit = onCommit
    }

    var body: some View {
        TextField("Note", text: $draft)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .onSubmit { onCommit(draft) }
            .accessibilityLabel("Sticky note")
    }
}
