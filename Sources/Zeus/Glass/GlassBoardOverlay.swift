import AppKit
import SwiftUI
import ZeusCore

/// The glass board's tool chip row, in a panel the size of that row, above the Dock.
///
/// The panel level is `GlassBoardChipRow.panelLevel` (25), which is above the Dock.
/// The panel covers the chip row only, so the rest of the desktop still takes the click.
/// Empty padding and the Glass pill do not choose a tool. Done hides the board.
/// This row does not draw strokes.
@MainActor
final class GlassBoardOverlay {
    static let shared = GlassBoardOverlay()

    private var panel: GlassBoardPanel?
    private var host: NSHostingView<GlassBoardChipRowView>?
    private var state = GlassBoardChipRow.State.initial
    private var layout: GlassBoardChipRow.Layout?
    private var screenObserver: NSObjectProtocol?
    private var keyMonitor: Any?

    func toggle() {
        if panel != nil { hide() } else { show() }
    }

    func show() {
        guard StartupPolicy.current.allows(.panelUI), !StartupPolicy.current.isQA, !TopBarStyle.isSnapshot else { return }
        guard panel == nil else { return }
        guard relayout() else { return }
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
        layout = nil
        state.dismissed = false
        state.pressed = nil
        state.travel = 0
    }

    private func installWatchers() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.relayout() }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { GlassBoardOverlay.shared.handleKey(event) }
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard panel?.isKeyWindow == true, let layout else { return event }
        let key: GlassBoardChipRow.Key?
        switch event.specialKey {
        case .some(.leftArrow): key = .left
        case .some(.rightArrow): key = .right
        default:
            if event.keyCode == 53 { key = .escape }
            else if event.keyCode == 36 || event.charactersIgnoringModifiers == "\r" { key = .confirm }
            else { key = nil }
        }
        guard let key else { return event }
        state = GlassBoardChipRow.key(key, state: state, layout: layout, reduceMotion: Motion.reduced)
        if state.dismissed {
            hide()
        } else if let refreshed = refreshedLayout() {
            self.layout = refreshed
            render()
        }
        return nil
    }

    @discardableResult
    private func relayout() -> Bool {
        guard let screen = panel?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return false }
        guard let measured = GlassBoardChipRow.measure(screen: boardRect(screen.frame), visible: boardRect(screen.visibleFrame)),
              let next = GlassBoardChipRow.layout(
                screen: boardRect(screen.frame), menuBar: measured.menuBar, dockEdge: measured.edge,
                dockThickness: measured.thickness, dockReserved: measured.reserved, selected: state.selected)
        else {
            hide()
            return false
        }
        layout = next
        if panel == nil { panel = makePanel(frame: nsRect(next.board)) }
        render()
        return true
    }

    private func refreshedLayout() -> GlassBoardChipRow.Layout? {
        guard let screen = panel?.screen ?? NSScreen.main ?? NSScreen.screens.first,
              let measured = GlassBoardChipRow.measure(screen: boardRect(screen.frame), visible: boardRect(screen.visibleFrame))
        else { return nil }
        return GlassBoardChipRow.layout(
            screen: boardRect(screen.frame), menuBar: measured.menuBar, dockEdge: measured.edge,
            dockThickness: measured.thickness, dockReserved: measured.reserved, selected: state.selected)
    }

    private func activate(_ id: String) {
        guard let layout else { return }
        state = GlassBoardChipRow.release(id, state: state, layout: layout, reduceMotion: Motion.reduced)
        if state.dismissed {
            hide()
            return
        }
        if let refreshed = refreshedLayout() {
            self.layout = refreshed
            render()
        }
    }

    private func render() {
        guard let layout, let panel else { return }
        let view = GlassBoardChipRowView(layout: layout, state: state, reduceMotion: Motion.reduced) { [weak self] id in
            self?.activate(id)
        }
        let frame = nsRect(layout.board)
        panel.setFrame(frame, display: true)
        if let host {
            host.rootView = view
            host.frame = NSRect(origin: .zero, size: frame.size)
        } else {
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(origin: .zero, size: frame.size)
            panel.contentView = hosting
            host = hosting
            panel.orderFrontRegardless()
        }
    }

    private func makePanel(frame: NSRect) -> GlassBoardPanel {
        let panel = GlassBoardPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: GlassBoardChipRow.panelLevel)
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        return panel
    }

    private func boardRect(_ rect: NSRect) -> GlassBoardRect {
        GlassBoardRect(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width), height: Double(rect.size.height))
    }

    private func nsRect(_ rect: GlassBoardRect) -> NSRect {
        NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}

private final class GlassBoardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct GlassBoardChipRowView: View {
    var layout: GlassBoardChipRow.Layout
    var state: GlassBoardChipRow.State
    var reduceMotion: Bool
    var onActivate: @MainActor (String) -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Glass.canvas.opacity(reduceTransparency ? 1 : 0.78))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Glass.hairline, lineWidth: 1)
                )
            ForEach(layout.chips) { chip in
                chipControl(chip)
                    .frame(width: chip.frame.width, height: chip.frame.height)
                    .offset(x: chip.frame.minX - layout.board.minX, y: layout.board.maxY - chip.frame.maxY)
            }
        }
        .frame(width: layout.board.width, height: layout.board.height, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Glass board tools")
    }

    @ViewBuilder
    private func chipControl(_ chip: GlassBoardChip) -> some View {
        if chip.takesClick {
            Button(action: { onActivate(chip.id) }) {
                chipLabel(chip)
            }
            .buttonStyle(GlassBoardChipStyle(
                selected: chip.showsCheck,
                focused: state.focused == chip.id,
                reduceMotion: reduceMotion))
            .accessibilityLabel(chip.title)
            .accessibilityValue(chip.showsCheck ? "Selected" : "Not selected")
            .accessibilityAddTraits(chip.showsCheck ? .isSelected : [])
        } else {
            chipLabel(chip)
                .allowsHitTesting(false)
                .accessibilityLabel(chip.title)
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private func chipLabel(_ chip: GlassBoardChip) -> some View {
        let compact = chip.frame.width < 64
        return HStack(spacing: 4) {
            if !chip.symbol.isEmpty {
                Image(systemName: chip.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityHidden(true)
            }
            if !compact {
                Text(chip.title)
                    .font(Glass.caption)
                    .lineLimit(1)
            }
            if chip.showsCheck {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Glass.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct GlassBoardChipStyle: ButtonStyle {
    var selected: Bool
    var focused: Bool
    var reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(configuration.isPressed ? Glass.fillPressed : (selected ? Glass.fillRaised : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(focused ? 0.9 : (selected ? 0.45 : 0)), lineWidth: focused ? 2 : 1)
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? Motion.pressedScale : CGFloat(1))
            .animation(reduceMotion ? nil : .easeOut(duration: Motion.feedbackDuration), value: configuration.isPressed)
    }
}
