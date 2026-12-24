import AppKit
import ApplicationServices
import CoreGraphics
import Observation
import os
import ScreenCaptureKit
import SwiftUI
import ZeusCore

/// Opt-in Dock window preview strip (with cross-Space discovery, live thumbnails when Screen Recording
/// is already granted, and inline switch/close/move/snap buttons) and configurable Dock icon click actions
/// (Hide, Minimize, or Cycle windows on active-app click, middle-click quit, scroll actions) backed by an
/// active `CGEventTap` with 6 pt drag-slop so clicks never fight macOS Dock on mouse-up or misfire on drag.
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
    @ObservationIgnored private let clickTapState = DockClickTapState()
    @ObservationIgnored private var clickTapRunner: DockClickTapRunner?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var host: FirstMouseHostingView<DockPreviewStripView>?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private var hoverProbeTask: Task<Void, Never>?
    @ObservationIgnored private var hoverProbeGeneration: UInt64 = 0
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
        hoverMonitor = nil
        localHoverMonitor = nil
        hoverProbeGeneration &+= 1
        hoverProbeTask?.cancel()
        hoverProbeTask = nil
        clickTapRunner?.stop()
        clickTapRunner = nil
        hidePreview()
    }

    func canMutateWindow(id: String) -> Bool {
        if windowElements[id] != nil { return true }
        return hoveredWindows.first(where: { $0.id == id })?.cgWindowID != nil
    }

    func activateWindow(id: String) {
        let pid = hoveredAppPID
        let element = windowElements[id]
        let targetWID = hoveredWindows.first(where: { $0.id == id })?.cgWindowID
        hidePreview()
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.unhide()
            app.activate(options: [])
        }
        if let element {
            _ = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        } else if let targetWID {
            // Other-Space window: wait briefly for Space transition, then resolve AX element by CGWindowID and raise it.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(220))
                guard let self, let resolved = self.resolveAXWindow(pid: pid, cgWindowID: targetWID) else { return }
                _ = AXUIElementSetAttributeValue(resolved, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                _ = AXUIElementPerformAction(resolved, kAXRaiseAction as CFString)
            }
        }
    }

    func closeWindow(id: String) {
        let pid = hoveredAppPID
        let targetWID = hoveredWindows.first(where: { $0.id == id })?.cgWindowID
        if let element = windowElements[id] {
            Self.pressCloseButton(on: element)
            hoveredWindows.removeAll { $0.id == id }
            windowElements.removeValue(forKey: id)
            if hoveredWindows.isEmpty { hidePreview() }
            return
        }
        guard let targetWID else { return }
        hidePreview()
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard let self, let resolved = self.resolveAXWindow(pid: pid, cgWindowID: targetWID) else { return }
            Self.pressCloseButton(on: resolved)
        }
    }

    func snapWindow(id: String, zone: WindowSnapZone) {
        let pid = hoveredAppPID
        let element = windowElements[id]
        let targetWID = hoveredWindows.first(where: { $0.id == id })?.cgWindowID
        hidePreview()
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.unhide()
            app.activate(options: [])
        }
        if let element {
            _ = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = MenuBarSnapWindow.snap(zone: zone, element: element, pid: pid)
        } else if let targetWID {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(220))
                guard let self, let resolved = self.resolveAXWindow(pid: pid, cgWindowID: targetWID) else { return }
                _ = AXUIElementSetAttributeValue(resolved, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                _ = MenuBarSnapWindow.snap(zone: zone, element: resolved, pid: pid)
            }
        }
    }

    func moveWindowNextDisplay(id: String) {
        let pid = hoveredAppPID
        let element = windowElements[id]
        let targetWID = hoveredWindows.first(where: { $0.id == id })?.cgWindowID
        hidePreview()
        if let app = NSRunningApplication(processIdentifier: pid) {
            app.unhide()
            app.activate(options: [])
        }
        if let element {
            _ = AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = MenuBarSnapWindow.moveToDisplay(delta: 1, element: element, pid: pid)
        } else if let targetWID {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(220))
                guard let self, let resolved = self.resolveAXWindow(pid: pid, cgWindowID: targetWID) else { return }
                _ = AXUIElementSetAttributeValue(resolved, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                _ = MenuBarSnapWindow.moveToDisplay(delta: 1, element: resolved, pid: pid)
            }
        }
    }

    private static func pressCloseButton(on element: AXUIElement) {
        var rawClose: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXCloseButtonAttribute as CFString, &rawClose) == .success,
           let rawClose, CFGetTypeID(rawClose) == AXUIElementGetTypeID() {
            let button = rawClose as! AXUIElement // swiftlint:disable:this force_cast
            _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
    }

    private func resolveAXWindow(pid: pid_t, cgWindowID: CGWindowID) -> AXUIElement? {
        for item in Self.readAXWindowsOffMain(of: pid) {
            if item.summary.cgWindowID == cgWindowID {
                return item.element.raw
            }
        }
        return nil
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

        clickTapState.update(enabled: clickActionsEnabled, clickMode: clickMode)
        if clickActionsEnabled {
            if clickTapRunner == nil {
                let runner = DockClickTapRunner(state: clickTapState) { [weak self] pid, isMiddle, isLeft, scrollY in
                    Task { @MainActor in
                        self?.executeDockAction(pid: pid, isMiddle: isMiddle, isLeft: isLeft, scrollY: scrollY)
                    }
                }
                clickTapRunner = runner
                runner.start()
            }
        } else if let existing = clickTapRunner {
            existing.stop()
            clickTapRunner = nil
        }
    }

    private static func isNearAnyDockEdge(_ point: NSPoint) -> Bool {
        let margin: CGFloat = 132
        for screen in NSScreen.screens {
            let f = screen.frame
            guard point.x >= f.minX - 8 && point.x <= f.maxX + 8
                && point.y >= f.minY - 8 && point.y <= f.maxY + 8 else { continue }
            if point.y - f.minY <= margin || point.x - f.minX <= margin || f.maxX - point.x <= margin {
                return true
            }
        }
        return false
    }

    private func handlePointerMove(at screenPoint: NSPoint) {
        guard previewEnabled, AccessibilityGate.trusted else {
            hidePreview()
            return
        }
        if let panel, panel.isVisible, panel.frame.insetBy(dx: -24, dy: -24).contains(screenPoint) {
            return
        }
        guard Self.isNearAnyDockEdge(screenPoint) else {
            hidePreview()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastProbeAt >= 0.12 else { return }
        lastProbeAt = now

        guard let primaryHeight = NSScreen.screens.first?.frame.height else {
            hidePreview()
            return
        }
        let axPoint = CGPoint(x: screenPoint.x, y: primaryHeight - screenPoint.y)
        hoverProbeGeneration &+= 1
        let gen = hoverProbeGeneration
        hoverProbeTask?.cancel()
        hoverProbeTask = Task { @MainActor [weak self] in
            let probe = await Task.detached(priority: .userInitiated) {
                () -> (target: (pid: pid_t, name: String), windows: [(summary: DockUtilityPolicy.WindowSummary, element: SendableAXElement?)])? in
                guard let target = Self.dockAppAtAX(axPoint) else { return nil }
                let windows = Self.readWindowsAcrossSpacesOffMain(of: target.pid)
                return (target, windows)
            }.value
            guard !Task.isCancelled, let self, self.hoverProbeGeneration == gen else { return }
            guard let probe, !probe.windows.isEmpty else {
                self.hidePreview()
                return
            }
            let target = probe.target
            let windows = probe.windows
            let changedApp = self.hoveredAppPID != target.pid
            if changedApp {
                self.thumbnailTask?.cancel()
                self.thumbnailTask = nil
                if !self.thumbnails.isEmpty { self.thumbnails = [:] }
            }
            self.hoveredAppName = target.name
            self.hoveredAppPID = target.pid
            self.hoveredWindows = windows.map(\.summary)
            self.windowElements = Dictionary(
                windows.compactMap { item in item.element.map { (item.summary.id, $0.raw) } },
                uniquingKeysWith: { first, _ in first }
            )
            self.showPreview(near: screenPoint)
            if CGPreflightScreenCaptureAccess(), changedApp || self.thumbnailsAttemptedPID != target.pid {
                self.thumbnailsAttemptedPID = target.pid
                self.capturePreviewThumbnails(for: self.hoveredWindows, pid: target.pid)
            }
        }
    }

    private func executeDockAction(pid: pid_t, isMiddle: Bool, isLeft: Bool, scrollY: Double) {
        guard clickActionsEnabled, AccessibilityGate.trusted,
              let app = NSRunningApplication(processIdentifier: pid) else { return }
        if !isMiddle && !isLeft {
            let now = ProcessInfo.processInfo.systemUptime
            if pid == lastScrollPID, now - lastScrollAt < 0.35 { return }
            lastScrollPID = pid
            lastScrollAt = now
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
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
            for item in Self.readAXWindowsOffMain(of: pid) {
                _ = AXUIElementSetAttributeValue(item.element.raw, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            }
        case .cycleWindows:
            // Sort stably by cgWindowID so raising a window doesn't reshuffle index 0 and oscillate between 2 windows.
            let windows = Self.readAXWindowsOffMain(of: pid).sorted { lhs, rhs in
                let leftID = lhs.summary.cgWindowID ?? UInt32.max
                let rightID = rhs.summary.cgWindowID ?? UInt32.max
                if leftID != rightID { return leftID < rightID }
                return lhs.summary.id < rhs.summary.id
            }
            guard windows.count > 1 else { break }
            let current = cycleIndexByPID[pid] ?? 0
            let next = ZeusRustWindows.dockCycleNext(count: windows.count, current: current)
            cycleIndexByPID[pid] = next
            let chosen = windows[next].element.raw
            _ = AXUIElementSetAttributeValue(chosen, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = AXUIElementPerformAction(chosen, kAXRaiseAction as CFString)
        }
    }

    nonisolated static func dockAppAtAX(_ axPoint: CGPoint) -> (pid: pid_t, name: String)? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.06)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(axPoint.x), Float(axPoint.y), &element) == .success,
              let element else { return nil }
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

    private struct SendableAXElement: @unchecked Sendable {
        let raw: AXUIElement
    }

    private nonisolated static func readAXWindowsOffMain(of pid: pid_t) -> [(summary: DockUtilityPolicy.WindowSummary, element: SendableAXElement)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var rawWindows: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &rawWindows) == .success,
              let list = rawWindows as? [AXUIElement] else { return [] }
        var out: [(DockUtilityPolicy.WindowSummary, SendableAXElement)] = []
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
            out.append((summary, SendableAXElement(raw: win)))
        }
        return out
    }

    /// Merges current-Space AX windows with other-Space standard windows reported by `CGWindowListCopyWindowInfo`.
    private nonisolated static func readWindowsAcrossSpacesOffMain(of pid: pid_t) -> [(summary: DockUtilityPolicy.WindowSummary, element: SendableAXElement?)] {
        let axList = readAXWindowsOffMain(of: pid)
        var merged: [(DockUtilityPolicy.WindowSummary, SendableAXElement?)] = axList.map { ($0.summary, $0.element) }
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
        let width = min(720.0, max(252.0, Double(hoveredWindows.count) * 210.0 + 18.0))
        let height = CGPreflightScreenCaptureAccess() ? 174.0 : 128.0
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
        hoverProbeGeneration &+= 1
        hoverProbeTask?.cancel()
        hoverProbeTask = nil
        guard hoveredAppPID != 0 || !hoveredWindows.isEmpty || panel?.isVisible == true || thumbnailTask != nil else {
            return
        }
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
        ZeusWindowSharing.applyCurrent(to: panel)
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
            MainActor.assumeIsolated { onMove(point) }
        }
    }

    private nonisolated static func installLocalHoverMonitor(onMove: @escaping @MainActor @Sendable (NSPoint) -> Void) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
            let point = NSEvent.mouseLocation
            MainActor.assumeIsolated { onMove(point) }
            return event
        }
    }
}

