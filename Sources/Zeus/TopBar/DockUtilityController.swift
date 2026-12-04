import AppKit
import ApplicationServices
import Observation
import SwiftUI
import ZeusCore

/// Opt-in Dock window preview strip and Dock icon click/scroll actions.
///
/// Both switches (`dock.preview`, `dock.clickActions`) launch off. While off, zero monitors or panels exist.
@MainActor
@Observable
final class DockUtilityController {
    static let shared = DockUtilityController()

    private(set) var hoveredAppName: String = ""
    private(set) var hoveredAppPID: pid_t = 0
    private(set) var hoveredWindows: [DockUtilityPolicy.WindowSummary] = []

    @ObservationIgnored private var windowElements: [String: AXUIElement] = [:]
    @ObservationIgnored private var hoverMonitor: Any?
    @ObservationIgnored private var localHoverMonitor: Any?
    @ObservationIgnored private var clickMonitor: Any?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var host: FirstMouseHostingView<DockPreviewStripView>?
    @ObservationIgnored private var lastProbeAt: TimeInterval = 0
    @ObservationIgnored private var lastScrollPID: pid_t = 0
    @ObservationIgnored private var lastScrollAt: TimeInterval = 0

    var previewEnabled: Bool { SettingsStore.shared.bool(DockUtilityPolicy.previewSettingID) }
    var clickActionsEnabled: Bool { SettingsStore.shared.bool(DockUtilityPolicy.clickActionsSettingID) }

