import AppKit
import SwiftUI
import ZeusCore

/// Clear glass over the desktop for rectangles, ovals, arrows, freehand ink, text and stickies.
///
/// The panel covers the screen and stays click-through wherever `GlassBoardEditor` says the
/// glass is empty. The tool strip, a mark, and an armed tool take the pointer. The menu bar
/// and the Dock sit outside the visible frame, so they stay click-through too.
@MainActor
final class GlassBoardController {
    static let shared = GlassBoardController()

    private var editor = GlassBoardEditor()
    private var panels: [String: NSPanel] = [:]
    private var monitors: [Any] = []
    private var screenObserver: NSObjectProtocol?
    private var visible = false
    private var captureID: String?
    private var announced = ""
    private var lastVisibleInShare = false

    private init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    func show() {
        visible = true
        installMonitors()
        rebuild()
        for panel in panels.values { panel.orderFrontRegardless() }
        syncMouse()
        announce(force: true)
    }

    func hide() {
        visible = false
        captureID = nil
        removeMonitors()
        let retiring = Array(panels.values)
        panels = [:]
        announced = ""
        for panel in retiring {
            panel.orderOut(nil)
            panel.close()
        }
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        lastVisibleInShare = visibleInShare
        for panel in panels.values {
            ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }

    fileprivate func mouseDown(on id: String) {
        let point = glassPoint()
        switch editor.pointerDown(at: point, screens: visibleRects()) {
        case .close:
            // Closing inside the mouse-down that hit this panel drops the window under AppKit.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.hide() }
            }
        case .handled:
            captureID = id
            redraw()
            syncMouse()
        case .clickThrough:
            break
        }
    }

    fileprivate func mouseDragged() {
        editor.pointerDrag(to: glassPoint())
        redraw()
    }

    fileprivate func mouseUp() {
        editor.pointerUp(at: glassPoint())
        captureID = nil
        redraw()
        syncMouse()
        announce(force: false)
    }

    private func screensChanged() {
        guard visible else { return }
        rebuild()
        for panel in panels.values { panel.orderFrontRegardless() }
        syncMouse()
    }

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncMouse() }
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated { self?.syncMouse() }
            return event
        } as Any)
    }

    private func removeMonitors() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
    }

    private func syncMouse() {
        guard visible else { return }
        let mouse = NSEvent.mouseLocation
        let takes = editor.capturesPointer(at: GlassPoint(x: mouse.x, y: mouse.y), screens: visibleRects())
        for (id, panel) in panels {
            let ignore = !(captureID == id || (panel.frame.contains(mouse) && takes))
            if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
        }
    }

    private func rebuild() {
        let attached = boardScreens()
        var next: [String: NSPanel] = [:]
        for screen in attached {
            let panel = panels[screen.id] ?? makePanel(frame: cgRect(screen.full))
            panel.setFrame(cgRect(screen.full), display: false)
            if let view = panel.contentView as? GlassCaptureView { view.screenID = screen.id }
            install(on: panel, screen: screen)
            ZeusWindowSharing.apply(to: panel, visibleInShare: lastVisibleInShare, surface: .zeusStandard)
            next[screen.id] = panel
        }
        for panel in panels.values where !next.values.contains(where: { $0 === panel }) {
            panel.orderOut(nil)
            panel.close()
        }
        panels = next
    }

    private func redraw() {
        for screen in boardScreens() {
            guard let panel = panels[screen.id] else { continue }
            install(on: panel, screen: screen)
        }
    }

    private func install(on panel: NSPanel, screen: BoardScreen) {
        guard let view = panel.contentView else { return }
        view.frame = CGRect(origin: .zero, size: CGSize(width: screen.full.width, height: screen.full.height))
        let canvas = GlassBoardCanvas(editor: editor, full: screen.full, visible: screen.visible)
        if let host = view.subviews.compactMap({ $0 as? NSHostingView<GlassBoardCanvas> }).first {
            host.frame = view.bounds
            host.rootView = canvas
        } else {
            let host = NSHostingView(rootView: canvas)
            host.frame = view.bounds
            host.autoresizingMask = [.width, .height]
            view.addSubview(host)
        }
        view.setAccessibilityElement(true)
        view.setAccessibilityLabel(editor.accessibilityLabel(on: screen.visible))
    }

    private func announce(force: Bool) {
        let screen = boardScreens().first?.visible ?? GlassRect(x: 0, y: 0, width: 0, height: 0)
        let label = editor.accessibilityLabel(on: screen)
        guard force || label != announced else { return }
        announced = label
        guard !label.isEmpty else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "Glass board. " + label,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func makePanel(frame: CGRect) -> NSPanel {
        let panel = GlassBoardPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        let view = GlassCaptureView(frame: CGRect(origin: .zero, size: frame.size))
        view.owner = self
        panel.contentView = view
        return panel
    }

    private func boardScreens() -> [BoardScreen] {
        NSScreen.screens.map { screen in
            BoardScreen(id: Self.screenID(screen), full: GlassRect(screen.frame), visible: GlassRect(screen.visibleFrame))
        }
    }

    private func visibleRects() -> [GlassRect] { boardScreens().map(\.visible) }

    private func glassPoint() -> GlassPoint {
        let point = NSEvent.mouseLocation
        return GlassPoint(x: point.x, y: point.y)
    }

    private func cgRect(_ rect: GlassRect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    private static func screenID(_ screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.stringValue
        }
        let frame = screen.frame
        return "\(frame.origin.x),\(frame.origin.y),\(frame.width),\(frame.height)"
    }
}