private final class DockClickTapState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    struct PendingClick {
        var pid: pid_t
        var downLocation: CGPoint
        var flags: CGEventFlags
    }

    struct Storage {
        var enabled = false
        var clickMode: DockUtilityPolicy.ClickMode = .hide
        var pendingLeft: PendingClick?
        var suppressedMiddle = false
    }

    func update(enabled: Bool, clickMode: DockUtilityPolicy.ClickMode) {
        lock.withLock {
            $0.enabled = enabled
            $0.clickMode = clickMode
            if !enabled {
                $0.pendingLeft = nil
                $0.suppressedMiddle = false
            }
        }
    }

    func snapshot() -> (enabled: Bool, clickMode: DockUtilityPolicy.ClickMode) {
        lock.withLock { ($0.enabled, $0.clickMode) }
    }

    func setPendingLeft(_ pending: PendingClick?) {
        lock.withLock { $0.pendingLeft = pending }
    }

    func peekPendingLeft() -> PendingClick? {
        lock.withLock { $0.pendingLeft }
    }

    func takePendingLeft() -> PendingClick? {
        lock.withLock {
            let p = $0.pendingLeft
            $0.pendingLeft = nil
            return p
        }
    }

    func setSuppressedMiddle(_ value: Bool) {
        lock.withLock { $0.suppressedMiddle = value }
    }

    func consumeSuppressedMiddle() -> Bool {
        lock.withLock {
            let was = $0.suppressedMiddle
            $0.suppressedMiddle = false
            return was
        }
    }
}

