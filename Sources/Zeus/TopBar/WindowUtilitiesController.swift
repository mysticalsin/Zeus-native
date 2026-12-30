import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation
import os
import SwiftUI
import ZeusCore

/// Opt-in Windows utilities backed by Rust `zeus-utils` geometry and dwell state machines:
/// - Fixed Space order (`com.apple.dock mru-spaces`, saves and restores previous value only when user toggles off)
/// - Focus follows mouse (raises window under pointer after configurable hover pause)
/// - Green-button Maximize without creating a new Space (pre-filtered titlebar band + 30 ms AX timeout; Option+click keeps native fullscreen)
/// - Screen-edge drag-to-snap with translucent snap preview overlay (works on front and background windows)
/// - Modifier-drag window move (`Ctrl+Option+drag`) and resize (`Ctrl+Option+Shift+drag`) with event swallowing via dedicated tap so Control+Click never opens context menus
/// - Quit on close (terminates selected apps when their last standard window closes)
///
/// Every switch launches off. Nothing starts or requests permissions at launch while off.
@MainActor
@Observable
final class WindowUtilitiesController {
    static let shared = WindowUtilitiesController()

    private static let accessibilityKey = "utilities.windows"
    private static let savedMruSpacesKey = "zeus.windows.savedMruSpaces"

    private(set) var activeSnapZone: WindowSnapZone?

    @ObservationIgnored private var edgeSnapEnabled = false
    @ObservationIgnored private var modifierDragEnabled = false
    @ObservationIgnored private var greenButtonEnabled = false
    @ObservationIgnored private var focusMachine = RustFocusFollowsMouse()
    @ObservationIgnored private var focusTimer: Timer?
    @ObservationIgnored private var lastPointerMoveAt: TimeInterval = 0
    @ObservationIgnored private var moveMonitor: Any?
    @ObservationIgnored private var edgeDownMonitor: Any?
    @ObservationIgnored private var edgeDragMonitor: Any?
    @ObservationIgnored private var edgeUpMonitor: Any?
    @ObservationIgnored private let tapState = WindowTapState()
    @ObservationIgnored private var interactionTapRunner: WindowInteractionTapRunner?
    @ObservationIgnored private var quitCloseTimer: Timer?
    @ObservationIgnored private var trackedWindowCounts: [pid_t: Int] = [:]
    @ObservationIgnored private var snapPreviewPanel: NSPanel?
    @ObservationIgnored private var draggedWindow: AXUIElement?
    @ObservationIgnored private var dragStartMouse: NSPoint = .zero
    @ObservationIgnored private var dragStartFrame: TileRect?
    @ObservationIgnored private var dragMode: DragMode = .none

    private enum DragMode {
        case none
        case edgeSnap
        case modifierMove
        case modifierResize
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stopAXFeatures()
            AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
            return
        }
        let store = SettingsStore.shared
        let fixedOrder = store.bool(WindowUtilitiesPolicy.fixedSpaceOrderSettingID)
        let focusMouse = store.bool(WindowUtilitiesPolicy.focusFollowsMouseSettingID)
        let greenMax = store.bool(WindowUtilitiesPolicy.greenButtonMaximizeSettingID)
        let edgeSnap = store.bool(WindowUtilitiesPolicy.edgeSnapSettingID)
        let modDrag = store.bool(WindowUtilitiesPolicy.modifierDragSettingID)
        let modDragPreset = WindowUtilitiesPolicy.ModifierDragPreset.parse(store.string(WindowUtilitiesPolicy.modifierDragKeySettingID))
        let quitClose = store.bool(WindowUtilitiesPolicy.quitOnCloseSettingID)

        edgeSnapEnabled = edgeSnap
        modifierDragEnabled = modDrag
        greenButtonEnabled = greenMax
        syncFixedSpaceOrder(enabled: fixedOrder)

