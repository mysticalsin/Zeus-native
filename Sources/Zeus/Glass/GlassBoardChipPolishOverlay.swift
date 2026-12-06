import AppKit
import SwiftUI
import ZeusCore

private func cg(_ value: Double) -> CGFloat { CGFloat(value) }

/// The polished glass-board tool chips, in a panel the size of that row, above the Dock.
///
/// The panel level is `GlassBoardChipPolish.panelLevel` (25). The panel covers the row only.
/// Empty padding and the Glass label do not take the click: the hosting view returns nil there,
/// so the desktop underneath still receives it. Done hides the board. This row does not draw strokes.
@MainActor
final class GlassBoardChipPolishOverlay {
    static let shared = GlassBoardChipPolishOverlay()

    private var panel: GlassBoardPolishPanel?
    private var host: GlassBoardPolishHitView?
    private var model: GlassBoardChipPolishModel?
    private var state = GlassBoardChipPolish.State.initial
    private var layout: GlassBoardChipPolish.Layout?
    private var screenObserver: NSObjectProtocol?
    private var keyMonitor: Any?

    func toggle() {
        if panel != nil { hide() } else { show() }
    }

    func show() {
        guard StartupPolicy.current.allows(.panelUI), !StartupPolicy.current.isQA, !TopBarStyle.isSnapshot else { return }
        guard panel == nil else { return }
        guard relayout(animateSelection: false) else { return }
        installWatchers()
        panel?.makeKey()
        ZeusWindowSharing.refreshFromAppState()
    }

    func hide() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        panel?.close()
        panel?.contentView = nil
        panel = nil
        host = nil
        model = nil
        layout = nil
        state.dismissed = false
        state.pressed = nil
        state.travel = 0
    }

    private func installWatchers() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.relayout(animateSelection: false) }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { GlassBoardChipPolishOverlay.shared.handleKey(event) }
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard panel?.isKeyWindow == true, layout != nil else { return event }
        let key: GlassBoardChipPolish.Key?
        switch event.specialKey {
        case .some(.leftArrow): key = .left
        case .some(.rightArrow): key = .right
        default:
            if event.keyCode == 53 { key = .escape }
            else if event.keyCode == 36 || event.charactersIgnoringModifiers == "\r" { key = .confirm }
            else { key = nil }
        }
        guard let key, let layout else { return event }
        let next = GlassBoardChipPolish.key(key, state: state, layout: layout, reduceMotion: Motion.reduced)
        if next.dismissed {
            hide()
            return nil
        }
        let moved = next.selected != state.selected
        state = next
        if let refreshed = refreshedLayout() {
            self.layout = refreshed
            publish(animateSelection: moved)
        }
        return nil
    }

    private func press(_ id: String) {
        guard let layout else { return }
        let next = GlassBoardChipPolish.press(id, state: state, layout: layout)
        guard next != state else { return }
        state = next
        publish(animateSelection: false)
    }

    private func cancelPress() {
        let next = GlassBoardChipPolish.cancelPress(state)
        guard next != state else { return }
        state = next
        publish(animateSelection: false)
    }

    private func release(_ id: String) {
        guard let layout else { return }
        let next = GlassBoardChipPolish.release(id, state: state, layout: layout, reduceMotion: Motion.reduced)
        if next.dismissed {
            hide()
            return
        }
        let moved = next.selected != state.selected
        state = next
        if let refreshed = refreshedLayout() {
            self.layout = refreshed
            publish(animateSelection: moved)
        }
    }

    @discardableResult
    private func relayout(animateSelection: Bool) -> Bool {
        guard let screen = panel?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return false }
        guard let measured = GlassBoardChipPolish.measure(screen: boardRect(screen.frame), visible: boardRect(screen.visibleFrame)),
              let next = GlassBoardChipPolish.layout(
                screen: boardRect(screen.frame), menuBar: measured.menuBar, dockEdge: measured.edge,
                dockThickness: measured.thickness, dockReserved: measured.reserved, selected: state.selected)
        else {
            hide()
            return false
        }
        layout = next
        if panel == nil { panel = makePanel(frame: nsRect(next.board)) }
        publish(animateSelection: animateSelection)
        return true
    }

    private func refreshedLayout() -> GlassBoardChipPolish.Layout? {
        guard let screen = panel?.screen ?? NSScreen.main ?? NSScreen.screens.first,
              let measured = GlassBoardChipPolish.measure(screen: boardRect(screen.frame), visible: boardRect(screen.visibleFrame))
        else { return nil }
        return GlassBoardChipPolish.layout(
            screen: boardRect(screen.frame), menuBar: measured.menuBar, dockEdge: measured.edge,
            dockThickness: measured.thickness, dockReserved: measured.reserved, selected: state.selected)
    }

    private func publish(animateSelection: Bool) {
        guard let layout, let panel else { return }
        let reduced = Motion.reduced
        let travel = animateSelection && !reduced && state.travel > 0
        let animation: Animation? = travel
            ? .spring(response: GlassBoardChipPolish.selectionResponse, dampingFraction: GlassBoardChipPolish.selectionDamping)
            : nil
        let model = self.model ?? GlassBoardChipPolishModel()
        self.model = model
        let apply = {
            model.layout = layout
            model.state = self.state
            model.reduceMotion = reduced
        }
        if let animation {
            withAnimation(animation, apply)
        } else {
            apply()
        }
        let frame = nsRect(layout.board)
        panel.setFrame(frame, display: true)
        if let host {
            host.frame = NSRect(origin: .zero, size: frame.size)
            host.sync(layout)
        } else {
            let view = GlassBoardChipPolishRowView(
                model: model,
                onPress: { [weak self] id in self?.press(id) },
                onCancel: { [weak self] in self?.cancelPress() },
                onRelease: { [weak self] id in self?.release(id) })
            let hosting = GlassBoardPolishHitView(rootView: view)
            hosting.frame = NSRect(origin: .zero, size: frame.size)
            hosting.sync(layout)
            panel.contentView = hosting
            host = hosting
            panel.orderFrontRegardless()
        }
    }

    private func makePanel(frame: NSRect) -> GlassBoardPolishPanel {
        let panel = GlassBoardPolishPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: GlassBoardChipPolish.panelLevel)
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        panel.becomesKeyOnlyIfNeeded = false
        return panel
    }

    private func boardRect(_ rect: NSRect) -> GlassBoardChipPolish.Rect {
        GlassBoardChipPolish.Rect(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width), height: Double(rect.size.height))
    }

    private func nsRect(_ rect: GlassBoardChipPolish.Rect) -> NSRect {
        NSRect(x: cg(rect.x), y: cg(rect.y), width: cg(rect.width), height: cg(rect.height))
    }
}

