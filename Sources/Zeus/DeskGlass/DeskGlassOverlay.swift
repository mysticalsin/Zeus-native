import AppKit
import SwiftUI
import ZeusCore

/// A clear panel over the desktop. Empty glass does not take the click. The tool row, a sticky,
/// and a stroke that has actually traveled do. Opacity is assigned on the panel; the buffer stays clear.
@MainActor
final class DeskGlassOverlay {
    static let shared = DeskGlassOverlay()

    private let model = DeskGlassModel()
    private var panel: DeskGlassPanel?
    private var monitors: [Any] = []
    private var strokeFromGlobal: Bool?

    func toggle() {
        if panel?.isVisible == true { hide() } else { show() }
    }

    func show() {
        guard panel == nil else {
            panel?.orderFrontRegardless()
            return
        }
        let screen = NSScreen.main ?? NSScreen.screens.first
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let dock = screen.map { max(0, $0.visibleFrame.minY - $0.frame.minY) } ?? 0
        model.replaceCanvas(DeskSize(width: frame.width, height: frame.height), dock: dock)

        var flags = model.session.panelFlags
        flags.assignOpacity(false)
        let panel = DeskGlassPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = flags.isOpaque
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: DeskGlassMetrics.panelLevel)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.animationBehavior = .none
        panel.isMovable = false
        let host = NSHostingView(rootView: DeskGlassSurface(model: model))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = host
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        panel.orderFrontRegardless()
        self.panel = panel
        installMonitors()
    }

    func hide() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        strokeFromGlobal = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        guard let panel else { return }
        ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
    }

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.receive(event, global: true) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return event }
                return self.receive(event, global: false)
            }
        }) {
            monitors.append(local)
        }
    }

    @discardableResult
    private func receive(_ event: NSEvent, global: Bool) -> NSEvent? {
        guard let panel else { return event }
        if event.type == .keyDown { return global ? event : key(event) }
        let point = boardPoint(in: panel)
        if event.type == .mouseMoved, strokeFromGlobal == nil {
            let accepts = model.session.hoverCaptures(point)
            if panel.ignoresMouseEvents == accepts { panel.ignoresMouseEvents = !accepts }
            return event
        }
        let fromGlobal = strokeFromGlobal ?? panel.ignoresMouseEvents
        guard global == fromGlobal else { return event }
        switch event.type {
        case .leftMouseDown:
            strokeFromGlobal = panel.ignoresMouseEvents
            model.down(point, monitor: global ? .global : .local)
        case .leftMouseDragged:
            model.move(point)
        case .leftMouseUp:
            model.up(point)
            strokeFromGlobal = nil
            if model.session.editing {
                panel.ignoresMouseEvents = false
                panel.makeKey()
            } else {
                panel.ignoresMouseEvents = !model.session.hoverCaptures(point)
            }
        default:
            break
        }
        return event
    }

    private func key(_ event: NSEvent) -> NSEvent? {
        guard panel?.isKeyWindow == true, !model.session.editing else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags.contains(.command) {
            if characters == "z", model.undo() { return nil }
            if characters == "d", model.perform(.duplicate) { return nil }
            if characters == "]" || characters == "f", model.perform(.forward) { return nil }
            return event
        }
        if let digit = characters.first, let slot = Int(String(digit)), model.perform(.toolSlot(slot)) { return nil }
        let shift = flags.contains(.shift)
        switch Int(event.keyCode) {
        case 123: return model.perform(.nudge(dx: -1, dy: 0, shift: shift)) ? nil : event
        case 124: return model.perform(.nudge(dx: 1, dy: 0, shift: shift)) ? nil : event
        case 125: return model.perform(.nudge(dx: 0, dy: 1, shift: shift)) ? nil : event
        case 126: return model.perform(.nudge(dx: 0, dy: -1, shift: shift)) ? nil : event
        case 51, 117: return model.perform(.delete) ? nil : event
        default: return event
        }
    }

    private func boardPoint(in panel: NSPanel) -> DeskPoint {
        let mouse = NSEvent.mouseLocation
        return DeskPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
    }
}

private final class DeskGlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DeskGlassModel: ObservableObject {
    @Published var session = DeskGlassSession()

    func replaceCanvas(_ canvas: DeskSize, dock: Double) {
        var next = DeskGlassSession(canvas: canvas, dockHeight: dock)
        next.tool = session.tool
        next.swatch = session.swatch
        next.weight = session.weight
        next.pattern = session.pattern
        next.reduceMotion = session.reduceMotion
        next.reduceTransparency = session.reduceTransparency
        session = next
    }

    func down(_ point: DeskPoint, monitor: DeskMonitor) { _ = session.pointerDown(at: point, monitor: monitor) }
    func move(_ point: DeskPoint) { _ = session.pointerMove(to: point) }
    func up(_ point: DeskPoint) { _ = session.pointerUp(at: point) }
    func press(_ id: String) { session.pressChip(id) }
    func setReduceMotion(_ value: Bool) { session.reduceMotion = value }
    func setReduceTransparency(_ value: Bool) { session.reduceTransparency = value }
    func text(of id: String) -> String { session.sticky(id)?.text ?? "" }