        let needsAX = focusMouse || greenMax || edgeSnap || modDrag || quitClose
        guard needsAX else {
            stopAXFeatures()
            AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
            return
        }
        guard AccessibilityGate.trusted else {
            stopAXFeatures()
            AccessibilityGate.whenTrusted(key: Self.accessibilityKey) { [weak self] in
                self?.sync()
            }
            return
        }

        syncFocusFollowsMouse(enabled: focusMouse)
        syncInteractionTap(greenButton: greenMax, modifierDrag: modDrag, preset: modDragPreset)
        syncEdgeSnapMonitors(enabled: edgeSnap)
        syncQuitOnClose(enabled: quitClose)
    }

    /// Stops live monitors, taps, and timers on app quit without mutating the user's persistent Dock mru-spaces preference.
    func stop() {
        edgeSnapEnabled = false
        modifierDragEnabled = false
        greenButtonEnabled = false
        stopAXFeatures()
        AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
    }

    private func stopAXFeatures() {
        syncFocusFollowsMouse(enabled: false)
        syncInteractionTap(greenButton: false, modifierDrag: false, preset: .controlOption)
        syncEdgeSnapMonitors(enabled: false)
        syncQuitOnClose(enabled: false)
    }

    // MARK: Fixed Space Order (restores only when user explicitly toggles off)

    private func syncFixedSpaceOrder(enabled: Bool) {
        let defaults = UserDefaults.standard
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let currentMru = dockDefaults?.object(forKey: "mru-spaces") as? Bool ?? true
        if enabled {
            if defaults.object(forKey: Self.savedMruSpacesKey) == nil {
                defaults.set(currentMru, forKey: Self.savedMruSpacesKey)
            }
            // Avoid unnecessary `killall Dock` when mru-spaces is already false.
            if currentMru {
                Self.writeDockMruSpaces(false)
            }
        } else if defaults.object(forKey: Self.savedMruSpacesKey) != nil {
            let restore = defaults.object(forKey: Self.savedMruSpacesKey) as? Bool ?? true
            defaults.removeObject(forKey: Self.savedMruSpacesKey)
            if currentMru != restore {
                Self.writeDockMruSpaces(restore)
            }
        }
    }

    private nonisolated static func writeDockMruSpaces(_ value: Bool) {
        Task.detached(priority: .utility) {
            await runProcess("/usr/bin/defaults", ["write", "com.apple.dock", "mru-spaces", "-bool", value ? "true" : "false"])
            await runProcess("/usr/bin/killall", ["Dock"])
        }
    }

    // MARK: Focus Follows Mouse

    private func syncFocusFollowsMouse(enabled: Bool) {
        if enabled {
            if moveMonitor == nil {
                moveMonitor = Self.installGlobalMoveMonitor { [weak self] in
                    guard let self else { return }
                    self.lastPointerMoveAt = ProcessInfo.processInfo.systemUptime
                    self.armFocusFollowsMouseTimerIfNeeded()
                }
            }
        } else {
            focusTimer?.invalidate()
            focusTimer = nil
            if let moveMonitor { NSEvent.removeMonitor(moveMonitor) }
            moveMonitor = nil
            focusMachine.reset()
        }
    }

    private func armFocusFollowsMouseTimerIfNeeded() {
        guard focusTimer == nil else { return }
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickFocusFollowsMouse() }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        focusTimer = timer
    }

    private func tickFocusFollowsMouse() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPointerMoveAt < 2.0 else {
            focusTimer?.invalidate()
            focusTimer = nil
            return
        }
        let pressed = NSEvent.pressedMouseButtons != 0
        let mods = NSEvent.modifierFlags.intersection([.command, .control, .option, .shift])
        let suppressed = pressed || !mods.isEmpty || AppWindowSwitcherController.shared.isVisible || CommandBarController.shared.isVisible
        let delayMs = WindowUtilitiesPolicy.parseFocusDelayMs(SettingsStore.shared.string(WindowUtilitiesPolicy.focusDelaySettingID))

        let target = Self.topStandardWindowUnderPointer()
        let wid = UInt64(target?.windowID ?? 0)
        let raised = focusMachine.update(hoveredWindow: wid, now: now, delayMs: delayMs, suppressed: suppressed)
        if raised > 0, let target, target.pid != ProcessInfo.processInfo.processIdentifier {
            if let app = NSRunningApplication(processIdentifier: target.pid), !app.isTerminated {
                app.activate(options: [])
            }
            if let axWin = Self.axWindow(pid: target.pid, windowID: target.windowID) {
                _ = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
            }
        }
    }

    // MARK: Background Tap for Green-Button Maximize & Modifier-Drag (swallows Control+Click cleanly)

    private func syncInteractionTap(
        greenButton: Bool,
        modifierDrag: Bool,
        preset: WindowUtilitiesPolicy.ModifierDragPreset
    ) {
        tapState.update(greenButton: greenButton, modifierDrag: modifierDrag, preset: preset)
        if greenButton || modifierDrag {
            if interactionTapRunner == nil {
                let runner = WindowInteractionTapRunner(
                    state: tapState,
                    onGreenButton: { [weak self] pid, windowID in
                        Task { @MainActor in self?.fillResolvedWindow(pid: pid, windowID: windowID) }
                    },
                    onModDragBegin: { [weak self] axPt, resize in
                        Task { @MainActor in self?.beginModifierDrag(atAX: axPt, resize: resize) }
                    },
                    onModDragMove: { [weak self] axPt in
                        Task { @MainActor in self?.updateModifierDrag(atAX: axPt) }
                    },
                    onModDragEnd: { [weak self] in
                        Task { @MainActor in self?.clearDragState() }
                    }
                )
                interactionTapRunner = runner
                runner.start()
            }
        } else {
            interactionTapRunner?.stop()
            interactionTapRunner = nil
            if dragMode == .modifierMove || dragMode == .modifierResize {
                clearDragState()
            }
        }
    }

    private func fillResolvedWindow(pid: pid_t, windowID: CGWindowID) {
        guard greenButtonEnabled, pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return }
        guard let win = Self.axWindow(pid: pid, windowID: windowID) else { return }
        _ = MenuBarSnapWindow.fillWithoutSpace(element: win, pid: pid)
    }

    private func beginModifierDrag(atAX axPt: CGPoint, resize: Bool) {
        guard modifierDragEnabled else { return }
        clearDragState()
        guard let target = Self.topStandardWindowAtAX(axPt),
              target.pid != ProcessInfo.processInfo.processIdentifier,
              let axWin = Self.axWindow(pid: target.pid, windowID: target.windowID),
              let frame = MenuBarSnapWindow.readWindowFrame(of: axWin) else { return }
        draggedWindow = axWin
        dragStartMouse = NSPoint(x: axPt.x, y: axPt.y)
        dragStartFrame = frame
        dragMode = resize ? .modifierResize : .modifierMove
        MenuBarSnapWindow.recordFrameHistory(element: axWin, pid: target.pid, frame: frame)
    }

    private func updateModifierDrag(atAX axPt: CGPoint) {
        guard let win = draggedWindow, let start = dragStartFrame else { return }
        let dx = Double(axPt.x - dragStartMouse.x)
        let dy = Double(axPt.y - dragStartMouse.y) // Both points are AX top-left coordinates.
        switch dragMode {
        case .modifierMove:
            let moved = TileRect(x: start.x + dx, y: start.y + dy, width: start.width, height: start.height)
            MenuBarSnapWindow.writeWindowFrame(moved, on: win)
        case .modifierResize:
            let resized = TileRect(
                x: start.x,
                y: start.y,
                width: max(220, start.width + dx),
                height: max(160, start.height + dy)
            )
            MenuBarSnapWindow.writeWindowFrame(resized, on: win)
        case .none, .edgeSnap:
            break
        }
    }

    // MARK: Screen-Edge Drag-to-Snap (front and background windows)

    private func syncEdgeSnapMonitors(enabled: Bool) {
        if enabled {
            if edgeDownMonitor == nil {
                edgeDownMonitor = Self.installGlobalMouseDown { [weak self] point, flagsRaw in
                    self?.handleEdgeDragBegin(at: point, flagsRaw: flagsRaw)
                }
            }
            if edgeDragMonitor == nil {
                edgeDragMonitor = Self.installGlobalMouseDrag { [weak self] point in
                    self?.handleEdgeDragMove(at: point)
                }
            }
            if edgeUpMonitor == nil {
                edgeUpMonitor = Self.installGlobalMouseUp { [weak self] point in
                    self?.handleEdgeDragEnd(at: point)
                }
            }
        } else {
            if let edgeDownMonitor { NSEvent.removeMonitor(edgeDownMonitor) }
            if let edgeDragMonitor { NSEvent.removeMonitor(edgeDragMonitor) }
            if let edgeUpMonitor { NSEvent.removeMonitor(edgeUpMonitor) }
            edgeDownMonitor = nil
            edgeDragMonitor = nil
            edgeUpMonitor = nil
            if dragMode == .edgeSnap { clearDragState() }
        }
    }

    private func handleEdgeDragBegin(at appKitPoint: NSPoint, flagsRaw: UInt) {
        guard edgeSnapEnabled, dragMode == .none else { return }
        let flags = NSEvent.ModifierFlags(rawValue: flagsRaw)
        if modifierDragEnabled {
            let preset = WindowUtilitiesPolicy.ModifierDragPreset.parse(SettingsStore.shared.string(WindowUtilitiesPolicy.modifierDragKeySettingID))
            switch preset {
            case .controlOption:
                if flags.contains([.control, .option]) && !flags.contains(.command) { return }
            case .commandOption:
                if flags.contains([.command, .option]) && !flags.contains(.control) { return }
            case .commandShift:
                if flags.contains([.command, .shift]) && !flags.contains(.control) { return }
            }
        }
        let axPt = Self.toAXPoint(appKitPoint)
        guard let target = Self.topStandardWindowAtAX(axPt),
              target.pid != ProcessInfo.processInfo.processIdentifier,
              let win = Self.axWindow(pid: target.pid, windowID: target.windowID),
              let frame = MenuBarSnapWindow.readWindowFrame(of: win) else { return }
        // 64 pt top band covers standard macOS titlebars as well as Unified Safari/Electron toolbars.
        if Double(axPt.x) >= frame.x && Double(axPt.x) <= frame.x + frame.width
            && Double(axPt.y) >= frame.y && Double(axPt.y) <= frame.y + 64 {
            draggedWindow = win
            dragStartMouse = appKitPoint
            dragStartFrame = frame
            dragMode = .edgeSnap
        }
    }

    private func handleEdgeDragMove(at appKitPoint: NSPoint) {
        guard edgeSnapEnabled, dragMode == .edgeSnap else { return }
        let axPt = Self.toAXPoint(appKitPoint)
        guard let display = Self.displayContainingAX(point: axPt) else {
            hideSnapPreview()
            return
        }
        if let zone = ZeusRustWindows.edgeSnapZone(px: Double(axPt.x), py: Double(axPt.y), visible: display) {
            activeSnapZone = zone
            let targetAX = ZeusRustWindows.snapFrame(zone: zone, visible: display, gap: 6)
            showSnapPreview(axRect: targetAX)
        } else {
            hideSnapPreview()
        }
    }

    private func handleEdgeDragEnd(at appKitPoint: NSPoint) {
        guard dragMode == .edgeSnap else { return }
        let win = draggedWindow
        let zone = activeSnapZone
        clearDragState()
        if let win, let zone {
            let axPt = Self.toAXPoint(appKitPoint)
            if let display = Self.displayContainingAX(point: axPt) {
                let targetAX = ZeusRustWindows.snapFrame(zone: zone, visible: display, gap: 6)
                if let before = MenuBarSnapWindow.readWindowFrame(of: win) {
                    var pid: pid_t = 0
                    AXUIElementGetPid(win, &pid)
                    MenuBarSnapWindow.recordFrameHistory(element: win, pid: pid, frame: before)
                }
                MenuBarSnapWindow.writeWindowFrame(targetAX, on: win)
            }
        }
    }

    private func clearDragState() {
        dragMode = .none
        draggedWindow = nil
        dragStartFrame = nil
        hideSnapPreview()
    }

    private func showSnapPreview(axRect: TileRect) {
        let primaryHeight = Double(NSScreen.screens.first?.frame.height ?? 900)
        let appKitRect = NSRect(
            x: axRect.x,
            y: primaryHeight - (axRect.y + axRect.height),
            width: axRect.width,
            height: axRect.height
        )
        let target = snapPreviewPanel ?? makeSnapPreviewPanel(frame: appKitRect)
        snapPreviewPanel = target
        target.setFrame(appKitRect, display: true)
        ZeusWindowSharing.apply(to: target, visibleInShare: false, surface: .zeusStandard)
        target.orderFrontRegardless()
    }

    private func hideSnapPreview() {
        activeSnapZone = nil
        snapPreviewPanel?.orderOut(nil)
    }

    private func makeSnapPreviewPanel(frame: NSRect) -> NSPanel {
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
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.contentView = FirstMouseHostingView(rootView: EdgeSnapPreviewView())
        return panel
    }

    // MARK: Quit on Close

    private func syncQuitOnClose(enabled: Bool) {
        if enabled {
            if quitCloseTimer == nil {
                trackedWindowCounts = Self.snapshotStandardWindowCounts()
                let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.pollQuitOnClose() }
                }
                timer.tolerance = 0.25
                RunLoop.main.add(timer, forMode: .common)
                quitCloseTimer = timer
            }
        } else {
            quitCloseTimer?.invalidate()
            quitCloseTimer = nil
            trackedWindowCounts.removeAll()
        }
    }

    private func pollQuitOnClose() {
        let configuredRaw = SettingsStore.shared.string(WindowUtilitiesPolicy.quitOnCloseAppsSettingID)
        let own = Bundle.main.bundleIdentifier ?? ""
        let currentCounts = Self.snapshotStandardWindowCounts()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
            let pid = app.processIdentifier
            let prev = trackedWindowCounts[pid] ?? 0
            let now = currentCounts[pid] ?? 0
            if prev > 0 && now == 0 {
                if WindowUtilitiesPolicy.shouldQuitOnClose(
                    bundleID: app.bundleIdentifier,
                    appName: app.localizedName,
                    configuredRaw: configuredRaw,
                    ownBundleID: own,
                    remainingStandardWindows: now
                ) {
                    _ = app.terminate()
                }
            }
        }
        trackedWindowCounts = currentCounts
    }

    // MARK: Window & Screen Helpers

    private static func snapshotStandardWindowCounts() -> [pid_t: Int] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }
        var counts: [pid_t: Int] = [:]
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int ?? -1) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let w = bounds["Width"] as? Double, let h = bounds["Height"] as? Double,
                  w >= 80, h >= 60 else { continue }
            counts[pid, default: 0] += 1
        }
        return counts
    }

    private static func topStandardWindowUnderPointer() -> (windowID: CGWindowID, pid: pid_t)? {
        topStandardWindowAtAX(toAXPoint(NSEvent.mouseLocation)).map { ($0.windowID, $0.pid) }
    }

    nonisolated static func topStandardWindowAtAX(_ axPt: CGPoint) -> (windowID: CGWindowID, pid: pid_t, frame: CGRect)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int ?? -1) == 0,
                  let wid = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let x = bounds["X"] as? Double, let y = bounds["Y"] as? Double,
                  let w = bounds["Width"] as? Double, let h = bounds["Height"] as? Double,
                  w >= 80, h >= 60 else { continue }
            let rect = CGRect(x: x, y: y, width: w, height: h)
            if rect.contains(axPt) {
                return (wid, pid, rect)
            }
        }
        return nil
    }

    private static func axWindow(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw) == .success,
              let windows = raw as? [AXUIElement] else { return nil }
        for win in windows {
            if MenuBarSnapWindow.cgWindowID(of: win) == windowID {
                return win
            }
        }
        return windows.first
    }

    private static func toAXPoint(_ appKitPoint: NSPoint) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 900
        return CGPoint(x: appKitPoint.x, y: primaryHeight - appKitPoint.y)
    }

    private static func displayContainingAX(point: CGPoint) -> TileRect? {
        let displays = AXTilingWindowDriver().displays().map(\.visibleFrame)
        return displays.first { r in
            Double(point.x) >= r.x - 24 && Double(point.x) <= r.x + r.width + 24
                && Double(point.y) >= r.y - 24 && Double(point.y) <= r.y + r.height + 24
        }
    }

    private nonisolated static func installGlobalMoveMonitor(_ handler: @escaping @MainActor @Sendable () -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
            Task { @MainActor in handler() }
        }
    }

    private nonisolated static func installGlobalMouseDown(
        _ handler: @escaping @MainActor @Sendable (NSPoint, UInt) -> Void
    ) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { event in
            let pt = NSEvent.mouseLocation
            let flagsRaw = event.modifierFlags.rawValue
            Task { @MainActor in handler(pt, flagsRaw) }
        }
    }

    private nonisolated static func installGlobalMouseDrag(_ handler: @escaping @MainActor @Sendable (NSPoint) -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { _ in
            let pt = NSEvent.mouseLocation
            Task { @MainActor in handler(pt) }
        }
    }

    private nonisolated static func installGlobalMouseUp(_ handler: @escaping @MainActor @Sendable (NSPoint) -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in
            let pt = NSEvent.mouseLocation
            Task { @MainActor in handler(pt) }
        }
    }

    private nonisolated static func runProcess(_ path: String, _ arguments: [String]) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { _ in continuation.resume() }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume()
            }
        }
    }
}

