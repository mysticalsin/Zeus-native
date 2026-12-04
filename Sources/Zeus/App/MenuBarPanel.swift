import AppKit
import SwiftUI

/// Borderless, non-activating panel under the menu-bar icon. Closes on any click outside it.
@MainActor
final class MenuBarPanel: NSPanel {
    private var outsideClickMonitor: Any?
    private var localClickMonitor: Any?
    private let measureContentSize: () -> NSSize

    init<Content: View>(rootView: Content) {
        let hosting = FirstMouseHostingView(rootView: rootView.frame(width: Theme.panelWidth))
        measureContentSize = {
            hosting.layoutSubtreeIfNeeded()
            let fit = hosting.fittingSize
            return NSSize(width: Theme.panelWidth, height: max(44, fit.height))
        }
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Theme.panelWidth, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        contentView = hosting
        setAccessibilityLabel("Zeus")
        setAccessibilityRole(.popover)
    }

    override var canBecomeKey: Bool { true }

    /// Escape closes the panel, like a menu or popover.
    override func cancelOperation(_ sender: Any?) { close() }

    func show(below statusItemFrame: NSRect) {
        removeClickMonitors()
        setContentSize(measureContentSize())
        let screen = NSScreen.screens.first { $0.frame.contains(statusItemFrame.origin) } ?? NSScreen.main
        var x = statusItemFrame.midX - frame.width / 2
        var y = statusItemFrame.minY - frame.height - 6
        if let visible = screen?.visibleFrame {
            x = min(max(x, visible.minX + 8), visible.maxX - frame.width - 8)
            y = max(y, visible.minY + 8)
        }
        setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        makeKeyAndOrderFront(nil)

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let loc = NSEvent.mouseLocation
            if statusItemFrame.contains(loc) { return }
            MainActor.assumeIsolated { self?.close() }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let loc = NSEvent.mouseLocation
            if statusItemFrame.contains(loc) { return event }
            let insidePanel = MainActor.assumeIsolated { self?.frame.contains(loc) ?? false }
            if !insidePanel {
                Task { @MainActor [weak self] in self?.close() }
            }
            return event
        }
    }

    private func removeClickMonitors() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        if let monitor = localClickMonitor {
            NSEvent.removeMonitor(monitor)
            localClickMonitor = nil
        }
    }

    override func close() {
        removeClickMonitors()
        super.close()
    }
}
