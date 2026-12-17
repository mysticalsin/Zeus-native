import AppKit
import SwiftUI
import ZeusCore

private final class LiveFallbackStripWindow: NSPanel, CaptureAlwaysExcludedPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// A small floating Live strip for the moments the notch cannot carry it: the notch is off, or its panel is open.
/// The microphone is never open without the badge and Stop in view, so this shows exactly what the notch strip shows
/// (same model, same actions) at the top center of the main screen, collapsed until the pointer enters.
@MainActor
final class LiveFallbackStrip {
    private let model: LiveStripModel
    private let baseActions: LiveStripActions
    private var window: LiveFallbackStripWindow?
    private var expanded = false
    private(set) var frontCount = 0
    private(set) var placeCount = 0
    private var topInset: CGFloat = 0
    private var screenObserver: NSObjectProtocol?

    static let collapsedHeight: CGFloat = LiveStripLayout.collapsedHeight + 12
    static let expandedHeight: CGFloat = LiveStripLayout.expandedHeight + 12

    init(model: LiveStripModel, actions: LiveStripActions) {
        self.model = model
        self.baseActions = actions
    }

    var isVisible: Bool { window?.isVisible == true }

    func setVisible(_ visible: Bool) {
        if visible {
            let window = window ?? makeWindow()
            // Fronted once per show. The hub asks on every poll, and re-raising a status-level window each time would keep
            // it above the open notch header.
            guard !window.isVisible else { return }
            place(window)
            window.orderFrontRegardless()
            frontCount += 1
            observeScreens()
        } else if let window, window.isVisible {
            expanded = false
            window.orderOut(nil)
            stopObservingScreens()
        }
    }

    /// How far below the top edge the strip hangs, so it clears an open notch panel instead of covering its header.
    func setTopInset(_ inset: CGFloat) {
        guard inset != topInset else { return }
        topInset = inset
        if let window, window.isVisible { place(window) }
    }

    private func observeScreens() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window, window.isVisible else { return }
                self.place(window)
            }
        }
    }

    private func stopObservingScreens() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }

    private func place(_ window: LiveFallbackStripWindow) {
        placeCount += 1
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        let height = expanded ? Self.expandedHeight : Self.collapsedHeight
        window.setFrame(LiveStripPlacement.frame(visibleFrame: frame, width: LiveStripLayout.width, height: height, topInset: topInset),
                        display: true)
    }

    private func hoverChanged(_ hovering: Bool) {
        guard let window, expanded != hovering else { return }
        expanded = hovering
        let height = hovering ? Self.expandedHeight : Self.collapsedHeight
        // The strip hangs from the top edge: growing keeps the top where it is.
        window.setFrame(CGRect(x: window.frame.minX, y: window.frame.maxY - height, width: window.frame.width, height: height), display: true)
    }

    private func makeWindow() -> LiveFallbackStripWindow {
        let panel = LiveFallbackStripWindow(
            contentRect: NSRect(x: 0, y: 0, width: LiveStripLayout.width, height: Self.collapsedHeight),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)

        var actions = baseActions
        actions.requestKeyboard = { [weak panel] in panel?.makeKey() }
        actions.hoverChanged = { [weak self] in self?.hoverChanged($0) }
        let host = NSHostingView(rootView: LiveStripView(model: model, actions: actions)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        host.sizingOptions = []
        panel.contentView = host
        window = panel
        return panel
    }
}

/// Where the hub puts the fallback strip. The real one is `LiveFallbackStrip`; a test supplies a recorder.
@MainActor
protocol LiveFallbackSurface: AnyObject {
    func setVisible(_ visible: Bool)
    /// Where the strip hangs below the top edge (below an open notch panel). A recorder may ignore it.
    func setTopInset(_ inset: CGFloat)
}

extension LiveFallbackSurface {
    func setTopInset(_ inset: CGFloat) {}
}

extension LiveFallbackStrip: LiveFallbackSurface {}
