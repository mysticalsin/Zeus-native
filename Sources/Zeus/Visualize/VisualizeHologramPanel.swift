import AppKit
import Observation
import SwiftUI
import ZeusCore

/// Whether the pointer is over the hologram panel. Polled (the panel never activates the app, so
/// SwiftUI hover is unreliable) and read by the chrome to show or hide the grab bar.
@MainActor
@Observable
final class VisualizeHologramPointerModel {
    private(set) var isPointerOverPanel = false

    func update(mouseLocation: CGPoint, panelFrame: CGRect) {
        let isOver = panelFrame.contains(mouseLocation)
        if isOver != isPointerOverPanel { isPointerOverPanel = isOver }
    }
}

/// Borderless, clear, shadowless, non-activating panel. It can become key so Esc and drags reach it,
/// but never main, and clicking it does not activate Zeus.
final class VisualizeHologramWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The hologram panel: about 55% of the pointer screen's width, centred under the notch, floating
/// clean over the desktop with no shadow. The person can move it (plain drag on empty space, the
/// grab bar, or Option-drag); the moved position is kept for the rest of the lesson and clamped so
/// at least 80 pt of it stays on a visible screen.
@MainActor
final class VisualizeHologramPanel: NSObject, NSWindowDelegate {
    enum EscapeOutcome: Equatable {
        case close
        case pauseVoice
    }

    static let minimumVisibleLength: Double = 80
    private static let escapeKeyCode: UInt16 = 53

    private(set) var window: VisualizeHologramWindow?
    let pointerHover = VisualizeHologramPointerModel()
    var onWindowClose: (() -> Void)?
    var onEscape: ((EscapeOutcome) -> Void)?

    private var suppressCloseCallback = false
    private var hoverPollTask: Task<Void, Never>?
    private var escapeMonitor: Any?
    private var lastVisibleInShare = true

    var isVisible: Bool { window?.isVisible ?? false }

    /// Esc closes the lesson only when the panel is key or the pointer is over it. Otherwise the press
    /// belongs to something else and only the voice is paused.
    static func escapeOutcome(panelIsKey: Bool, pointerIsOverPanel: Bool) -> EscapeOutcome {
        (panelIsKey || pointerIsOverPanel) ? .close : .pauseVoice
    }

