import AppKit
import ApplicationServices
import CoreGraphics
import Observation
import ScreenCaptureKit
import SwiftUI
import ZeusCore

/// Keyboard-driven App and Window Switcher HUD.
///
/// Lists open windows across running apps with live previews when Screen Recording is already granted
/// (never prompting unexpectedly), and automatically renders a crisp no-capture mode (app icon + window
/// title + display badge) when Screen Recording is off. Supports live search, display filtering, and
/// direct focus, close, minimize, and quit actions.
@MainActor
@Observable
final class AppWindowSwitcherController {
    static let shared = AppWindowSwitcherController()

    var query = "" {
        didSet {
            selectedIndex = 0
            applyFilter()
        }
    }
    var selectedDisplayID: UInt32? {
        didSet {
            selectedIndex = 0
            applyFilter()
        }
    }
    private(set) var allEntries: [AppWindowSwitcherPolicy.Entry] = []
    private(set) var entries: [AppWindowSwitcherPolicy.Entry] = []
    private(set) var displays: [(id: UInt32, name: String)] = []
    private(set) var thumbnails: [UInt32: NSImage] = [:]
    private(set) var selectedIndex = 0
    private(set) var isVisible = false
    private(set) var hasScreenCapture = false
    private(set) var focusToken = 0

    @ObservationIgnored private var panel: BorderlessKeyPanel?
    @ObservationIgnored private var host: FirstMouseHostingView<AppWindowSwitcherView>?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var resignObserver: NSObjectProtocol?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    func toggle() {
        if isVisible { close() } else { open() }
    }

    func open() {
        guard !TopBarStyle.isSnapshot else { return }
        query = ""
        selectedDisplayID = nil
        selectedIndex = 0
        thumbnails = [:]
        hasScreenCapture = CGPreflightScreenCaptureAccess()
        refreshEntries()
        showPanel()
        installMonitors()
        isVisible = true
        focusToken &+= 1
        if hasScreenCapture {
            captureThumbnails()
        }
    }

    func close() {
        isVisible = false
        previewTask?.cancel()
        previewTask = nil
        refreshTask?.cancel()
        refreshTask = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        panel?.orderOut(nil)
    }

    func moveSelection(delta: Int) {
        selectedIndex = CommandBarEngine.stepSelection(current: selectedIndex, delta: delta, count: entries.count)
    }

    func activateSelected() {
        guard entries.indices.contains(selectedIndex) else { return }
        activate(entries[selectedIndex])
    }

    func activate(_ entry: AppWindowSwitcherPolicy.Entry) {
        close()
        if let app = NSRunningApplication(processIdentifier: entry.pid), !app.isTerminated {
            app.unhide()
            app.activate(options: [])
        }
        if let axWin = Self.axWindow(pid: entry.pid, cgWindowID: entry.cgWindowID) {
            _ = AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            _ = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
        }
    }

    func closeWindow(_ entry: AppWindowSwitcherPolicy.Entry) {
        if let axWin = Self.axWindow(pid: entry.pid, cgWindowID: entry.cgWindowID) {
            var rawClose: CFTypeRef?
            if AXUIElementCopyAttributeValue(axWin, kAXCloseButtonAttribute as CFString, &rawClose) == .success,
               let rawClose, CFGetTypeID(rawClose) == AXUIElementGetTypeID() {
                let button = rawClose as! AXUIElement // swiftlint:disable:this force_cast
                _ = AXUIElementPerformAction(button, kAXPressAction as CFString)
            }
        }
        refreshEntries()
        scheduleDelayedRefresh()
    }

    func minimizeWindow(_ entry: AppWindowSwitcherPolicy.Entry) {
        if let axWin = Self.axWindow(pid: entry.pid, cgWindowID: entry.cgWindowID) {
            _ = AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        }
        refreshEntries()
        scheduleDelayedRefresh()
    }

    func quitApp(_ entry: AppWindowSwitcherPolicy.Entry) {
        guard !QuitAllPolicy.alwaysProtected.contains(entry.bundleID),
              entry.bundleID != Bundle.main.bundleIdentifier,
              let app = NSRunningApplication(processIdentifier: entry.pid) else { return }
        _ = app.terminate()
        refreshEntries()
        scheduleDelayedRefresh()
    }