    func setText(_ text: String, of id: String) { _ = session.setText(text, of: id) }
    func finishEditing() { session.finishEditing() }

    @discardableResult func undo() -> Bool { session.undo() }
    @discardableResult func perform(_ command: DeskCommand) -> Bool { session.perform(command) }
}

private struct DeskGlassSurface: View {
    @ObservedObject var model: DeskGlassModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            Canvas { context, _ in
                for stroke in model.session.renderStrokes() {
                    guard let first = stroke.points.first else { continue }
                    var path = Path()
                    path.move(to: CGPoint(x: first.x, y: first.y))
                    for point in stroke.points.dropFirst() {
                        path.addLine(to: CGPoint(x: point.x, y: point.y))
                    }
                    if stroke.closed { path.closeSubpath() }
                    let color = Color(deskHex: stroke.hex).opacity(stroke.alpha)
                    if stroke.filled {
                        context.fill(path, with: .color(color))
                    } else {
                        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: stroke.width, lineCap: .round, lineJoin: .round, dash: stroke.dash))
                    }
                }
            }
            .allowsHitTesting(false)
            ForEach(model.session.renderCards()) { card in
                DeskStickyCard(card: card, model: model)
            }
            ForEach(model.session.chipControls()) { control in
                DeskChipButton(control: control, opaque: reduceTransparency, model: model)
            }
        }
        .onAppear {
            model.setReduceMotion(reduceMotion)
            model.setReduceTransparency(reduceTransparency)
        }
        .onChange(of: reduceMotion) { _, value in model.setReduceMotion(value) }
        .onChange(of: reduceTransparency) { _, value in model.setReduceTransparency(value) }
    }
}

private struct DeskChipButton: View {
    let control: DeskChipControl
    let opaque: Bool
    @ObservedObject var model: DeskGlassModel

    var body: some View {
        Group {
            if control.isPill {
                Text(control.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: control.frame.width, height: control.frame.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else {
                Button { model.press(control.id) } label: {
                    chipLabel
                        .frame(width: control.frame.width, height: control.frame.height)
                        .background(Color.white.opacity(opaque ? 0.94 : 0.62), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(ring, lineWidth: control.selected ? 2 : 0))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(control.title)
                .accessibilityAddTraits(control.selected ? .isSelected : [])
            }
        }
        .offset(x: control.frame.minX, y: control.frame.minY)
    }

    private var ring: Color { Color(deskHex: DeskGlassMetrics.selectionRing) }

    @ViewBuilder private var chipLabel: some View {
        if let swatch = control.swatch {
            Circle().fill(Color(deskHex: swatch.hex)).padding(6)
                .overlay(Circle().stroke(ring, lineWidth: control.selected ? 2 : 0).padding(3))
        } else if let weight = control.weight {
            Capsule().fill(Color(deskHex: model.session.swatch.hex)).frame(width: 16, height: weight.points)
        } else {
            Text(control.title).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

private struct DeskStickyCard: View {
    let card: DeskRenderCard
    @ObservedObject var model: DeskGlassModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(deskHex: card.hex).opacity(card.alpha))
            DeskFold(points: card.fold, origin: card.rect.origin)
                .fill(Color(deskHex: card.hex).opacity(min(1, card.alpha + 0.12)))
            if card.editing {
                TextField("Note", text: Binding(get: { model.text(of: card.id) }, set: { model.setText($0, of: card.id) }), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .frame(width: card.textRect.width, height: card.textRect.height, alignment: .topLeading)
                    .offset(x: card.textRect.minX - card.rect.minX, y: card.textRect.minY - card.rect.minY)
                    .onSubmit { model.finishEditing() }
            } else {
                Text(card.text)
                    .font(.system(size: 13))
                    .frame(width: card.textRect.width, height: card.textRect.height, alignment: .topLeading)
                    .offset(x: card.textRect.minX - card.rect.minX, y: card.textRect.minY - card.rect.minY)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: card.rect.width, height: card.rect.height)
        .offset(x: card.rect.minX, y: card.rect.minY)
        .accessibilityLabel(card.text.isEmpty ? "Sticky" : card.text)
    }
}

private struct DeskFold: Shape {
    var points: [DeskPoint]
    var origin: DeskPoint

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count == 3 else { return path }
        _ = rect
        path.move(to: CGPoint(x: points[0].x - origin.x, y: points[0].y - origin.y))
        path.addLine(to: CGPoint(x: points[1].x - origin.x, y: points[1].y - origin.y))
        path.addLine(to: CGPoint(x: points[2].x - origin.x, y: points[2].y - origin.y))
        path.closeSubpath()
        return path
    }
}

private extension DeskRect {
    var origin: DeskPoint { DeskPoint(x: minX, y: minY) }
}

private extension Color {
    init(deskHex hex: String) {
        var body = hex
        if body.hasPrefix("#") { body.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: body).scanHexInt64(&value)
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