    func show<Content: View>(@ViewBuilder content: () -> Content) {
        guard !TopBarStyle.isSnapshot else { return }
        if let existing = window {
            // The moved position is kept: only the content and visibility are refreshed.
            if existing.contentView == nil { existing.contentView = makeHostingView(content()) }
            applyScreenSharePolicy(visibleInShare: currentShareVisibility())
            existing.orderFrontRegardless()
            startHoverPolling()
            installEscapeMonitor()
            return
        }
        let created = VisualizeHologramWindow(
            contentRect: Self.defaultFrame(),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.animationBehavior = .none
        created.isFloatingPanel = true
        created.hidesOnDeactivate = false
        created.becomesKeyOnlyIfNeeded = false
        // One above `.floating`, below the notch layer.
        created.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        created.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        created.isReleasedWhenClosed = false
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.isMovable = true
        created.isMovableByWindowBackground = false
        created.delegate = self
        created.contentView = makeHostingView(content())

        let visible = currentShareVisibility()
        lastVisibleInShare = visible
        ZeusWindowSharing.apply(to: created, visibleInShare: visible, surface: .zeusStandard, force: true)
        created.orderFrontRegardless()
        window = created
        startHoverPolling()
        installEscapeMonitor()
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        lastVisibleInShare = visibleInShare
        guard let window else { return }
        ZeusWindowSharing.apply(to: window, visibleInShare: visibleInShare, surface: .zeusStandard)
    }

    func hide() {
        stopHoverPolling()
        removeEscapeMonitor()
        window?.orderOut(nil)
    }

    func close() {
        stopHoverPolling()
        removeEscapeMonitor()
        guard let existing = window else { return }
        suppressCloseCallback = true
        existing.delegate = nil
        existing.orderOut(nil)
        existing.contentView = nil
        existing.close()
        window = nil
        suppressCloseCallback = false
    }

    func windowWillClose(_ notification: Notification) {
        guard !suppressCloseCallback else { return }
        stopHoverPolling()
        removeEscapeMonitor()
        if let existing = window {
            existing.delegate = nil
            existing.contentView = nil
            window = nil
        }
        onWindowClose?()
    }

    // MARK: Moving

    /// Hands the drag to AppKit, which tracks it until the button is released, then pulls the panel
    /// back if less than 80 pt of it is left on a screen.
    func requestWindowMove(with event: NSEvent) {
        guard let window else { return }
        window.performDrag(with: event)
        keepReachable()
    }

    /// `visibleScreenFrames` is injectable for tests; the default is every screen's visible frame.
    func keepReachable(visibleScreenFrames: [CGRect]? = nil) {
        guard let window else { return }
        let screens = (visibleScreenFrames ?? NSScreen.screens.map(\.visibleFrame)).map(Self.layoutRect)
        let reachable = VisualizeHologramLayout.reachableFrame(
            Self.layoutRect(window.frame), visibleScreenFrames: screens, minimumVisibleLength: Self.minimumVisibleLength
        )
        let reachableFrame = CGRect(x: reachable.x, y: reachable.y, width: reachable.width, height: reachable.height)
        guard reachableFrame != window.frame else { return }
        window.setFrame(reachableFrame, display: true, animate: !Motion.reduced)
    }

    // MARK: Hover polling and Esc

    private func startHoverPolling() {
        guard hoverPollTask == nil else { return }
        hoverPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                if let self, let window = self.window {
                    self.pointerHover.update(mouseLocation: NSEvent.mouseLocation, panelFrame: window.frame)
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func stopHoverPolling() {
        hoverPollTask?.cancel()
        hoverPollTask = nil
        pointerHover.update(mouseLocation: .zero, panelFrame: .null)
    }

    /// A local monitor only: it needs no Input Monitoring permission. A press that belongs to another
    /// app never reaches it; the talk key and the menu stop the voice in that case.
    private func installEscapeMonitor() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == Self.escapeKeyCode, let self, let window = self.window, window.isVisible else { return event }
            let outcome = Self.escapeOutcome(panelIsKey: window.isKeyWindow, pointerIsOverPanel: self.pointerHover.isPointerOverPanel)
            // Another Zeus window has focus and the pointer is elsewhere: leave Esc to that window.
            guard outcome == .close else { return event }
            self.onEscape?(outcome)
            return nil
        }
    }

    private func removeEscapeMonitor() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    // MARK: Placement

    private func makeHostingView<Content: View>(_ content: Content) -> NSView {
        let hosting = NSHostingView(rootView: content)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        return hosting
    }

    private func currentShareVisibility() -> Bool {
        let store = SettingsStore.shared
        return ZeusWindowSharing.policy(
            showInScreenSharing: store.bool(ZeusScreenSharePolicy.showInSharingKey),
            meetingActive: MeetingState.active,
            teleprompterSessionHidden: false
        )
    }

    private static func layoutRect(_ rect: CGRect) -> VisualizeLayoutRect {
        VisualizeLayoutRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// The hardware notch's rectangle on `screen` (AppKit coordinates), or nil on a Mac without one.
    static func notchRect(on screen: NSScreen) -> VisualizeLayoutRect? {
        guard screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        let width = screen.frame.width - left.width - right.width
        guard width > 0 else { return nil }
        return VisualizeLayoutRect(
            x: screen.frame.minX + left.width,
            y: screen.frame.maxY - screen.safeAreaInsets.top,
            width: width,
            height: screen.safeAreaInsets.top
        )
    }

    static func defaultFrame() -> CGRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
        guard let screen else { return CGRect(x: 300, y: 200, width: 790, height: 490) }
        let frame = VisualizeHologramLayout.frame(screenFrame: layoutRect(screen.frame), notchRect: notchRect(on: screen))
        return CGRect(x: frame.x.rounded(), y: frame.y.rounded(), width: frame.width.rounded(), height: frame.height.rounded())
    }
}
