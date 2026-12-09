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
    private(set) var appIcons: [pid_t: NSImage] = [:]
    private(set) var selectedIndex = 0
    private(set) var isVisible = false
    private(set) var hasScreenCapture = false
    private(set) var compactMode = false
    private(set) var focusToken = 0

    @ObservationIgnored private var panel: BorderlessKeyPanel?
    @ObservationIgnored private var host: FirstMouseHostingView<AppWindowSwitcherView>?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var resignObserver: NSObjectProtocol?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    func sync() {
        compactMode = SettingsStore.shared.bool(WindowUtilitiesPolicy.appSwitcherCompactSettingID)
        if !SettingsStore.shared.bool(WindowUtilitiesPolicy.appSwitcherSettingID) {
            close()
        }
    }

    func toggleCompactMode() {
        let next = !compactMode
        compactMode = next
        SettingsStore.shared.set(WindowUtilitiesPolicy.appSwitcherCompactSettingID, next ? "true" : "false")
        if next {
            previewTask?.cancel()
            previewTask = nil
        } else if hasScreenCapture && isVisible {
            captureThumbnails()
        }
    }

    func toggle() {
        guard SettingsStore.shared.bool(WindowUtilitiesPolicy.appSwitcherSettingID) else {
            close()
            return
        }
        if isVisible { close() } else { open() }
    }

    func open() {
        guard !TopBarStyle.isSnapshot,
              SettingsStore.shared.bool(WindowUtilitiesPolicy.appSwitcherSettingID) else { return }
        query = ""
        selectedDisplayID = nil
        selectedIndex = 0
        thumbnails = [:]
        hasScreenCapture = CGPreflightScreenCaptureAccess()
        compactMode = SettingsStore.shared.bool(WindowUtilitiesPolicy.appSwitcherCompactSettingID)
        refreshEntries()
        showPanel()
        installMonitors()
        isVisible = true
        focusToken &+= 1
        if hasScreenCapture && !compactMode {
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
        allEntries = []
        entries = []
        thumbnails = [:]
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

    func resetFilters() {
        query = ""
        selectedDisplayID = nil
    }

    /// Processes switcher keyboard navigation and window shortcuts; always swallows Cmd+Q/W/M while visible so
    /// an empty search result can never pass Cmd+Q through to terminate Zeus.
    @discardableResult
    func handleKeyDown(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        guard isVisible else { return false }
        return handleVisibleKeyDown(keyCode: keyCode, flags: flags)
    }

    @discardableResult
    func handleVisibleKeyDown(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        if keyCode == 53 { close(); return true } // Esc
        if keyCode == 123 { moveSelection(delta: -1); return true } // Left
        if keyCode == 124 { moveSelection(delta: 1); return true } // Right
        if keyCode == 125 { moveSelection(delta: entries.count > 3 ? 3 : 1); return true } // Down
        if keyCode == 126 { moveSelection(delta: entries.count > 3 ? -3 : -1); return true } // Up
        if keyCode == 48 { moveSelection(delta: flags.contains(.shift) ? -1 : 1); return true } // Tab / Shift+Tab
        if keyCode == 36 || keyCode == 76 { activateSelected(); return true } // Return / Enter
        if flags.contains(.command) && (keyCode == 12 || keyCode == 13 || keyCode == 46) {
            if entries.indices.contains(selectedIndex) {
                let item = entries[selectedIndex]
                if keyCode == 13 { closeWindow(item) } // Cmd+W
                else if keyCode == 12 { quitApp(item) } // Cmd+Q
                else if keyCode == 46 { minimizeWindow(item) } // Cmd+M
            }
            return true
        }
        return false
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

        let runningApps = NSWorkspace.shared.runningApplications
        let running = Dictionary(
            runningApps.filter { $0.processIdentifier > 0 }.map { ($0.processIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var icons: [pid_t: NSImage] = [:]
        for (pid, app) in running {
            if let icon = app.icon { icons[pid] = icon }
        }
        appIcons = icons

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
        for app in runningApps where app.activationPolicy == .regular && !app.isTerminated {
            guard app.processIdentifier > 0, app.processIdentifier != ownPID, !pidsWithWindows.contains(app.processIdentifier) else { continue }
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
                guard let self, !Task.isCancelled, self.isVisible else { return }
                for win in content.windows where windowIDs.contains(win.windowID) {
                    if Task.isCancelled || !self.isVisible { return }
                    let filter = SCContentFilter(desktopIndependentWindow: win)
                    let config = SCStreamConfiguration()
                    config.width = 240
                    config.height = 150
                    config.showsCursor = false
                    if let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                        guard !Task.isCancelled, self.isVisible else { return }
                        let image = NSImage(cgImage: cgImage, size: NSSize(width: 120, height: 75))
                        self.thumbnails[win.windowID] = image
                    }
                }
            } catch {
                // Keep icon fallback silently when ScreenCaptureKit cannot read windows.
            }
        }
    }

    private func showPanel() {
        let size = NSSize(width: 660, height: compactMode ? 336 : 420)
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
            guard let self else { return false }
            return self.handleKeyDown(keyCode: keyCode, flags: NSEvent.ModifierFlags(rawValue: flagsRaw))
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

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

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
                if !controller.query.isEmpty {
                    Button {
                        controller.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.cloudQuiet)
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
                Spacer(minLength: 8)
                Button {
                    controller.toggleCompactMode()
                } label: {
                    Text(controller.compactMode ? "Compact" : (controller.hasScreenCapture ? "Previews" : "Cards"))
                        .font(TopBarStyle.label(10, .semibold))
                        .foregroundStyle(Theme.cloudSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Toggle compact switcher layout")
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
                VStack(spacing: 8) {
                    Text("No matching windows")
                        .font(TopBarStyle.label(13, .semibold))
                        .foregroundStyle(Theme.cloudSecondary)
                    if !controller.query.isEmpty || controller.selectedDisplayID != nil {
                        Button("Reset filters") {
                            controller.resetFilters()
                        }
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(11, .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Theme.accent))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(Array(controller.entries.enumerated()), id: \.element.id) { index, entry in
                                switcherCard(entry: entry, selected: index == controller.selectedIndex)
                                    .id(entry.id)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onChange(of: controller.selectedIndex) { _, newIndex in
                        guard controller.entries.indices.contains(newIndex) else { return }
                        let targetID = controller.entries[newIndex].id
                        withAnimation(Motion.feedback(reduceMotion: Motion.reduced)) {
                            proxy.scrollTo(targetID, anchor: .center)
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                Text("Arrows Navigate")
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
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func switcherCard(entry: AppWindowSwitcherPolicy.Entry, selected: Bool) -> some View {
        Button {
            controller.activate(entry)
        } label: {
            Group {
                if controller.compactMode {
                    HStack(spacing: 9) {
                        if let icon = controller.appIcons[entry.pid] {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 26, height: 26)
                        } else {
                            Image(systemName: "macwindow")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 26, height: 26)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.appName)
                                .font(TopBarStyle.label(11.5, .bold))
                                .foregroundStyle(Theme.cloudPrimary)
                                .lineLimit(1)
                            Text(entry.windowTitle)
                                .font(TopBarStyle.label(10))
                                .foregroundStyle(Theme.cloudSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack(alignment: .topLeading) {
                            if let thumb = controller.thumbnails[entry.cgWindowID] {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(height: 82)
                                    .frame(maxWidth: .infinity)
                                    .clipped()
                            } else {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.white.opacity(0.05))
                                    .frame(height: 82)
                                    .overlay {
                                        if let icon = controller.appIcons[entry.pid] {
                                            Image(nsImage: icon)
                                                .resizable()
                                                .frame(width: 34, height: 34)
                                        } else {
                                            Image(systemName: "macwindow")
                                                .font(.system(size: 20, weight: .semibold))
                                                .foregroundStyle(Theme.accent)
                                        }
                                    }
                            }

                            HStack(spacing: 4) {
                                if let icon = controller.appIcons[entry.pid] {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 16, height: 16)
                                        .padding(2)
                                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.black.opacity(0.65)))
                                }
                                Spacer(minLength: 4)
                                Text(entry.displayName)
                                    .font(TopBarStyle.label(9, .semibold))
                                    .foregroundStyle(Theme.cloudPrimary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.black.opacity(0.65)))
                            }
                            .padding(5)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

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
                }
            }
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
        .accessibilityLabel("\(entry.appName), \(entry.windowTitle), \(entry.displayName)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
