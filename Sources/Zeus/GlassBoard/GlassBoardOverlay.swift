import AppKit
import SwiftUI
import ZeusCore

/// Clear desktop glass for shapes, arrows, ink, and stickies.
/// Empty glass stays click-through. The tool chip is a row of buttons above the Dock's band.
@MainActor
final class GlassBoardOverlay: NSObject {
    static let shared = GlassBoardOverlay()

    private var panel: GlassBoardPanel?
    private var session = GlassBoardSession()
    private var inkHost: NSHostingView<GlassInkCanvas>?
    private var chipRow: NSStackView?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var hoverTimer: Timer?
    private let chipWidth = 860.0
    private let chipHeight = 36.0
    private let tools: [(String, GlassTool)] = [
        ("Select", .select), ("Rectangle", .rectangle), ("Diamond", .diamond), ("Ellipse", .ellipse),
        ("Triangle", .triangle), ("Arrow", .arrow), ("Line", .line), ("Ink", .ink),
        ("Text", .text), ("Sticky", .sticky), ("Eraser", .eraser),
    ]

    private override init() { super.init() }

    func toggle() {
        if panel?.isVisible == true { hide() } else { show() }
    }

    func show() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        installPanel(on: screen)
        session.reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        session.show()
        applyPolicy(at: GlassPoint(x: -20, y: -20))
        refresh()
        startMonitors()
        startHover()
        panel?.orderFrontRegardless()
    }

    func hide() {
        session.hide()
        stopMonitors()
        hoverTimer?.invalidate()
        hoverTimer = nil
        panel?.ignoresMouseEvents = true
        panel?.allowsKey = false
        panel?.orderOut(nil)
    }

    private func installPanel(on screen: NSScreen) {
        let frame = screen.frame
        if let panel {
            panel.setFrame(frame, display: true)
            panel.isOpaque = false
            panel.level = GlassBoardPanel.aboveDock
            return
        }
        let panel = GlassBoardPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.level = GlassBoardPanel.aboveDock
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.ignoresMouseEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        let root = NSView(frame: NSRect(origin: .zero, size: frame.size))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = root
        self.panel = panel
        installInk(in: root)
        installChip(in: root)
    }

    private func installInk(in root: NSView) {
        let host = NSHostingView(rootView: GlassInkCanvas(marks: [], callouts: [], reducedMotion: true))
        host.sizingOptions = []
        host.frame = root.bounds
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        root.addSubview(host)
        inkHost = host
    }

    private func installChip(in root: NSView) {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        row.layer?.cornerRadius = 16
        for (index, item) in tools.enumerated() {
            let button = NSButton(title: item.0, target: self, action: #selector(chooseTool(_:)))
            button.tag = index
            button.bezelStyle = .inline
            button.isBordered = false
            button.font = .systemFont(ofSize: 11)
            button.contentTintColor = .white
            button.setAccessibilityLabel("\(item.0)")
            row.addArrangedSubview(button)
        }
        let done = NSButton(title: "Done", target: self, action: #selector(finishFromChip(_:)))
        done.bezelStyle = .inline
        done.font = .systemFont(ofSize: 11, weight: .semibold)
        done.contentTintColor = .white
        done.tag = -1
        done.setAccessibilityLabel("Done")
        row.addArrangedSubview(done)
        root.addSubview(row)
        chipRow = row
    }

    @objc private func chooseTool(_ sender: NSButton) {
        guard tools.indices.contains(sender.tag) else { return }
        session.selectTool(tools[sender.tag].1)
        if let chip = chipRow?.frame {
            applyPolicy(at: glassPoint(fromChip: chip) ?? GlassPoint(x: 0, y: 0))
        }
        refresh()
    }

    @objc private func finishFromChip(_ sender: NSButton) {
        hide()
    }

    private func refresh() {
        guard let panel, let root = panel.contentView else { return }
        root.frame = NSRect(origin: .zero, size: panel.frame.size)
        inkHost?.frame = root.bounds
        inkHost?.rootView = GlassInkCanvas(
            marks: session.presented(in: panelRect).map(\.mark),
            callouts: session.presented(in: panelRect).compactMap(\.calloutFrame),
            reducedMotion: session.reducedMotion
        )
        placeChip()
        highlightArmedTool()
    }

    private func placeChip() {
        guard let panel, let row = chipRow else { return }
        let chip = currentChip
        let appKitY = panel.frame.height - chip.y - chip.height
        row.frame = NSRect(x: chip.x, y: appKitY, width: chip.width, height: chip.height)
    }

    private func highlightArmedTool() {
        guard let row = chipRow else { return }
        for case let button as NSButton in row.arrangedSubviews {
            guard tools.indices.contains(button.tag) else { continue }
            let armed = tools[button.tag].1 == session.tool
            button.font = .systemFont(ofSize: 11, weight: armed ? .semibold : .regular)
        }
    }

    private func applyPolicy(at point: GlassPoint) {
        guard let panel else { return }
        let policy = session.chromePolicy(at: point, chip: currentChip)
        panel.ignoresMouseEvents = policy.ignoresMouseEvents
        panel.allowsKey = policy.canBecomeKey
        if session.phase == .editing, policy.canBecomeKey, !panel.isKeyWindow {
            panel.makeKey()
        }
    }

    private var panelRect: GlassRect {
        guard let panel else { return GlassRect(x: 0, y: 0, width: 1, height: 1) }
        return GlassRect(x: 0, y: 0, width: panel.frame.width, height: panel.frame.height)
    }

    private var currentChip: GlassRect {
        guard let panel, let screen = panel.screen ?? NSScreen.main else {
            return GlassRect(x: 12, y: 12, width: chipWidth, height: chipHeight)
        }
        let frame = panel.frame
        let visible = screen.visibleFrame
        let visibleTopLeft = GlassRect(
            x: visible.minX - frame.minX,
            y: frame.maxY - visible.maxY,
            width: visible.width,
            height: visible.height
        )
        return GlassChipLayout.frame(
            panel: panelRect,
            visible: visibleTopLeft,
            contentWidth: chipWidth,
            contentHeight: chipHeight
        )
    }

    /// Mouse location is readable without Accessibility. The chip captures only while the pointer is on it.
    private func startHover() {
        hoverTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackHover() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    private func trackHover() {
        guard panel?.isVisible == true, let point = glassPoint(NSEvent.mouseLocation) else { return }
        switch session.phase {
        case .drawing, .moving, .erasing, .marquee, .editing:
            return
        case .idle, .armed, .latent:
            applyPolicy(at: point)
        }
    }

    private func startMonitors() {
        stopMonitors()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
            let kind = event.type
            let keyCode = event.keyCode
            let characters = event.charactersIgnoringModifiers ?? ""
            let location = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
            MainActor.assumeIsolated {
                self?.ingestLocal(kind: kind, keyCode: keyCode, characters: characters, global: location)
            }
            return event
        }
        AccessibilityGate.whenTrusted(key: "glass-board-pointer") { [weak self] in
            MainActor.assumeIsolated { self?.installGlobalMonitor() }
        }
    }

    private func installGlobalMonitor() {
        guard globalMonitor == nil, AccessibilityGate.trusted else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let kind = event.type
            let location = NSEvent.mouseLocation
            MainActor.assumeIsolated { self?.ingestPointer(kind: kind, global: location) }
        }
    }

    private func stopMonitors() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
        AccessibilityGate.cancelWaiting(key: "glass-board-pointer")
    }

    private func ingestLocal(kind: NSEvent.EventType, keyCode: UInt16, characters: String, global: NSPoint) {
        if kind == .keyDown {
            guard panel?.isKeyWindow == true else { return }
            if keyCode == 53 { session.handleKey("escape") }
            else if keyCode == 51 { session.handleKey("backspace") }
            else { session.handleKey(characters) }
            refresh()
            return
        }
        ingestPointer(kind: kind, global: global)
    }

    private func ingestPointer(kind: NSEvent.EventType, global: NSPoint) {
        guard panel?.isVisible == true, session.armedToolID != nil, let point = glassPoint(global) else { return }
        let chip = currentChip
        switch kind {
        case .leftMouseDown:
            session.pointerDown(at: point, chip: chip)
        case .leftMouseDragged:
            session.pointerMove(to: point)
        case .leftMouseUp:
            session.pointerUp(at: point)
        default:
            return
        }
        applyPolicy(at: point)
        refresh()
    }

    private func glassPoint(_ global: NSPoint) -> GlassPoint? {
        guard let panel else { return nil }
        let frame = panel.frame
        return GlassPoint(x: global.x - frame.minX, y: frame.maxY - global.y)
    }

    private func glassPoint(fromChip rect: NSRect) -> GlassPoint? {
        guard let panel else { return nil }
        return GlassPoint(x: rect.midX, y: panel.frame.height - rect.midY)
    }
}

