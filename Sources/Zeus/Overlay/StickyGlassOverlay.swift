import AppKit
import SwiftUI
import ZeusCore

/// Clear glass over the desktop. Shapes, arrows, freehand ink, and stickies
/// are drawn from `StickyGlassEditor`. The panel fill stays clear. Empty glass
/// does not take the pointer. The sticky's ink is the warm near-black from
/// `StickyGlassInk`, with a light halo unless Reduce Transparency is on.
@MainActor
final class StickyGlassOverlay {
    static let shared = StickyGlassOverlay()

    private var editor = StickyGlassEditor()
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
        editor.pointerUp(at: glassPoint(), screens: visibleRects())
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
        let takes = editor.capturesPointer(at: StickyGlassPoint(x: mouse.x, y: mouse.y), screens: visibleRects())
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
            if let view = panel.contentView as? StickyGlassCaptureView { view.screenID = screen.id }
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
        let canvas = StickyGlassCanvas(editor: editor, full: screen.full, visible: screen.visible)
        if let host = view.subviews.compactMap({ $0 as? NSHostingView<StickyGlassCanvas> }).first {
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
        let screen = boardScreens().first?.visible ?? StickyGlassRect(x: 0, y: 0, width: 0, height: 0)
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
        let panel = StickyGlassPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        let view = StickyGlassCaptureView(frame: CGRect(origin: .zero, size: frame.size))
        view.owner = self
        panel.contentView = view
        return panel
    }

    private func boardScreens() -> [BoardScreen] {
        NSScreen.screens.map { screen in
            BoardScreen(id: Self.screenID(screen), full: StickyGlassRect(screen.frame), visible: StickyGlassRect(screen.visibleFrame))
        }
    }

    private func visibleRects() -> [StickyGlassRect] { boardScreens().map(\.visible) }

    private func glassPoint() -> StickyGlassPoint {
        let point = NSEvent.mouseLocation
        return StickyGlassPoint(x: point.x, y: point.y)
    }

    private func cgRect(_ rect: StickyGlassRect) -> CGRect {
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
    var full: StickyGlassRect
    var visible: StickyGlassRect
}

extension StickyGlassRect {
    fileprivate init(_ rect: CGRect) {
        self.init(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width), height: Double(rect.size.height))
    }
}

private final class StickyGlassPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}

