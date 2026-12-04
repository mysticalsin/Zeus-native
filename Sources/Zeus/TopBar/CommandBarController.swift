import AppKit
import ApplicationServices
import Observation
import SwiftUI
import ZeusCore

/// One unified search field across Applications, Front-App Menu items, Spotlight files,
/// Clipboard history, Snippets, Active Listening Ports (`:3000`), Settings rows, and Quick Actions.
@MainActor
@Observable
final class CommandBarController {
    static let shared = CommandBarController()

    var query = "" {
        didSet {
            selectedIndex = 0
            refreshResults()
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix(":") {
                refreshPortsLazily()
            }
            if trimmed.count >= 2 {
                scheduleSpotlightSearch(query)
            } else {
                stopSpotlightSearch()
                spotlightItems = []
            }
        }
    }
    private(set) var results: [CommandBarEngine.Item] = []
    private(set) var selectedIndex = 0
    private(set) var isVisible = false
    private(set) var openToken = UUID()

    @ObservationIgnored private weak var topBar: TopBarModel?
    @ObservationIgnored private var panel: BorderlessKeyPanel?
    @ObservationIgnored private var host: FirstMouseHostingView<CommandBarView>?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var resignObserver: NSObjectProtocol?
    @ObservationIgnored private var baseItems: [CommandBarEngine.Item] = []
    @ObservationIgnored private var spotlightItems: [CommandBarEngine.Item] = []
    @ObservationIgnored private var metadataQuery: NSMetadataQuery?
    @ObservationIgnored private var metadataObserver: NSObjectProtocol?
    @ObservationIgnored private var frontAppPID: pid_t = 0
    @ObservationIgnored private var menuElementsByID: [String: AXUIElement] = [:]
    @ObservationIgnored private var cachedApps: [CommandBarEngine.Item]?
    @ObservationIgnored private var loadingApps = false

    func toggle(topBar: TopBarModel) {
        if isVisible {
            close()
        } else {
            open(topBar: topBar)
        }
    }

    func open(topBar: TopBarModel) {
        self.topBar = topBar
        let currentPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        if currentPID != ProcessInfo.processInfo.processIdentifier {
            frontAppPID = currentPID
        }
        query = ""
        selectedIndex = 0
        spotlightItems = []
        rebuildIndex(topBar: topBar)
        refreshResults()
        openToken = UUID()
        showPanel()
        installKeyboardMonitor()
        isVisible = true
    }

    func close() {
        isVisible = false
        stopSpotlightSearch()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        panel?.orderOut(nil)
        menuElementsByID.removeAll()
    }

    func moveSelection(delta: Int) {
        selectedIndex = CommandBarEngine.stepSelection(current: selectedIndex, delta: delta, count: results.count)
    }

    func executeSelected() {
        guard results.indices.contains(selectedIndex) else { return }
        execute(results[selectedIndex])
    }