    private func scheduleDelayedRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled, let self, self.isVisible else { return }
            self.refreshEntries()
        }
    }

    private func refreshEntries() {
        let screens = NSScreen.screens
        var displayMap: [UInt32: (name: String, axFrame: CGRect)] = [:]
        let primaryHeight = screens.first?.frame.height ?? 900
        var displayList: [(UInt32, String)] = []
        for screen in screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let axRect = CGRect(
                x: screen.frame.minX,
                y: primaryHeight - screen.frame.maxY,
                width: screen.frame.width,
                height: screen.frame.height
            )
            displayMap[id] = (screen.localizedName, axRect)
            displayList.append((id, screen.localizedName))
        }
        displays = displayList

        let running = Dictionary(uniqueKeysWithValues: NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) })
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let ownPID = ProcessInfo.processInfo.processIdentifier

        var collected: [AppWindowSwitcherPolicy.Entry] = []
        if let rawList = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in rawList {
                guard (info[kCGWindowLayer as String] as? Int ?? -1) == 0,
                      let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                      pid != ownPID,
                      let app = running[pid],
                      app.activationPolicy == .regular,
                      !app.isTerminated,
                      let wid = info[kCGWindowNumber as String] as? CGWindowID,
                      let bounds = info[kCGWindowBounds as String] as? [String: Any],
                      let x = bounds["X"] as? Double, let y = bounds["Y"] as? Double,
                      let w = bounds["Width"] as? Double, let h = bounds["Height"] as? Double,
                      w >= 80, h >= 60 else { continue }
                let center = CGPoint(x: x + w / 2, y: y + h / 2)
                let matchedDisplay = displayMap.first { $0.value.axFrame.contains(center) }
                    ?? displayMap.first
                let title = ((info[kCGWindowName as String] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let onScreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
                collected.append(AppWindowSwitcherPolicy.Entry(
                    id: "\(pid):\(wid)",
                    pid: pid,
                    bundleID: app.bundleIdentifier ?? "",
                    appName: app.localizedName ?? "App",
                    windowTitle: title.isEmpty ? (app.localizedName ?? "Window") : title,
                    displayID: matchedDisplay?.key ?? 0,
                    displayName: matchedDisplay?.value.name ?? "Display",
                    cgWindowID: wid,
                    isMinimized: !onScreen,
                    isFrontmost: pid == frontPID
                ))
            }
        }

        // Include regular running apps that currently have no visible windows so app switching always works.
        let pidsWithWindows = Set(collected.map(\.pid))
        let defaultDisplay = displayList.first
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
            guard app.processIdentifier != ownPID, !pidsWithWindows.contains(app.processIdentifier) else { continue }
            collected.append(AppWindowSwitcherPolicy.Entry(
                id: "app:\(app.processIdentifier)",
                pid: app.processIdentifier,
                bundleID: app.bundleIdentifier ?? "",
                appName: app.localizedName ?? "App",
                windowTitle: app.isHidden ? "Hidden" : "No open windows",
                displayID: defaultDisplay?.0 ?? 0,
                displayName: defaultDisplay?.1 ?? "Display",
                cgWindowID: 0,
                isMinimized: app.isHidden,
                isFrontmost: app.processIdentifier == frontPID
            ))
        }

        allEntries = collected
        applyFilter()
    }

    private func applyFilter() {
        entries = AppWindowSwitcherPolicy.filter(entries: allEntries, query: query, displayID: selectedDisplayID)
        if entries.isEmpty {
            selectedIndex = 0
        } else {
            selectedIndex = min(selectedIndex, entries.count - 1)
        }
    }

    private func captureThumbnails() {
        previewTask?.cancel()
        let windowIDs = Set(allEntries.prefix(16).map(\.cgWindowID).filter { $0 > 0 })
        guard !windowIDs.isEmpty else { return }
        previewTask = Task { @MainActor [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                for win in content.windows where windowIDs.contains(win.windowID) {
                    if Task.isCancelled { return }
                    let filter = SCContentFilter(desktopIndependentWindow: win)
                    let config = SCStreamConfiguration()
                    config.width = 240
                    config.height = 150
                    config.showsCursor = false
                    if let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                        let image = NSImage(cgImage: cgImage, size: NSSize(width: 120, height: 75))
                        self?.thumbnails[win.windowID] = image
                    }
                }
            } catch {
                // Keep icon fallback silently when ScreenCaptureKit cannot read windows.
            }
        }
    }

    private func showPanel() {
        let size = NSSize(width: 660, height: 420)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin = screen.map {
            NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.midY - size.height / 2 + 30)
        } ?? NSPoint(x: 240, y: 240)
        let rect = NSRect(origin: origin, size: size)
        let target = panel ?? makePanel(frame: rect)
        panel = target
        target.onCancel = { [weak self] in self?.close() }
        target.setFrame(rect, display: false)
        if host == nil {
            let hosting = FirstMouseHostingView(rootView: AppWindowSwitcherView(controller: self))
            host = hosting
            target.contentView = hosting
        }
        ZeusWindowSharing.apply(to: target, visibleInShare: false, surface: .zeusStandard)
        NSApp.activate(ignoringOtherApps: true)
        target.makeKeyAndOrderFront(nil)
    }

    private func installMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        let targetWindowNumber = panel?.windowNumber ?? -1
        keyMonitor = Self.installLocalKeyMonitor(targetWindowNumber: targetWindowNumber) { [weak self] keyCode, flagsRaw in
            guard let self, self.isVisible else { return false }
            let flags = NSEvent.ModifierFlags(rawValue: flagsRaw)
            if keyCode == 53 { self.close(); return true } // Esc
            if keyCode == 125 || (keyCode == 48 && !flags.contains(.shift)) { self.moveSelection(delta: 1); return true }
            if keyCode == 126 || (keyCode == 48 && flags.contains(.shift)) { self.moveSelection(delta: -1); return true }
            if keyCode == 36 || keyCode == 76 { self.activateSelected(); return true }
            if flags.contains(.command), self.entries.indices.contains(self.selectedIndex) {
                let item = self.entries[self.selectedIndex]
                if keyCode == 13 { self.closeWindow(item); return true } // Cmd+W
                if keyCode == 12 { self.quitApp(item); return true } // Cmd+Q
                if keyCode == 46 { self.minimizeWindow(item); return true } // Cmd+M
            }
            return false
        }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    private func makePanel(frame: NSRect) -> BorderlessKeyPanel {
        let created = BorderlessKeyPanel(
            contentRect: frame,
            nonActivating: false,
            level: NSWindow.Level(rawValue: GlanceTopBar.windowLayer + 3)
        )
        created.animationBehavior = .none
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return created
    }

    private nonisolated static func installLocalKeyMonitor(
        targetWindowNumber: Int,
        _ handler: @escaping @MainActor @Sendable (UInt16, UInt) -> Bool
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard targetWindowNumber < 0 || event.windowNumber == targetWindowNumber else { return event }
            let keyCode = event.keyCode
            let flagsRaw = event.modifierFlags.rawValue
            let handled = MainActor.assumeIsolated { handler(keyCode, flagsRaw) }
            return handled ? nil : event
        }
    }

    private static func axWindow(pid: pid_t, cgWindowID: UInt32) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw) == .success,
              let windows = raw as? [AXUIElement] else { return nil }
        if cgWindowID > 0 {
            for win in windows where MenuBarSnapWindow.cgWindowID(of: win) == cgWindowID {
                return win
            }
        }
        return windows.first
    }
}