private final class StickyGlassCaptureView: NSView {
    weak var owner: StickyGlassOverlay?
    var screenID = ""

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func mouseDown(with event: NSEvent) { owner?.mouseDown(on: screenID) }
    override func mouseDragged(with event: NSEvent) { owner?.mouseDragged() }
    override func mouseUp(with event: NSEvent) { owner?.mouseUp() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct StickyGlassCanvas: View {
    var editor: StickyGlassEditor
    var full: StickyGlassRect
    var visible: StickyGlassRect
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let wash = StickyGlassInk.wash(reduceTransparency: reduceTransparency)
        let ink = StickyGlassInk.ink
        let halo = StickyGlassInk.halo(reduceTransparency: reduceTransparency)
        let marks = editor.drawnMarks
        let frame = full
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                var context = context
                for mark in marks {
                    switch mark.kind {
                    case .rectangle, .oval:
                        let rect = Self.localRect(mark.bounds, full: frame)
                        let path: Path = mark.kind == .oval
                            ? Path(ellipseIn: rect)
                            : Path(roundedRect: rect, cornerRadius: 8, style: .continuous)
                        Self.stroke(path, width: CGFloat(StickyGlassInk.coreWidth), ink: ink, halo: halo, context: &context)
                    case .arrow:
                        var line = Path()
                        line.move(to: Self.localPoint(mark.start, full: frame))
                        line.addLine(to: Self.localPoint(mark.end, full: frame))
                        Self.stroke(line, width: CGFloat(StickyGlassInk.coreWidth), ink: ink, halo: halo, context: &context)
                        let head = StickyGlassEditor.arrowHead(from: mark.start, to: mark.end)
                        guard head.count == 3 else { continue }
                        var triangle = Path()
                        triangle.move(to: Self.localPoint(head[0], full: frame))
                        triangle.addLine(to: Self.localPoint(head[1], full: frame))
                        triangle.addLine(to: Self.localPoint(head[2], full: frame))
                        triangle.closeSubpath()
                        if let halo {
                            context.stroke(triangle, with: .color(halo.color),
                                           style: StrokeStyle(lineWidth: CGFloat(StickyGlassInk.haloWidth), lineJoin: .round))
                        }
                        context.fill(triangle, with: .color(ink.color))
                    case .ink:
                        let samples = StickyGlassInk.strokeSamples(mark.ink, reduceMotion: reduceMotion)
                        guard samples.count > 1 else { continue }
                        var path = Path()
                        path.addLines(samples.map { Self.localPoint($0, full: frame) })
                        Self.stroke(path, width: CGFloat(StickyGlassInk.coreWidth), ink: ink, halo: halo, context: &context)
                    case .sticky:
                        let rect = Self.localRect(mark.bounds, full: frame)
                        let path = Path(roundedRect: rect, cornerRadius: 16, style: .continuous)
                        context.fill(path, with: .color(wash.color))
                        Self.stroke(path, width: 1.25, ink: ink, halo: halo, context: &context)
                        Self.drawInk(mark.text, in: rect.insetBy(dx: 14, dy: 12), context: &context, ink: ink, halo: halo)
                    }
                }
            }
            toolbar(wash: wash, ink: ink)
        }
        .background(Color.clear)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(editor.accessibilityLabel(on: visible))
    }

    private static func localPoint(_ point: StickyGlassPoint, full: StickyGlassRect) -> CGPoint {
        CGPoint(x: point.x - full.x, y: full.height - (point.y - full.y))
    }

    private static func localRect(_ rect: StickyGlassRect, full: StickyGlassRect) -> CGRect {
        CGRect(x: rect.x - full.x, y: full.height - (rect.y + rect.height - full.y),
               width: rect.width, height: rect.height)
    }

    private static func stroke(_ path: Path, width: CGFloat, ink: StickyGlassInk.RGBA, halo: StickyGlassInk.RGBA?,
                        context: inout GraphicsContext) {
        if let halo {
            context.stroke(path, with: .color(halo.color),
                           style: StrokeStyle(lineWidth: width + CGFloat(StickyGlassInk.haloWidth - StickyGlassInk.coreWidth),
                                              lineCap: .round, lineJoin: .round))
        }
        context.stroke(path, with: .color(ink.color),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private static func drawInk(_ text: String, in rect: CGRect, context: inout GraphicsContext,
                         ink: StickyGlassInk.RGBA, halo: StickyGlassInk.RGBA?) {
        let font = Font.system(size: 15, weight: .medium)
        if let halo {
            let glow = Text(text).font(font).foregroundStyle(halo.color)
            for shift in [CGSize(width: -0.8, height: 0), CGSize(width: 0.8, height: 0),
                          CGSize(width: 0, height: -0.8), CGSize(width: 0, height: 0.8)] {
                context.draw(glow, in: rect.offsetBy(dx: shift.width, dy: shift.height))
            }
        }
        context.draw(Text(text).font(font).foregroundStyle(ink.color), in: rect)
    }

    private func toolbar(wash: StickyGlassInk.RGBA, ink: StickyGlassInk.RGBA) -> some View {
        let bar = editor.toolbarFrame(on: visible)
        let frame = Self.localRect(bar, full: full)
        HStack(spacing: StickyGlassEditor.buttonGap) {
            ForEach(Array(editor.buttons(on: visible).enumerated()), id: \.offset) { _, button in
                let selected = isSelected(button)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? ink.color : wash.color)
                    .frame(width: StickyGlassEditor.buttonSide, height: StickyGlassEditor.buttonSide)
                    .overlay {
                        Image(systemName: symbol(button.role))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(selected ? Color.white : ink.color)
                    }
                    .accessibilityLabel(button.title)
            }
        }
        .padding(StickyGlassEditor.toolbarPad)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(wash.color)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(ink.color.opacity(0.35), lineWidth: 1)
                }
        }
        .position(x: frame.midX, y: frame.midY)
    }

    private func isSelected(_ button: StickyGlassButton) -> Bool {
        if case .tool(let tool) = button.role { return editor.tool == tool }
        return false
    }

    private func symbol(_ role: StickyGlassButton.Role) -> String {
        switch role {
        case .tool(.rectangle): "rectangle"
        case .tool(.oval): "oval"
        case .tool(.arrow): "arrow.up.right"
        case .tool(.ink): "scribble"
        case .tool(.sticky): "note.text"
        case .close: "xmark"
        }
    }

}

private extension StickyGlassInk.RGBA {
    var color: Color { Color(red: red, green: green, blue: blue, opacity: alpha) }
}