private final class GlassBoardChipPolishModel: ObservableObject {
    @Published var layout: GlassBoardChipPolish.Layout?
    @Published var state = GlassBoardChipPolish.State.initial
    @Published var reduceMotion = false
}

private final class GlassBoardPolishPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class GlassBoardPolishHitView: NSHostingView<GlassBoardChipPolishRowView> {
    private var boardMinX = 0.0
    private var boardMinY = 0.0
    private var clickable: [GlassBoardChipPolish.Rect] = []

    func sync(_ layout: GlassBoardChipPolish.Layout) {
        boardMinX = layout.board.minX
        boardMinY = layout.board.minY
        clickable = layout.chips.filter(\.takesClick).map(\.frame)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        let x = boardMinX + Double(local.x)
        let y = boardMinY + Double(local.y)
        guard clickable.contains(where: { $0.contains(x, y) }) else { return nil }
        return super.hitTest(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct GlassBoardChipPolishRowView: View {
    @ObservedObject var model: GlassBoardChipPolishModel
    var onPress: (String) -> Void
    var onCancel: () -> Void
    var onRelease: (String) -> Void

    @Namespace private var pill
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let layout = model.layout
        let solid = reduceTransparency || TopBarStyle.isSnapshot
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: cg(GlassBoardChipPolish.boardRadius), style: .continuous)
                .fill(Glass.canvas.opacity(GlassBoardChipPolish.boardOpacity(reduceTransparency: solid)))
                .overlay(
                    RoundedRectangle(cornerRadius: cg(GlassBoardChipPolish.boardRadius), style: .continuous)
                        .strokeBorder(Glass.hairline, lineWidth: cg(GlassBoardChipPolish.hairline))
                )
            if let layout {
                ForEach(layout.chips) { chip in
                    chipControl(chip)
                        .frame(width: cg(chip.frame.width), height: cg(chip.frame.height))
                        .offset(x: cg(chip.frame.minX - layout.board.minX), y: cg(layout.board.maxY - chip.frame.maxY))
                }
            }
        }
        .frame(width: cg(layout?.board.width ?? 0), height: cg(layout?.board.height ?? 0), alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Glass board tools")
    }

    @ViewBuilder
    private func chipControl(_ chip: GlassBoardChipPolish.Chip) -> some View {
        let face = GlassBoardChipPolish.face(chip: chip, state: model.state, reduceMotion: model.reduceMotion)
        if chip.takesClick {
            Button(action: { onRelease(chip.id) }) {
                chipLabel(chip, face: face)
            }
            .buttonStyle(GlassBoardChipPolishStyle(face: face, reduceMotion: model.reduceMotion, pill: pill))
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { value in
                let inside = value.location.x >= 0 && value.location.y >= 0
                    && value.location.x < cg(chip.frame.width) && value.location.y < cg(chip.frame.height)
                if inside { onPress(chip.id) } else { onCancel() }
            }.onEnded { value in
                let inside = value.location.x >= 0 && value.location.y >= 0
                    && value.location.x < cg(chip.frame.width) && value.location.y < cg(chip.frame.height)
                if !inside { onCancel() }
            })
            .accessibilityLabel(chip.title)
            .accessibilityValue(GlassBoardChipPolish.spokenValue(chip: chip, state: model.state))
            .accessibilityHint(GlassBoardChipPolish.spokenHint(chip: chip))
            .accessibilityAddTraits(face.showsCheck ? .isSelected : [])
        } else {
            chipLabel(chip, face: face)
                .allowsHitTesting(false)
                .accessibilityLabel(chip.title)
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private func chipLabel(_ chip: GlassBoardChipPolish.Chip, face: GlassBoardChipPolish.Face) -> some View {
        let titleSize = chip.symbol.isEmpty ? 10.0 : GlassBoardChipPolish.titleSize
        let titleWeight: Font.Weight = chip.symbol.isEmpty ? .bold : .semibold
        return HStack(spacing: cg(GlassBoardChipPolish.contentGap)) {
            if !chip.symbol.isEmpty {
                Image(systemName: chip.symbol)
                    .font(.system(size: cg(GlassBoardChipPolish.symbolSize), weight: .semibold))
                    .accessibilityHidden(true)
            }
            if face.showsTitle {
                Text(chip.title)
                    .font(Glass.font(cg(titleSize), titleWeight))
                    .lineLimit(1)
            }
            if face.showsCheck {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(ink(face.ink))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func ink(_ ink: GlassBoardChipPolish.Ink) -> Color {
        switch ink {
        case .onPill: .black
        case .primary: Glass.text
        case .secondary: Glass.secondary
        }
    }
}

private struct GlassBoardChipPolishStyle: ButtonStyle {
    var face: GlassBoardChipPolish.Face
    var reduceMotion: Bool
    var pill: Namespace.ID

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: cg(GlassBoardChipPolish.chipRadius), style: .continuous)
                    .fill(fill)
                if face.fill == .pill {
                    RoundedRectangle(cornerRadius: cg(GlassBoardChipPolish.chipRadius - GlassBoardChipPolish.pillInset), style: .continuous)
                        .fill(Color.white)
                        .padding(cg(GlassBoardChipPolish.pillInset))
                        .matchedGeometryEffect(id: "glass-board-pill", in: pill, properties: reduceMotion ? [] : .frame)
                }
            }
            .overlay {
                if face.ring > 0 {
                    RoundedRectangle(cornerRadius: cg(GlassBoardChipPolish.chipRadius), style: .continuous)
                        .strokeBorder(Glass.text.opacity(face.ring > 1 ? 0.92 : 0.45), lineWidth: cg(face.ring))
                }
            }
            .scaleEffect(cg(face.scale))
            .animation(reduceMotion ? nil : .easeOut(duration: GlassBoardChipPolish.pressDuration), value: face.scale)
            .contentShape(RoundedRectangle(cornerRadius: cg(GlassBoardChipPolish.chipRadius), style: .continuous))
    }

    private var fill: Color {
        switch face.fill {
        case .none, .pill: .clear
        case .raised: Glass.fillRaised
        case .pressed: Glass.fillPressed
        }
    }
}