private struct AppWindowSwitcherView: View {
    @Bindable var controller: AppWindowSwitcherController
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.cloudSecondary)
                TextField("Search apps and windows", text: $controller.query)
                    .textFieldStyle(.plain)
                    .snapshotSafeText(controller.query, placeholder: "Search apps and windows")
                    .focused($searchFocused)
                    .font(TopBarStyle.label(14, .medium))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer(minLength: 8)
                Text(controller.hasScreenCapture ? "Previews on" : "Compact mode")
                    .font(TopBarStyle.label(10, .semibold))
                    .foregroundStyle(Theme.cloudQuiet)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.08)))
            .onAppear { searchFocused = true }
            .onChange(of: controller.focusToken) { _, _ in searchFocused = true }

            if controller.displays.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip(title: "All displays", active: controller.selectedDisplayID == nil) {
                            controller.selectedDisplayID = nil
                        }
                        ForEach(controller.displays, id: \.id) { display in
                            filterChip(title: display.name, active: controller.selectedDisplayID == display.id) {
                                controller.selectedDisplayID = display.id
                            }
                        }
                    }
                }
            }

            if controller.entries.isEmpty {
                VStack(spacing: 6) {
                    Text("No matching windows")
                        .font(TopBarStyle.label(13, .semibold))
                        .foregroundStyle(Theme.cloudSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 185, maximum: 210), spacing: 10)], spacing: 10) {
                        ForEach(Array(controller.entries.enumerated()), id: \.element.id) { index, entry in
                            switcherCard(entry: entry, selected: index == controller.selectedIndex)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            HStack(spacing: 12) {
                Text("Return Focus")
                Text("Cmd+W Close")
                Text("Cmd+M Minimize")
                Text("Cmd+Q Quit")
                Spacer()
                Text("Esc Dismiss")
            }
            .font(TopBarStyle.label(10))
            .foregroundStyle(Theme.cloudQuiet)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.93))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }

    private func filterChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PressableStyle())
            .font(TopBarStyle.label(10.5, .semibold))
            .foregroundStyle(active ? .white : Theme.cloudSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(active ? Theme.accent : Color.white.opacity(0.08)))
    }

    private func switcherCard(entry: AppWindowSwitcherPolicy.Entry, selected: Bool) -> some View {
        Button {
            controller.activate(entry)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let thumb = controller.thumbnails[entry.cgWindowID] {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: 82)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else {
                    HStack {
                        if let app = NSRunningApplication(processIdentifier: entry.pid), let icon = app.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 24, height: 24)
                        } else {
                            Image(systemName: "macwindow")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        Text(entry.displayName)
                            .font(TopBarStyle.label(9.5))
                            .foregroundStyle(Theme.cloudQuiet)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 6)
                }
                Text(entry.appName)
                    .font(TopBarStyle.label(11.5, .bold))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                Text(entry.windowTitle)
                    .font(TopBarStyle.label(10.5))
                    .foregroundStyle(Theme.cloudSecondary)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.24) : Color.white.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(selected ? Theme.accent : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