private struct BoardScreen {
    var id: String
    var full: GlassRect
    var visible: GlassRect
}

extension GlassRect {
    fileprivate init(_ rect: CGRect) {
        self.init(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width), height: Double(rect.size.height))
    }
}

private final class GlassBoardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}

private final class GlassCaptureView: NSView {
    weak var owner: GlassBoardController?
    var screenID = ""

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func mouseDown(with event: NSEvent) { owner?.mouseDown(on: screenID) }
    override func mouseDragged(with event: NSEvent) { owner?.mouseDragged() }
    override func mouseUp(with event: NSEvent) { owner?.mouseUp() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct GlassBoardCanvas: View {
    var editor: GlassBoardEditor
    var full: GlassRect
    var visible: GlassRect
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shapeFill = GlassBoardEditor.shapeFillOpacity(reduceTransparency: reduceTransparency)
        let cardFill = GlassBoardEditor.cardFillOpacity(reduceTransparency: reduceTransparency)
        let marks = editor.drawnMarks
        let frame = full
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                func localPoint(_ point: GlassPoint) -> CGPoint {
                    CGPoint(x: point.x - frame.x, y: frame.height - (point.y - frame.y))
                }
                func localRect(_ rect: GlassRect) -> CGRect {
                    CGRect(x: rect.x - frame.x, y: frame.height - (rect.y + rect.height - frame.y),
                           width: rect.width, height: rect.height)
                }
                for mark in marks {
                    switch mark.kind {
                    case .rectangle, .ellipse:
                        let rect = localRect(mark.bounds)
                        let path: Path = mark.kind == .ellipse
                            ? Path(ellipseIn: rect)
                            : Path(roundedRect: rect, cornerRadius: 8, style: .continuous)
                        context.fill(path, with: .color(Color.white.opacity(shapeFill)))
                        context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2.5))
                    case .arrow:
                        var line = Path()
                        line.move(to: localPoint(mark.start))
                        line.addLine(to: localPoint(mark.end))
                        context.stroke(line, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        let head = GlassBoardEditor.arrowHead(from: mark.start, to: mark.end)
                        guard head.count == 3 else { continue }
                        var triangle = Path()
                        triangle.move(to: localPoint(head[0]))
                        triangle.addLine(to: localPoint(head[1]))
                        triangle.addLine(to: localPoint(head[2]))
                        triangle.closeSubpath()
                        context.fill(triangle, with: .color(Theme.accent))
                    case .ink:
                        guard mark.ink.count > 1 else { continue }
                        var path = Path()
                        path.addLines(mark.ink.map(localPoint))
                        context.stroke(path, with: .color(Theme.accent),
                                       style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    case .text, .sticky:
                        let rect = localRect(mark.bounds)
                        let radius: CGFloat = mark.kind == .sticky ? 16 : 13
                        let path = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
                        context.fill(path, with: .color(Glass.canvas.opacity(cardFill)))
                        context.stroke(path, with: .color(Color.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1))
                        let words = context.resolve(Text(mark.text).font(.system(size: mark.kind == .sticky ? 15 : 13, weight: .medium)).foregroundColor(.white))
                        context.draw(words, in: rect.insetBy(dx: 12, dy: 10))
                    }
                }
            }
            toolbar
        }
        .background(Color.clear)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(editor.accessibilityLabel(on: visible))
    }

    private var toolbar: some View {
        let bar = editor.toolbarFrame(on: visible)
        let frame = local(bar, full: full)
        HStack(spacing: GlassBoardEditor.buttonGap) {
            ForEach(Array(editor.buttons(on: visible).enumerated()), id: \.offset) { _, button in
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected(button) ? Theme.accent.opacity(0.92) : Color.white.opacity(0.14))
                    .frame(width: GlassBoardEditor.buttonSide, height: GlassBoardEditor.buttonSide)
                    .overlay {
                        Image(systemName: symbol(button.role))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel(button.title)
            }
        }
        .padding(GlassBoardEditor.toolbarPad)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Glass.canvas.opacity(GlassBoardEditor.cardFillOpacity(reduceTransparency: reduceTransparency)))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                }
        }
        .position(x: frame.midX, y: frame.midY)
    }

    private func isSelected(_ button: GlassToolbarButton) -> Bool {
        if case .tool(let tool) = button.role { return editor.tool == tool }
        return false
    }

    private func symbol(_ role: GlassToolbarButton.Role) -> String {
        switch role {
        case .tool(.rectangle): "rectangle"
        case .tool(.ellipse): "oval"
        case .tool(.arrow): "arrow.up.right"
        case .tool(.ink): "scribble"
        case .tool(.text): "textformat"
        case .tool(.sticky): "note.text"
        case .close: "xmark"
        }
    }

    private func local(_ rect: GlassRect, full: GlassRect) -> CGRect {
        CGRect(x: rect.x - full.x, y: full.height - (rect.y + rect.height - full.y), width: rect.width, height: rect.height)
    }
}