    private func reactivatePriorApp(_ pid: pid_t) {
        guard pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return }
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    func execute(_ item: CommandBarEngine.Item) {
        let topBar = self.topBar
        let menuElement = menuElementsByID[item.id]
        let priorPID = frontAppPID
        close()
        switch item.category {
        case .application:
            let url = URL(fileURLWithPath: item.payload)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        case .file:
            NSWorkspace.shared.open(URL(fileURLWithPath: item.payload))
        case .clipboard:
            if let topBar { ScreenUtilitiesController.copyPlainString(item.payload, topBar: topBar) }
        case .snippet:
            let expanded = SnippetStore.shared.expand(trigger: item.payload) ?? item.subtitle
            if let topBar { ScreenUtilitiesController.pasteTextDirect(expanded, topBar: topBar, targetPID: priorPID) }
        case .port:
            if let pid = Int32(item.payload) {
                let stopped = MaintenanceController.shared.stopPort(pid: pid)
                topBar?.show(.hint(stopped ? "Sent stop signal to \(item.title)." : (MaintenanceController.shared.lastStatus ?? "Could not stop \(item.title).")))
            }
        case .setting:
            if let option = SettingsCatalog.all.first(where: { $0.id == item.payload }),
               let openSection = DeepLinks.openSettings {
                let targetSection = option.group == "Utilities" ? "features" : option.section.rawValue.lowercased()
                openSection(targetSection)
            } else {
                topBar?.openSettings()
            }
        case .menuItem:
            reactivatePriorApp(priorPID)
            if let element = menuElement {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    _ = AXUIElementPerformAction(element, kAXPressAction as CFString)
                }
            }
        case .action:
            runQuickAction(id: item.payload, topBar: topBar, priorPID: priorPID)
        }
    }

    private func runQuickAction(id: String, topBar: TopBarModel?, priorPID: pid_t) {
        switch id {
        case "appSwitcher":
            AppWindowSwitcherController.shared.open()
        case "ocr":
            if let topBar { ScreenUtilitiesController.shared.startRegionOCR(topBar: topBar) }
        case "color":
            if let topBar { ScreenUtilitiesController.shared.pickColor(topBar: topBar) }
        case "pastePlain":
            if let topBar { ScreenUtilitiesController.pasteWithoutFormatting(topBar: topBar, targetPID: priorPID) }
        case "fillWindow":
            reactivatePriorApp(priorPID)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                _ = TilingController.shared.fillFocusedWindow()
            }
        case "moveNextDisplay":
            reactivatePriorApp(priorPID)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                _ = MenuBarSnapWindow.moveToDisplay(delta: 1)
            }
        case "restoreWindow":
            reactivatePriorApp(priorPID)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                _ = MenuBarSnapWindow.restorePreviousFrame()
            }
        case "snapLeft", "snapRight", "snapTop", "snapBottom", "snapCenter", "snapLeftThird", "snapRightThird":
            let zone: WindowSnapZone = switch id {
            case "snapLeft": .leftHalf
            case "snapRight": .rightHalf
            case "snapTop": .topHalf
            case "snapBottom": .bottomHalf
            case "snapCenter": .center
            case "snapLeftThird": .leftThird
            default: .rightThird
            }
            reactivatePriorApp(priorPID)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                _ = MenuBarSnapWindow.snap(zone: zone)
            }
        case "cycleOutput":
            let devices = OutputDevices.all()
            if devices.count > 1, let cur = devices.firstIndex(where: \.isDefault) {
                let next = devices[(cur + 1) % devices.count]
                OutputDevices.setDefault(next.id)
                topBar?.show(.hint("Output: \(next.name)"))
            }
        case "micMute":
            SoundDeskModel.shared.toggleMicrophoneMute()
        case "quitAll":
            let count = QuickUtilitiesController.shared.quitAllApps()
            topBar?.show(.hint(count == 0 ? "No other apps to quit." : "Asked \(count) apps to quit."))
        case "cleaningLock":
            QuickUtilitiesController.shared.startCleaningLock()
        case "scratchpad":
            if let topBar { QuickUtilitiesController.shared.toggleScratchpad(topBar: topBar) }
        case "radialMenu":
            if let topBar { QuickUtilitiesController.shared.toggleRadialMenu(topBar: topBar) }
        case "cameraPreview":
            CameraPreviewController.shared.toggle()
        case "darkMode":
            QuickUtilitiesController.shared.toggleDarkMode()
        case "hiddenFiles":
            QuickUtilitiesController.shared.toggleHiddenFiles()
        case "desktopIcons":
            QuickUtilitiesController.shared.toggleDesktopIcons()
        case "keepAwake":
            if let topBar { topBar.keepAwake.toggle() }
        case "outputMute":
            QuickUtilitiesController.shared.toggleSystemOutputMute()
        case "portsRefresh":
            MaintenanceController.shared.refreshPorts()
            if let openSection = DeepLinks.openSettings {
                openSection("features")
            } else {
                topBar?.openSettings()
            }
        default:
            break
        }
    }

    private func rebuildIndex(topBar: TopBarModel) {
        var items: [CommandBarEngine.Item] = Self.builtInActions()
        if let cachedApps {
            items.append(contentsOf: cachedApps)
        } else if !loadingApps {
            loadingApps = true
            Task { @MainActor [weak self] in
                let apps = await Task.detached(priority: .userInitiated) {
                    Self.installedApplications()
                }.value
                guard let self else { return }
                self.cachedApps = apps
                self.loadingApps = false
                if self.isVisible {
                    self.baseItems.removeAll { $0.category == .application }
                    self.baseItems.append(contentsOf: apps)
                    self.refreshResults()
                }
            }
        }
        items.append(contentsOf: SnippetStore.shared.snippets.map { snippet in
            CommandBarEngine.Item(
                id: "snippet:\(snippet.trigger)",
                category: .snippet,
                title: snippet.trigger,
                subtitle: snippet.body,
                keywords: "\(snippet.trigger) \(snippet.body) snippet expand",
                symbol: snippet.pinned ? "pin.fill" : "text.insert",
                payload: snippet.trigger
            )
        })
        items.append(contentsOf: topBar.clipboard.entries.prefix(20).map { entry in
            CommandBarEngine.Item(
                id: "clip:\(entry.id.uuidString)",
                category: .clipboard,
                title: entry.preview,
                subtitle: entry.sourceApp ?? "Clipboard",
                keywords: entry.text,
                symbol: "doc.on.clipboard",
                payload: entry.text
            )
        })
        items.append(contentsOf: SettingsCatalog.all.filter(\.isShown).map { option in
            CommandBarEngine.Item(
                id: "setting:\(option.id)",
                category: .setting,
                title: option.title,
                subtitle: "\(option.section.title) > \(option.group)",
                keywords: option.note,
                symbol: "gearshape",
                payload: option.id
            )
        })
        items.append(contentsOf: MaintenanceController.shared.ports.map { port in
            CommandBarEngine.Item(
                id: "port:\(port.id)",
                category: .port,
                title: ":\(port.port) \(port.processName)",
                subtitle: "PID \(port.pid) (\(port.address)) - stop process",
                keywords: "\(port.port) \(port.processName) port kill",
                symbol: "network",
                payload: String(port.pid)
            )
        })
        if AccessibilityGate.trusted, frontAppPID > 0, frontAppPID != ProcessInfo.processInfo.processIdentifier {
            let menus = readFrontAppMenuItems(pid: frontAppPID)
            items.append(contentsOf: menus)
        }
        baseItems = items
    }

    @ObservationIgnored private var portsRefreshInFlight = false
    @ObservationIgnored private var lastPortsRefreshAt: TimeInterval = 0

    private func refreshPortsLazily() {
        let now = ProcessInfo.processInfo.systemUptime
        guard !portsRefreshInFlight, now - lastPortsRefreshAt > 3.0 else { return }
        portsRefreshInFlight = true
        lastPortsRefreshAt = now
        MaintenanceController.shared.refreshPorts { [weak self] ports in
            guard let self else { return }
            self.portsRefreshInFlight = false
            guard self.isVisible else { return }
            self.baseItems.removeAll { $0.category == .port }
            self.baseItems.append(contentsOf: ports.map { port in
                CommandBarEngine.Item(
                    id: "port:\(port.id)",
                    category: .port,
                    title: ":\(port.port) \(port.processName)",
                    subtitle: "PID \(port.pid) (\(port.address))",
                    keywords: "\(port.port) \(port.processName) port",
                    symbol: "network",
                    payload: String(port.pid)
                )
            })
            self.refreshResults()
        }
    }

    private func refreshResults() {
        results = CommandBarEngine.search(query, in: baseItems + spotlightItems, limit: 24)
        if selectedIndex >= results.count { selectedIndex = max(0, results.count - 1) }
    }

    private func scheduleSpotlightSearch(_ raw: String) {
        stopSpotlightSearch()
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.hasPrefix(":") else { return }
        let query = NSMetadataQuery()
        query.predicate = NSPredicate(format: "kMDItemDisplayName CONTAINS[cd] %@", cleaned)
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        metadataObserver = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering,
            object: query,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let query = self.metadataQuery else { return }
                query.disableUpdates()
                var hits: [CommandBarEngine.Item] = []
                let limit = min(query.resultCount, 12)
                for index in 0..<limit {
                    guard let item = query.result(at: index) as? NSMetadataItem,
                          let path = item.value(forAttribute: kMDItemPath as String) as? String else { continue }
                    let name = (item.value(forAttribute: kMDItemDisplayName as String) as? String)
                        ?? (path as NSString).lastPathComponent
                    hits.append(CommandBarEngine.Item(
                        id: "file:\(path)",
                        category: .file,
                        title: name,
                        subtitle: (path as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                        keywords: path,
                        symbol: "doc",
                        payload: path
                    ))
                }
                self.spotlightItems = hits
                self.refreshResults()
                query.stop()
            }
        }
        metadataQuery = query
        query.start()
    }

    private func stopSpotlightSearch() {
        metadataQuery?.stop()
        metadataQuery = nil
        if let metadataObserver { NotificationCenter.default.removeObserver(metadataObserver) }
        metadataObserver = nil
    }

    private func readFrontAppMenuItems(pid: pid_t) -> [CommandBarEngine.Item] {
        menuElementsByID.removeAll()
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var rawBar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &rawBar) == .success,
              let bar = rawBar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        let menuBar = bar as! AXUIElement // swiftlint:disable:this force_cast
        var collected: [CommandBarEngine.Item] = []
        collectMenuChildren(of: menuBar, trail: [], into: &collected, budget: 80)
        return collected
    }

    private func collectMenuChildren(of element: AXUIElement, trail: [String], into out: inout [CommandBarEngine.Item], budget: Int) {
        guard out.count < budget, trail.count <= 3 else { return }
        var rawChildren: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &rawChildren) == .success,
              let children = rawChildren as? [AXUIElement] else { return }
        for child in children {
            if out.count >= budget { break }
            var rawTitle: CFTypeRef?
            let title = (AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &rawTitle) == .success
                ? rawTitle as? String : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var rawSub: CFTypeRef?
            let hasSubmenu = AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &rawSub) == .success
                && ((rawSub as? [AXUIElement])?.isEmpty == false)
            if hasSubmenu {
                let nextTrail = title.isEmpty ? trail : trail + [title]
                collectMenuChildren(of: child, trail: nextTrail, into: &out, budget: budget)
            } else if !title.isEmpty, !trail.isEmpty {
                let id = "menu:\(out.count):\(title)"
                menuElementsByID[id] = child
                out.append(CommandBarEngine.Item(
                    id: id,
                    category: .menuItem,
                    title: title,
                    subtitle: trail.joined(separator: " > "),
                    keywords: trail.joined(separator: " "),
                    symbol: "menubar.rectangle",
                    payload: id
                ))
            }
        }
    }

    private func showPanel() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let size = NSSize(width: 560, height: 380)
        let origin: NSPoint
        if let frame = screen?.visibleFrame {
            origin = NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - size.height - 96)
        } else {
            origin = NSPoint(x: 200, y: 400)
        }
        let targetPanel = panel ?? makePanel(frame: NSRect(origin: origin, size: size))
        panel = targetPanel
        targetPanel.setFrame(NSRect(origin: origin, size: size), display: false)
        if host == nil {
            let hosting = FirstMouseHostingView(rootView: CommandBarView(controller: self))
            host = hosting
            targetPanel.contentView = hosting
        }
        let visibleInShare = ZeusWindowSharing.policy(
            showInScreenSharing: SettingsStore.shared.bool(ZeusScreenSharePolicy.showInSharingKey),
            meetingActive: MeetingState.active,
            teleprompterSessionHidden: false
        )
        ZeusWindowSharing.apply(to: targetPanel, visibleInShare: visibleInShare, surface: .zeusStandard)
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        NSApp.activate(ignoringOtherApps: true)
        targetPanel.makeKeyAndOrderFront(nil)
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: targetPanel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    private func makePanel(frame: NSRect) -> BorderlessKeyPanel {
        let panel = BorderlessKeyPanel(
            contentRect: frame,
            nonActivating: false,
            level: NSWindow.Level(rawValue: GlanceTopBar.windowLayer + 1)
        )
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }

    private func installKeyboardMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        guard let targetPanel = panel else { return }
        let targetWindowNumber = targetPanel.windowNumber
        keyMonitor = Self.installLocalKeys(
            targetWindowNumber: targetWindowNumber,
            onMove: { [weak self] delta in self?.moveSelection(delta: delta) },
            onReturn: { [weak self] in self?.executeSelected() },
            onEscape: { [weak self] in self?.close() }
        )
    }

    private nonisolated static func installLocalKeys(
        targetWindowNumber: Int,
        onMove: @escaping @MainActor @Sendable (Int) -> Void,
        onReturn: @escaping @MainActor @Sendable () -> Void,
        onEscape: @escaping @MainActor @Sendable () -> Void
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard targetWindowNumber > 0, event.windowNumber == targetWindowNumber else { return event }
            switch event.keyCode {
            case 125: // Down arrow
                Task { @MainActor in onMove(1) }
                return nil
            case 126: // Up arrow
                Task { @MainActor in onMove(-1) }
                return nil
            case 36, 76: // Return / Enter
                Task { @MainActor in onReturn() }
                return nil
            case 53: // Escape
                Task { @MainActor in onEscape() }
                return nil
            default:
                return event
            }
        }
    }

    private static func builtInActions() -> [CommandBarEngine.Item] {
        [
            .init(id: "act:appSwitcher", category: .action, title: "App and window switcher", subtitle: "Search and switch open windows across displays", keywords: "window app switcher tab preview", symbol: "rectangle.stack", payload: "appSwitcher"),
            .init(id: "act:ocr", category: .action, title: "Capture text (OCR)", subtitle: "Drag a screen area to copy text", keywords: "ocr screenshot text copy", symbol: "text.viewfinder", payload: "ocr"),
            .init(id: "act:color", category: .action, title: "Pick color", subtitle: "Sample any pixel as HEX, RGB, HSL, SwiftUI", keywords: "color eyedropper hex rgb", symbol: "eyedropper", payload: "color"),
            .init(id: "act:pastePlain", category: .action, title: "Paste without formatting", subtitle: "Strip styling from the clipboard and paste", keywords: "clipboard plain text paste", symbol: "doc.plaintext", payload: "pastePlain"),
            .init(id: "act:fill", category: .action, title: "Fill window (no Space)", subtitle: "Maximize the front window on this Space", keywords: "window maximize zoom fill", symbol: "arrow.up.left.and.arrow.down.right", payload: "fillWindow"),
            .init(id: "act:moveNextDisplay", category: .action, title: "Move window to next display", subtitle: "Move front window proportionally to the next screen", keywords: "window monitor screen display move", symbol: "display.2", payload: "moveNextDisplay"),
            .init(id: "act:restoreWindow", category: .action, title: "Restore previous window frame", subtitle: "Undo the last window snap or move", keywords: "window undo restore previous position", symbol: "arrow.uturn.backward", payload: "restoreWindow"),
            .init(id: "act:snapLeft", category: .action, title: "Snap window left half", subtitle: "Place front window on left half of screen", keywords: "window tile snap left", symbol: "rectangle.lefthalf.filled", payload: "snapLeft"),
            .init(id: "act:snapRight", category: .action, title: "Snap window right half", subtitle: "Place front window on right half of screen", keywords: "window tile snap right", symbol: "rectangle.righthalf.filled", payload: "snapRight"),
            .init(id: "act:snapTop", category: .action, title: "Snap window top half", subtitle: "Place front window on top half of screen", keywords: "window tile snap top", symbol: "rectangle.tophalf.filled", payload: "snapTop"),
            .init(id: "act:snapBottom", category: .action, title: "Snap window bottom half", subtitle: "Place front window on bottom half of screen", keywords: "window tile snap bottom", symbol: "rectangle.bottomhalf.filled", payload: "snapBottom"),
            .init(id: "act:snapCenter", category: .action, title: "Center window", subtitle: "Center front window on the current display", keywords: "window tile snap center", symbol: "rectangle.center.inset.filled", payload: "snapCenter"),
            .init(id: "act:snapLeftThird", category: .action, title: "Snap window left third", subtitle: "Place front window in left third", keywords: "window tile snap third", symbol: "rectangle.split.3x1", payload: "snapLeftThird"),
            .init(id: "act:snapRightThird", category: .action, title: "Snap window right third", subtitle: "Place front window in right third", keywords: "window tile snap third", symbol: "rectangle.split.3x1", payload: "snapRightThird"),
            .init(id: "act:cycleOutput", category: .action, title: "Cycle audio output", subtitle: "Switch to the next available output device", keywords: "audio sound speaker output switch", symbol: "speaker.wave.2", payload: "cycleOutput"),
            .init(id: "act:micMute", category: .action, title: "Toggle microphone mute", subtitle: "Mute or unmute the default input", keywords: "mic mute unmute sound", symbol: "mic.slash", payload: "micMute"),
            .init(id: "act:scratchpad", category: .action, title: "Scratchpad", subtitle: "Quick note synced with Home", keywords: "note scratchpad memo", symbol: "square.and.pencil", payload: "scratchpad"),
            .init(id: "act:radial", category: .action, title: "Radial menu", subtitle: "Quick action wheel around the pointer", keywords: "radial wheel quick actions", symbol: "circle.grid.cross", payload: "radialMenu"),
            .init(id: "act:camera", category: .action, title: "Camera preview", subtitle: "Mirror check before a call", keywords: "camera webcam mirror preview", symbol: "camera", payload: "cameraPreview"),
            .init(id: "act:cleanLock", category: .action, title: "Cleaning lock", subtitle: "Lock keyboard and mouse while wiping (hold Esc 2 s)", keywords: "clean keyboard lock wipe", symbol: "lock.rectangle", payload: "cleaningLock"),
            .init(id: "act:quitAll", category: .action, title: "Quit all apps", subtitle: "Ask non-protected apps to quit cleanly", keywords: "quit close all apps", symbol: "power", payload: "quitAll"),
            .init(id: "act:darkMode", category: .action, title: "Toggle Dark Mode", subtitle: "Switch macOS appearance", keywords: "dark light appearance theme", symbol: "moon.fill", payload: "darkMode"),
            .init(id: "act:hidden", category: .action, title: "Toggle hidden files in Finder", subtitle: "Show or hide dotfiles", keywords: "finder hidden dotfiles", symbol: "eye", payload: "hiddenFiles"),
            .init(id: "act:desktop", category: .action, title: "Toggle Desktop icons", subtitle: "Hide or show icons on Desktop", keywords: "desktop icons hide clean", symbol: "menubar.dock.rectangle", payload: "desktopIcons"),
            .init(id: "act:awake", category: .action, title: "Toggle Keep Awake", subtitle: "Keep Mac awake", keywords: "insomnia awake caffeine", symbol: "cup.and.saucer", payload: "keepAwake"),
            .init(id: "act:muteOut", category: .action, title: "Toggle output mute", subtitle: "Mute or unmute speakers", keywords: "volume speaker mute", symbol: "speaker.slash", payload: "outputMute"),
            .init(id: "act:ports", category: .action, title: "Scan listening ports", subtitle: "Inspect active TCP ports in Features", keywords: "ports lsof network kill listen", symbol: "network", payload: "portsRefresh"),
        ]
    }

    private nonisolated static func installedApplications() -> [CommandBarEngine.Item] {
        let roots = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
        let fm = FileManager.default
        var items: [CommandBarEngine.Item] = []
        var seen = Set<String>()
        for dir in roots {
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for entry in names where entry.hasSuffix(".app") {
                let path = (dir as NSString).appendingPathComponent(entry)
                let title = (entry as NSString).deletingPathExtension
                guard seen.insert(title.lowercased()).inserted else { continue }
                items.append(CommandBarEngine.Item(
                    id: "app:\(path)",
                    category: .application,
                    title: title,
                    subtitle: dir,
                    keywords: entry,
                    symbol: "app.fill",
                    payload: path
                ))
            }
        }
        return items
    }
}

