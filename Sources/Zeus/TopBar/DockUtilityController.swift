import AppKit
import ApplicationServices
import CoreGraphics
import Observation
import ScreenCaptureKit
import SwiftUI
import ZeusCore

/// Opt-in Dock window preview strip (with cross-Space discovery, live thumbnails when Screen Recording
/// is already granted, and inline switch/close/move/snap buttons) and configurable Dock icon click actions
/// (Hide, Minimize, or Cycle windows on active-app click, middle-click quit, scroll actions).
///
/// Switches (`dock.preview`, `dock.clickActions`) launch off. Zero monitors or panels exist while off.
@MainActor
@Observable
final class DockUtilityController {
    static let shared = DockUtilityController()

    private(set) var hoveredAppName: String = ""
    private(set) var hoveredAppPID: pid_t = 0
    private(set) var hoveredWindows: [DockUtilityPolicy.WindowSummary] = []
    private(set) var thumbnails: [UInt32: NSImage] = [:]

    @ObservationIgnored private var windowElements: [String: AXUIElement] = [:]
    @ObservationIgnored private var cycleIndexByPID: [pid_t: Int] = [:]
    @ObservationIgnored private var hoverMonitor: Any?
    @ObservationIgnored private var localHoverMonitor: Any?
    @ObservationIgnored private var clickMonitor: Any?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var host: FirstMouseHostingView<DockPreviewStripView>?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailsAttemptedPID: pid_t = 0
    @ObservationIgnored private var lastProbeAt: TimeInterval = 0
    @ObservationIgnored private var lastScrollPID: pid_t = 0
    @ObservationIgnored private var lastScrollAt: TimeInterval = 0

    var previewEnabled: Bool { SettingsStore.shared.bool(DockUtilityPolicy.previewSettingID) }
    var clickActionsEnabled: Bool { SettingsStore.shared.bool(DockUtilityPolicy.clickActionsSettingID) }
    var clickMode: DockUtilityPolicy.ClickMode {
        DockUtilityPolicy.ClickMode(rawValue: SettingsStore.shared.string(DockUtilityPolicy.clickModeSettingID)) ?? .hide
    }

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

    func canMutateWindow(id: String) -> Bool {
        windowElements[id] != nil
    }

    func activateWindow(id: String) {
        let pid = hoveredAppPID
        let element = windowElements[id]
        hidePreview()
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.unhide()
            app.activate(options: [])
        }
        if let element {
            _ = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
    }

    func closeWindow(id: String) {
        guard let element = windowElements[id] else { return }
        var rawClose: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &rawClose) == .success,
           let rawClose, CFGetTypeID(rawClose) == AXUIElementGetTypeID() {
            let button = rawClose as! AXUIElement // swiftlint:disable:this force_cast
            _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
        hoveredWindows.removeAll { $0.id == id }
        windowElements.removeValue(forKey: id)
        if hoveredWindows.isEmpty { hidePreview() }
    }