private struct EdgeSnapPreviewView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Theme.accent.opacity(0.18))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(0.75), lineWidth: 2)
            )
            .padding(2)
    }
}

private final class WindowTapState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    struct Storage {
        var greenButton = false
        var modifierDrag = false
        var preset: WindowUtilitiesPolicy.ModifierDragPreset = .controlOption
        var activeModDrag = false
    }

    func update(greenButton: Bool, modifierDrag: Bool, preset: WindowUtilitiesPolicy.ModifierDragPreset) {
        lock.withLock {
            $0.greenButton = greenButton
            $0.modifierDrag = modifierDrag
            $0.preset = preset
            if !modifierDrag { $0.activeModDrag = false }
        }
    }

    func snapshot() -> (
        greenButton: Bool,
        modifierDrag: Bool,
        preset: WindowUtilitiesPolicy.ModifierDragPreset,
        activeModDrag: Bool
    ) {
        lock.withLock { ($0.greenButton, $0.modifierDrag, $0.preset, $0.activeModDrag) }
    }

    func setActiveModDrag(_ active: Bool) {
        lock.withLock { $0.activeModDrag = active }
    }
}

/// Dedicated background-thread event tap for Green-Button Maximize (fast titlebar pre-filter + 30 ms AX timeout)
/// and Modifier-Drag Move/Resize (swallows modifier clicks so apps never open right-click context menus).
private final class WindowInteractionTapRunner: @unchecked Sendable {
    private let state: WindowTapState
    private let onGreenButton: @Sendable (pid_t, CGWindowID) -> Void
    private let onModDragBegin: @Sendable (CGPoint, Bool) -> Void
    private let onModDragMove: @Sendable (CGPoint) -> Void
    private let onModDragEnd: @Sendable () -> Void