private struct CommandBarView: View {
    let controller: CommandBarController
    @FocusState private var queryFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.cloudSecondary)
                TextField("Search apps, menus, files, snippets, clipboard, :ports, actions...", text: Binding(
                    get: { controller.query },
                    set: { controller.query = $0 }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.cloudPrimary)
                .focused($queryFocused)
                .accessibilityLabel("Zeus command search")
                Button {
                    controller.close()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.cloudQuiet)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close search")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .onAppear { queryFocused = true }
            .onChange(of: controller.openToken) { _, _ in queryFocused = true }

            Divider().overlay(Color.white.opacity(0.1))

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(controller.results.enumerated()), id: \.element.id) { index, item in
                            let selected = index == controller.selectedIndex
                            Button {
                                controller.execute(item)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.symbol)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(selected ? Theme.accent : Theme.cloudSecondary)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(TopBarStyle.label(12.5, .semibold))
                                            .foregroundStyle(Theme.cloudPrimary)
                                            .lineLimit(1)
                                        if !item.subtitle.isEmpty {
                                            Text(item.subtitle)
                                                .font(TopBarStyle.label(10.5))
                                                .foregroundStyle(Theme.cloudQuiet)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    Text(item.category.label)
                                        .font(TopBarStyle.label(10, .medium))
                                        .foregroundStyle(Theme.cloudQuiet)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.white.opacity(0.08)))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? Color.white.opacity(0.12) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(index)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: controller.selectedIndex) { _, next in
                    proxy.scrollTo(next, anchor: .center)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.94))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