    private static let accessibilityKey = "utilities.dock"

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        guard previewEnabled || clickActionsEnabled else {
            stop()
            return
        }
        guard AccessibilityGate.trusted else {
            stopMonitorsOnly()
            AccessibilityGate.whenTrusted(key: Self.accessibilityKey) { [weak self] in
                self?.sync()
            }
            return
        }
        installMonitors()
    }

    func stop() {
        stopMonitorsOnly()
        AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
    }

    private func stopMonitorsOnly() {
        if let hoverMonitor { NSEvent.removeMonitor(hoverMonitor) }
        if let localHoverMonitor { NSEvent.removeMonitor(localHoverMonitor) }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        hoverMonitor = nil
        localHoverMonitor = nil
        clickMonitor = nil
        hidePreview()
    }

    func activateWindow(id: String) {
        let pid = hoveredAppPID
        let element = windowElements[id]
        hidePreview()
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.activate(options: [])
        }
        if let element {
            _ = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
    }

    private func installMonitors() {
        if previewEnabled {
            if hoverMonitor == nil {
                hoverMonitor = Self.installHoverMonitor { [weak self] point in
                    self?.handlePointerMove(at: point)
                }
            }
            if localHoverMonitor == nil {
                localHoverMonitor = Self.installLocalHoverMonitor { [weak self] point in
                    self?.handlePointerMove(at: point)
                }
            }
        } else {
            if let hoverMonitor { NSEvent.removeMonitor(hoverMonitor) }
            if let localHoverMonitor { NSEvent.removeMonitor(localHoverMonitor) }
            self.hoverMonitor = nil
            self.localHoverMonitor = nil
            hidePreview()
        }

        if clickActionsEnabled, clickMonitor == nil {
            clickMonitor = Self.installClickMonitor { [weak self] point, isMiddle, isLeft, scrollY in
                self?.handleDockClick(at: point, isMiddle: isMiddle, isLeft: isLeft, scrollY: scrollY)
            }
        } else if !clickActionsEnabled, let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
    }

    private func handlePointerMove(at screenPoint: NSPoint) {
        guard previewEnabled, AccessibilityGate.trusted else {
            hidePreview()
            return
        }
        if let panel, panel.isVisible, panel.frame.insetBy(dx: -24, dy: -24).contains(screenPoint) {
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastProbeAt >= 0.12 else { return }
        lastProbeAt = now

        guard let target = dockAppUnder(screenPoint: screenPoint) else {
            hidePreview()
            return
        }
        let windows = readWindows(of: target.pid)
        guard !windows.isEmpty else {
            hidePreview()
            return
        }
        hoveredAppName = target.name
        hoveredAppPID = target.pid
        hoveredWindows = windows.map(\.summary)
        windowElements = Dictionary(uniqueKeysWithValues: windows.map { ($0.summary.id, $0.element) })
        showPreview(near: screenPoint)
    }

    private func handleDockClick(at screenPoint: NSPoint, isMiddle: Bool, isLeft: Bool, scrollY: Double) {
        guard clickActionsEnabled, AccessibilityGate.trusted else { return }
        guard let target = dockAppUnder(screenPoint: screenPoint),
              let app = NSRunningApplication(processIdentifier: target.pid) else { return }
        if !isMiddle && !isLeft {
            let now = ProcessInfo.processInfo.systemUptime
            if target.pid == lastScrollPID, now - lastScrollAt < 0.35 { return }
            lastScrollPID = target.pid
            lastScrollAt = now
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid
        let action = DockUtilityPolicy.actionForDockInteraction(
            enabled: clickActionsEnabled,
            isMiddleClick: isMiddle,
            scrollDeltaY: isLeft ? 0 : scrollY,
            isAppRunning: !app.isTerminated,
            isFrontmost: front
        )
        switch action {
        case .none:
            break
        case .quitApp:
            if let bundle = app.bundleIdentifier, !QuitAllPolicy.alwaysProtected.contains(bundle),
               bundle != Bundle.main.bundleIdentifier {
                _ = app.terminate()
            }
        case .hideOrActivate:
            if app.isHidden {
                app.unhide()
                app.activate(options: [])
            } else if front {
                app.hide()
            } else {
                app.activate(options: [])
            }
        case .minimizeAll:
            for item in readWindows(of: target.pid) {
                _ = AXUIElementSetAttributeValue(item.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            }
        }
    }

    private func dockAppUnder(screenPoint: NSPoint) -> (pid: pid_t, name: String)? {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        let axX = Float(screenPoint.x)
        let axY = Float(primaryHeight - screenPoint.y)
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, axX, axY, &element) == .success, let element else { return nil }
        var ownerPID: pid_t = 0
        AXUIElementGetPid(element, &ownerPID)
        guard let dockApp = NSRunningApplication(processIdentifier: ownerPID),
              dockApp.bundleIdentifier == "com.apple.dock" else { return nil }
        var rawURL: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXURL" as CFString, &rawURL) == .success,
              let url = rawURL as? URL,
              let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return nil }
        guard let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
            return nil
        }
        return (running.processIdentifier, running.localizedName ?? bundleID)
    }

    private func readWindows(of pid: pid_t) -> [(summary: DockUtilityPolicy.WindowSummary, element: AXUIElement)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var rawWindows: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &rawWindows) == .success,
              let list = rawWindows as? [AXUIElement] else { return [] }
        var out: [(DockUtilityPolicy.WindowSummary, AXUIElement)] = []
        for (index, win) in list.prefix(8).enumerated() {
            var rawTitle: CFTypeRef?
            let title = (AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &rawTitle) == .success
                ? rawTitle as? String : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var rawMin: CFTypeRef?
            let minimized = (AXUIElementCopyAttributeValue(win, kAXMinimizedAttribute as CFString, &rawMin) == .success
                ? (rawMin as? Bool) : nil) ?? false
            let label = title.isEmpty ? "Window \(index + 1)" : title
            let summary = DockUtilityPolicy.WindowSummary(id: "\(pid):\(index)", title: label, isMinimized: minimized)
            out.append((summary, win))
        }
        return out
    }

    private func showPreview(near screenPoint: NSPoint) {
        let screen = NSScreen.screens.first { $0.frame.contains(screenPoint) } ?? NSScreen.main
        guard let screen else { return }
        let width = min(520.0, max(200.0, Double(hoveredWindows.count) * 164.0 + 16.0))
        let height = 96.0
        let screenFrame = DisplayDesk.Frame(
            x: Double(screen.frame.origin.x),
            y: Double(screen.frame.origin.y),
            width: Double(screen.frame.size.width),
            height: Double(screen.frame.size.height)
        )
        let edge: DockUtilityPolicy.DockEdge
        if screenPoint.x - screen.frame.minX < 96 {
            edge = .left
        } else if screen.frame.maxX - screenPoint.x < 96 {
            edge = .right
        } else {
            edge = .bottom
        }
        let origin = DockUtilityPolicy.previewOrigin(
            anchorX: Double(screenPoint.x),
            anchorY: Double(screenPoint.y),
            panelWidth: width,
            panelHeight: height,
            screenFrame: screenFrame,
            edge: edge
        )
        let rect = NSRect(x: origin.x, y: origin.y, width: width, height: height)
        let target = panel ?? makePanel(frame: rect)
        panel = target
        target.setFrame(rect, display: false)
        if host == nil {
            let hosting = FirstMouseHostingView(rootView: DockPreviewStripView(controller: self))
            host = hosting
            target.contentView = hosting
        }
        ZeusWindowSharing.apply(to: target, visibleInShare: false, surface: .zeusStandard)
        target.orderFrontRegardless()
    }

    private func hidePreview() {
        panel?.orderOut(nil)
        hoveredWindows = []
        windowElements.removeAll()
    }

    private func makePanel(frame: NSRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        return panel
    }

    private nonisolated static func installHoverMonitor(onMove: @escaping @MainActor @Sendable (NSPoint) -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
            let point = NSEvent.mouseLocation
            Task { @MainActor in onMove(point) }
        }
    }

    private nonisolated static func installLocalHoverMonitor(onMove: @escaping @MainActor @Sendable (NSPoint) -> Void) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
            let point = NSEvent.mouseLocation
            Task { @MainActor in onMove(point) }
            return event
        }
    }

    private nonisolated static func installClickMonitor(
        onInteract: @escaping @MainActor @Sendable (NSPoint, Bool, Bool, Double) -> Void
    ) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .otherMouseDown, .scrollWheel]) { event in
            if event.type == .scrollWheel, !event.momentumPhase.isEmpty { return }
            let point = NSEvent.mouseLocation
            let isLeft = event.type == .leftMouseDown
            let isMiddle = event.type == .otherMouseDown && event.buttonNumber == 2
            let scrollY = event.type == .scrollWheel ? Double(event.scrollingDeltaY) : 0
            guard isLeft || isMiddle || abs(scrollY) > 0.5 else { return }
            Task { @MainActor in onInteract(point, isMiddle, isLeft, scrollY) }
        }
    }
}

private struct DockPreviewStripView: View {
    let controller: DockUtilityController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(controller.hoveredAppName)
                .font(TopBarStyle.label(10.5, .bold))
                .foregroundStyle(Theme.cloudSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(controller.hoveredWindows) { win in
                        Button {
                            controller.activateWindow(id: win.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 4) {
                                    Image(systemName: win.isMinimized ? "minus.square" : "macwindow")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                    Text(win.title)
                                        .font(TopBarStyle.label(11, .semibold))
                                        .foregroundStyle(Theme.cloudPrimary)
                                        .lineLimit(1)
                                }
                                Text(win.isMinimized ? "Minimized" : "Open")
                                    .font(TopBarStyle.label(9.5))
                                    .foregroundStyle(Theme.cloudQuiet)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(width: 152, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }
}