    private let lock = NSLock()
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var stopped = false

    init(
        state: WindowTapState,
        onGreenButton: @escaping @Sendable (pid_t, CGWindowID) -> Void,
        onModDragBegin: @escaping @Sendable (CGPoint, Bool) -> Void,
        onModDragMove: @escaping @Sendable (CGPoint) -> Void,
        onModDragEnd: @escaping @Sendable () -> Void
    ) {
        self.state = state
        self.onGreenButton = onGreenButton
        self.onModDragBegin = onModDragBegin
        self.onModDragMove = onModDragMove
        self.onModDragEnd = onModDragEnd
    }

    func start() {
        let worker = Thread { self.run() }
        worker.name = "app.zeus.windowInteractionTap"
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
            (1 << CGEventType.leftMouseUp.rawValue)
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

    private static func matchModifierDrag(
        flags: CGEventFlags,
        preset: WindowUtilitiesPolicy.ModifierDragPreset
    ) -> (matched: Bool, resize: Bool) {
        switch preset {
        case .controlOption:
            guard flags.contains(.maskControl), flags.contains(.maskAlternate), !flags.contains(.maskCommand) else {
                return (false, false)
            }
            return (true, flags.contains(.maskShift))
        case .commandOption:
            guard flags.contains(.maskCommand), flags.contains(.maskAlternate), !flags.contains(.maskControl) else {
                return (false, false)
            }
            return (true, flags.contains(.maskShift))
        case .commandShift:
            guard flags.contains(.maskCommand), flags.contains(.maskShift), !flags.contains(.maskControl) else {
                return (false, false)
            }
            return (true, flags.contains(.maskAlternate))
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let runner = Unmanaged<WindowInteractionTapRunner>.fromOpaque(refcon).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            runner.reenableIfActive()
            return Unmanaged.passUnretained(event)
        }
        let snap = runner.state.snapshot()
        let pt = event.location

        switch type {
        case .leftMouseDown:
            // 1. Modifier-drag swallows event so target app never receives Control+Click right-click or Cmd+Click.
            if snap.modifierDrag {
                let match = WindowInteractionTapRunner.matchModifierDrag(flags: event.flags, preset: snap.preset)
                if match.matched {
                    runner.state.setActiveModDrag(true)
                    runner.onModDragBegin(pt, match.resize)
                    return nil
                }
            }
            // 2. Green traffic-light button intercept (fast CGWindowList pre-filter so 99.9% of clicks do ZERO AX IPC).
            if snap.greenButton && !event.flags.contains(.maskAlternate) {
                guard let hit: (windowID: CGWindowID, pid: pid_t, frame: CGRect) = WindowUtilitiesController.topStandardWindowAtAX(pt),
                      hit.pid != ProcessInfo.processInfo.processIdentifier else {
                    return Unmanaged.passUnretained(event)
                }
                let localX = pt.x - hit.frame.minX
                let localY = pt.y - hit.frame.minY
                // Traffic-light buttons sit in the top-left 100x44 pt corner of standard macOS windows.
                guard localX >= 0 && localX <= 100 && localY >= 0 && localY <= 44 else {
                    return Unmanaged.passUnretained(event)
                }
                let system = AXUIElementCreateSystemWide()
                AXUIElementSetMessagingTimeout(system, 0.03)
                var rawElement: AXUIElement?
                guard AXUIElementCopyElementAtPosition(system, Float(pt.x), Float(pt.y), &rawElement) == .success,
                      let element = rawElement else {
                    return Unmanaged.passUnretained(event)
                }
                AXUIElementSetMessagingTimeout(element, 0.03)
                var rawSubrole: CFTypeRef?
                guard AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &rawSubrole) == .success,
                      (rawSubrole as? String) == "AXFullScreenButton" else {
                    return Unmanaged.passUnretained(event)
                }
                runner.onGreenButton(hit.pid, hit.windowID)
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseDragged:
            if snap.activeModDrag {
                runner.onModDragMove(pt)
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp:
            if snap.activeModDrag {
                runner.state.setActiveModDrag(false)
                runner.onModDragEnd()
                return nil
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }
}