final class GlassBoardPanel: NSPanel {
    /// Dock windows sit at level 20. This panel stays above that band. Opacity is assigned, not overridden.
    static let aboveDock = NSWindow.Level(rawValue: 25)
    var allowsKey = false

    override var canBecomeKey: Bool { MainActor.assumeIsolated { allowsKey } }
    override var canBecomeMain: Bool { false }

    /// Empty glass is absent from the hit test. A chip button still is.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        MainActor.assumeIsolated {
            guard let content = self.contentView else { return nil }
            let local = content.convert(self.convertPoint(fromScreen: point), from: nil)
            if let hit = content.hitTest(local), hit is NSButton || hit.superview is NSStackView {
                return hit
            }
            if self.ignoresMouseEvents { return nil }
            return content.hitTest(local)
        }
    }
}

private struct GlassInkCanvas: View {
    var marks: [GlassInkMark]
    var callouts: [GlassRect]
    var reducedMotion: Bool

    var body: some View {
        Canvas { context, _ in
            for mark in marks {
                draw(mark, in: &context)
            }
            for frame in callouts {
                let rect = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
                context.stroke(Path(roundedRect: rect, cornerRadius: 8), with: .color(.white.opacity(0.9)), lineWidth: 1)
            }
        }
        .background(Color.clear)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ mark: GlassInkMark, in context: inout GraphicsContext) {
        guard mark.points.count >= 2 else { return }
        let color = GlassInkCanvas.color(mark.style.color)
        if mark.kind == .sticky {
            let box = mark.bounds
            let rect = CGRect(x: box.x, y: box.y, width: box.width, height: box.height)
            context.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(Color(red: 0.96, green: 0.89, blue: 0.66).opacity(GlassInkLimits.stickyWashOpacity)))
            if !mark.text.isEmpty {
                context.draw(Text(mark.text).font(.caption).foregroundStyle(.black), in: rect.insetBy(dx: 8, dy: 8))
            }
            return
        }
        var path = Path()
        switch mark.kind {
        case .ellipse:
            let box = mark.bounds
            path.addEllipse(in: CGRect(x: box.x, y: box.y, width: box.width, height: box.height))
        case .diamond:
            let box = mark.bounds
            path.move(to: CGPoint(x: box.x + box.width / 2, y: box.y))
            path.addLine(to: CGPoint(x: box.maxX, y: box.y + box.height / 2))
            path.addLine(to: CGPoint(x: box.x + box.width / 2, y: box.maxY))
            path.addLine(to: CGPoint(x: box.x, y: box.y + box.height / 2))
            path.closeSubpath()
        case .rectangle, .text:
            let box = mark.bounds
            path.addRect(CGRect(x: box.x, y: box.y, width: box.width, height: box.height))
        case .triangle:
            guard mark.points.count >= 3 else { return }
            path.move(to: CGPoint(x: mark.points[0].x, y: mark.points[0].y))
            path.addLine(to: CGPoint(x: mark.points[1].x, y: mark.points[1].y))
            path.addLine(to: CGPoint(x: mark.points[2].x, y: mark.points[2].y))
            path.closeSubpath()
        case .arrow:
            let start = mark.points[0]
            let end = mark.points[mark.points.count - 1]
            path.move(to: CGPoint(x: start.x, y: start.y))
            path.addQuadCurve(to: CGPoint(x: end.x, y: end.y), control: control(start, end))
            path.addLines(arrowHead(start, end))
        default:
            path.move(to: CGPoint(x: mark.points[0].x, y: mark.points[0].y))
            for index in mark.points.indices.dropFirst() {
                let previous = mark.points[index - 1]
                let point = mark.points[index]
                path.addQuadCurve(to: CGPoint(x: point.x, y: point.y), control: control(previous, point))
            }
        }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: mark.style.weight, lineCap: .round, dash: dash(mark.style)))
        if mark.kind == .text, !mark.text.isEmpty {
            let box = mark.bounds
            context.draw(Text(mark.text).font(.body).foregroundStyle(color), in: CGRect(x: box.x + 4, y: box.y + 2, width: max(1, box.width - 8), height: max(1, box.height - 4)))
        }
    }

    private func control(_ start: GlassPoint, _ end: GlassPoint) -> CGPoint {
        let point = GlassSketch.control(from: start, to: end, reducedMotion: reducedMotion)
        return CGPoint(x: point.x, y: point.y)
    }

    private func dash(_ style: GlassStrokeStyle) -> [CGFloat] {
        let gap = GlassInkLimits.dottedGap(weight: style.weight)
        switch style.dash {
        case .solid: return []
        case .dashed: return [gap, gap]
        case .dotted: return [2, gap]
        }
    }

    private func arrowHead(_ start: GlassPoint, _ end: GlassPoint) -> [CGPoint] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = max(1, (dx * dx + dy * dy).squareRoot())
        let ux = dx / length
        let uy = dy / length
        let left = CGPoint(x: end.x - ux * 8 - uy * 6, y: end.y - uy * 8 + ux * 6)
        let tip = CGPoint(x: end.x, y: end.y)
        let right = CGPoint(x: end.x - ux * 8 + uy * 6, y: end.y - uy * 8 - ux * 6)
        return [left, tip, right]
    }

    private static func color(_ hex: String) -> Color {
        guard hex.count == 7, hex.hasPrefix("#"), let value = Int(hex.dropFirst(), radix: 16) else { return .white }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