/// Active background `CGEventTap` for Dock click/middle-click/scroll actions.
/// Consumes frontmost Dock icon clicks so macOS Dock does not unhide/unminimize on mouse-up,
/// and replays the press if the user drags past 6 pt so Dock icon reordering still works smoothly.
private final class DockClickTapRunner: @unchecked Sendable {
    private static let syntheticEventMarker: Int64 = 0x5A45_444B // "ZEDK"
    private static let dragSlopPoints: CGFloat = 6.0

    private let state: DockClickTapState
    private let onAction: @Sendable (pid_t, Bool, Bool, Double) -> Void

    private let lock = NSLock()
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var stopped = false

    init(
        state: DockClickTapState,
        onAction: @escaping @Sendable (pid_t, Bool, Bool, Double) -> Void
    ) {
        self.state = state
        self.onAction = onAction
    }

    func start() {
        let worker = Thread { self.run() }
        worker.name = "app.zeus.dockClickTap"
        worker.qualityOfService = .userInteractive
        lock.withLock { thread = worker }
        worker.start()
    }

    func stop() {
        let (existingTap, existingLoop, existingThread): (CFMachPort?, CFRunLoop?, Thread?) = lock.withLock {
            stopped = true
            let t = tap; tap = nil
            let l = runLoop; runLoop = nil
            let th = thread; thread = nil
            return (t, l, th)
        }
        if let existingTap { CGEvent.tapEnable(tap: existingTap, enable: false) }
        if let existingLoop {
            CFRunLoopPerformBlock(existingLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            CFRunLoopWakeUp(existingLoop)
        }
        existingThread?.cancel()
    }

    fileprivate func reenableIfActive() {
        let currentTap: CFMachPort? = lock.withLock { stopped ? nil : tap }
        if let currentTap { CGEvent.tapEnable(tap: currentTap, enable: true) }
    }

    private func run() {
        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let createdTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: refcon
        ) else { return }
        defer { CFMachPortInvalidate(createdTap) }

        let loop = CFRunLoopGetCurrent()
        let alreadyStopped: Bool = lock.withLock {
            if stopped { return true }
            tap = createdTap
            runLoop = loop
            return false
        }
        guard !alreadyStopped else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0)
        CFRunLoopAddSource(loop, source, .commonModes)
        CGEvent.tapEnable(tap: createdTap, enable: true)
        CFRunLoopRun()
        CGEvent.tapEnable(tap: createdTap, enable: false)
        if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
        lock.withLock { tap = nil; runLoop = nil }
    }

    /// Cheap geometric edge pre-filter in AX screen coordinates so desktop clicks never pay AX IPC cost.
    private static func isNearAnyDockEdge(_ axPt: CGPoint) -> Bool {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else { return true }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &ids, &displayCount) == .success else { return true }
        let band: CGFloat = 128
        for id in ids.prefix(Int(displayCount)) {
            let bounds = CGDisplayBounds(id)
            guard bounds.contains(axPt) else { continue }
            if (bounds.maxY - axPt.y) <= band || (axPt.x - bounds.minX) <= band || (bounds.maxX - axPt.x) <= band {
                return true
            }
            return false
        }
        return false
    }

    private static func replayLeftMouseDown(at location: CGPoint, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: location, mouseButton: .left) else { return }
        down.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.post(tap: .cghidEventTap)
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        if event.getIntegerValueField(.eventSourceUserData) == DockClickTapRunner.syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }
        let runner = Unmanaged<DockClickTapRunner>.fromOpaque(refcon).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            runner.reenableIfActive()
            return Unmanaged.passUnretained(event)
        }
        let snap = runner.state.snapshot()
        guard snap.enabled else { return Unmanaged.passUnretained(event) }

        let pt = event.location
        switch type {
        case .leftMouseDown:
            // Only intercept unmodified single-clicks near a Dock edge over a running frontmost app icon.
            let blockingMods: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
            guard event.flags.intersection(blockingMods).isEmpty,
                  event.getIntegerValueField(.mouseEventClickState) <= 1,
                  DockClickTapRunner.isNearAnyDockEdge(pt),
                  let target = DockUtilityController.dockAppAtAX(pt) else {
                return Unmanaged.passUnretained(event)
            }
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            let shouldIntercept = DockUtilityPolicy.actionForDockInteraction(
                enabled: true,
                isMiddleClick: false,
                scrollDeltaY: 0,
                isAppRunning: true,
                isFrontmost: frontPID == target.pid,
                clickMode: snap.clickMode
            ) != .none
            guard shouldIntercept else { return Unmanaged.passUnretained(event) }
            runner.state.setPendingLeft(.init(pid: target.pid, downLocation: pt, flags: event.flags))
            return nil

        case .leftMouseDragged:
            if let pending = runner.state.peekPendingLeft() {
                let travel = hypot(pt.x - pending.downLocation.x, pt.y - pending.downLocation.y)
                if travel > DockClickTapRunner.dragSlopPoints {
                    _ = runner.state.takePendingLeft()
                    DockClickTapRunner.replayLeftMouseDown(at: pending.downLocation, flags: pending.flags)
                    return Unmanaged.passUnretained(event)
                }
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp:
            if let pending = runner.state.takePendingLeft() {
                runner.onAction(pending.pid, false, true, 0)
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .otherMouseDown:
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            guard button == 2, DockClickTapRunner.isNearAnyDockEdge(pt),
                  let target = DockUtilityController.dockAppAtAX(pt) else {
                return Unmanaged.passUnretained(event)
            }
            runner.state.setSuppressedMiddle(true)
            runner.onAction(target.pid, true, false, 0)
            return nil

        case .otherMouseUp:
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            if button == 2, runner.state.consumeSuppressedMiddle() {
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .scrollWheel:
            let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
            guard momentum == 0 else { return Unmanaged.passUnretained(event) }
            let deltaY = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            let fallbackY = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            let effectiveY = abs(deltaY) > 0.5 ? deltaY : fallbackY
            guard abs(effectiveY) > 0.5, DockClickTapRunner.isNearAnyDockEdge(pt),
                  let target = DockUtilityController.dockAppAtAX(pt) else {
                return Unmanaged.passUnretained(event)
            }
            runner.onAction(target.pid, false, false, effectiveY)
            return nil

        default:
            return Unmanaged.passUnretained(event)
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
                                            .frame(width: 162, height: 68)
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
                                HStack(spacing: 4) {
                                    miniAction("rectangle.lefthalf.filled", label: "Snap left") {
                                        controller.snapWindow(id: win.id, zone: .leftHalf)
                                    }
                                    miniAction("rectangle.righthalf.filled", label: "Snap right") {
                                        controller.snapWindow(id: win.id, zone: .rightHalf)
                                    }
                                    miniAction("rectangle.tophalf.filled", label: "Snap top") {
                                        controller.snapWindow(id: win.id, zone: .topHalf)
                                    }
                                    miniAction("rectangle.bottomhalf.filled", label: "Snap bottom") {
                                        controller.snapWindow(id: win.id, zone: .bottomHalf)
                                    }
                                    miniAction("rectangle.center.inset.filled", label: "Center window") {
                                        controller.snapWindow(id: win.id, zone: .center)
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
                        .frame(width: 200, alignment: .leading)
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
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Theme.cloudSecondary)
                .frame(width: 18, height: 18)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