    func snapWindow(id: String, zone: WindowSnapZone) {
        guard let element = windowElements[id] else { return }
        let pid = hoveredAppPID
        hidePreview()
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.unhide()
            app.activate(options: [])
        }
        _ = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        _ = MenuBarSnapWindow.snap(zone: zone, element: element, pid: pid)
    }

    func moveWindowNextDisplay(id: String) {
        guard let element = windowElements[id] else { return }
        let pid = hoveredAppPID
        hidePreview()
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.unhide()
            app.activate(options: [])
        }
        _ = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        _ = MenuBarSnapWindow.moveToDisplay(delta: 1, element: element, pid: pid)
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
        let windows = readWindowsAcrossSpaces(of: target.pid)
        guard !windows.isEmpty else {
            hidePreview()
            return
        }
        let changedApp = hoveredAppPID != target.pid
        if changedApp {
            thumbnailTask?.cancel()
            thumbnailTask = nil
            if !thumbnails.isEmpty { thumbnails = [:] }
        }
        hoveredAppName = target.name
        hoveredAppPID = target.pid
        hoveredWindows = windows.map(\.summary)
        windowElements = Dictionary(
            windows.compactMap { item in item.element.map { (item.summary.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        showPreview(near: screenPoint)
        if CGPreflightScreenCaptureAccess(), changedApp || thumbnailsAttemptedPID != target.pid {
            thumbnailsAttemptedPID = target.pid
            capturePreviewThumbnails(for: hoveredWindows, pid: target.pid)
        }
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
            isFrontmost: front,
            clickMode: clickMode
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
            for item in readAXWindows(of: target.pid) {
                _ = AXUIElementSetAttributeValue(item.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            }
        case .cycleWindows:
            // Sort stably by cgWindowID so raising a window doesn't reshuffle index 0 and oscillate between 2 windows.
            let windows = readAXWindows(of: target.pid).sorted { lhs, rhs in
                let leftID = lhs.summary.cgWindowID ?? UInt32.max
                let rightID = rhs.summary.cgWindowID ?? UInt32.max
                if leftID != rightID { return leftID < rightID }
                return lhs.summary.id < rhs.summary.id
            }
            guard windows.count > 1 else { break }
            let current = cycleIndexByPID[target.pid] ?? 0
            let next = ZeusRustWindows.dockCycleNext(count: windows.count, current: current)
            cycleIndexByPID[target.pid] = next
            let chosen = windows[next].element
            _ = AXUIElementSetAttributeValue(chosen, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = AXUIElementPerformAction(chosen, kAXRaiseAction as CFString)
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

    private func readAXWindows(of pid: pid_t) -> [(summary: DockUtilityPolicy.WindowSummary, element: AXUIElement)] {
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
            let wid = MenuBarSnapWindow.cgWindowID(of: win)
            let label = title.isEmpty ? "Window \(index + 1)" : title
            let summary = DockUtilityPolicy.WindowSummary(
                id: wid.map { "\(pid):wid:\($0)" } ?? "\(pid):\(index)",
                title: label,
                isMinimized: minimized,
                cgWindowID: wid,
                spaceLabel: minimized ? "Minimized" : "Current Space"
            )
            out.append((summary, win))
        }
        return out
    }

    /// Merges current-Space AX windows with other-Space standard windows reported by `CGWindowListCopyWindowInfo`.
    private func readWindowsAcrossSpaces(of pid: pid_t) -> [(summary: DockUtilityPolicy.WindowSummary, element: AXUIElement?)] {
        let axList = readAXWindows(of: pid)
        var merged: [(DockUtilityPolicy.WindowSummary, AXUIElement?)] = axList.map { ($0.summary, $0.element) }
        var seenWIDs = Set(axList.compactMap { $0.summary.cgWindowID })

        if let rawList = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in rawList where merged.count < 8 {
                guard (info[kCGWindowLayer as String] as? Int ?? -1) == 0,
                      let owner = info[kCGWindowOwnerPID as String] as? pid_t,
                      owner == pid,
                      let wid = info[kCGWindowNumber as String] as? CGWindowID,
                      !seenWIDs.contains(wid),
                      let bounds = info[kCGWindowBounds as String] as? [String: Any],
                      let w = bounds["Width"] as? Double, let h = bounds["Height"] as? Double,
                      w >= 80, h >= 60 else { continue }
                seenWIDs.insert(wid)
                let title = ((info[kCGWindowName as String] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let summary = DockUtilityPolicy.WindowSummary(
                    id: "\(pid):wid:\(wid)",
                    title: title.isEmpty ? "Window on another Space" : title,
                    isMinimized: false,
                    cgWindowID: wid,
                    spaceLabel: "Other Space"
                )
                merged.append((summary, nil))
            }
        }
        return merged
    }

    private func capturePreviewThumbnails(for summaries: [DockUtilityPolicy.WindowSummary], pid: pid_t) {
        thumbnailTask?.cancel()
        // Only capture live previews when Screen Recording is already granted; never prompt on Dock hover.
        guard CGPreflightScreenCaptureAccess() else {
            thumbnails = [:]
            return
        }
        let targetIDs = Set(summaries.compactMap(\.cgWindowID))
        guard !targetIDs.isEmpty else { return }
        thumbnailTask = Task { @MainActor [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                guard let self, !Task.isCancelled, self.hoveredAppPID == pid else { return }
                for win in content.windows where targetIDs.contains(win.windowID) {
                    if Task.isCancelled || self.hoveredAppPID != pid { return }
                    let filter = SCContentFilter(desktopIndependentWindow: win)
                    let config = SCStreamConfiguration()
                    config.width = 220
                    config.height = 136
                    config.showsCursor = false
                    if let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                        guard !Task.isCancelled, self.hoveredAppPID == pid else { return }
                        self.thumbnails[win.windowID] = NSImage(cgImage: cgImage, size: NSSize(width: 110, height: 68))
                    }
                }
            } catch {
                // Keep icon fallback silently.
            }
        }
    }

    private func showPreview(near screenPoint: NSPoint) {
        let screen = NSScreen.screens.first { $0.frame.contains(screenPoint) } ?? NSScreen.main
        guard let screen else { return }
        let width = min(640.0, max(220.0, Double(hoveredWindows.count) * 184.0 + 18.0))
        let height = CGPreflightScreenCaptureAccess() ? 168.0 : 122.0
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
        guard let placed = DockUtilityPolicy.previewFrame(
            anchorX: Double(screenPoint.x),
            anchorY: Double(screenPoint.y),
            panelWidth: width,
            panelHeight: height,
            screenFrame: screenFrame,
            edge: edge
        ) else { return }
        let rect = NSRect(x: placed.x, y: placed.y, width: placed.width, height: placed.height)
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
        thumbnailTask?.cancel()
        thumbnailTask = nil
        panel?.orderOut(nil)
        hoveredAppPID = 0
        thumbnailsAttemptedPID = 0
        hoveredWindows = []
        thumbnails = [:]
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
                        VStack(alignment: .leading, spacing: 5) {
                            Button {
                                controller.activateWindow(id: win.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    if let wid = win.cgWindowID, let thumb = controller.thumbnails[wid] {
                                        Image(nsImage: thumb)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 152, height: 68)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    HStack(spacing: 4) {
                                        Image(systemName: win.isMinimized ? "minus.square" : "macwindow")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Theme.accent)
                                        Text(win.title)
                                            .font(TopBarStyle.label(11, .semibold))
                                            .foregroundStyle(Theme.cloudPrimary)
                                            .lineLimit(1)
                                    }
                                    Text(win.spaceLabel ?? (win.isMinimized ? "Minimized" : "Open"))
                                        .font(TopBarStyle.label(9.5))
                                        .foregroundStyle(Theme.cloudQuiet)
                                }
                            }
                            .buttonStyle(.plain)

                            if controller.canMutateWindow(id: win.id) {
                                HStack(spacing: 5) {
                                    miniAction("rectangle.lefthalf.filled", label: "Snap left") {
                                        controller.snapWindow(id: win.id, zone: .leftHalf)
                                    }
                                    miniAction("rectangle.righthalf.filled", label: "Snap right") {
                                        controller.snapWindow(id: win.id, zone: .rightHalf)
                                    }
                                    miniAction("arrow.up.left.and.arrow.down.right", label: "Fill screen") {
                                        controller.snapWindow(id: win.id, zone: .fill)
                                    }
                                    miniAction("display.2", label: "Move to next display") {
                                        controller.moveWindowNextDisplay(id: win.id)
                                    }
                                    Spacer(minLength: 0)
                                    miniAction("xmark", label: "Close window") {
                                        controller.closeWindow(id: win.id)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(width: 172, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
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

    private func miniAction(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.cloudSecondary)
                .frame(width: 20, height: 18)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
