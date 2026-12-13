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
    private(set) var snippetsOnly = false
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
    @ObservationIgnored private var menuScanGeneration: UInt64 = 0
    @ObservationIgnored private var menuScanTask: Task<Void, Never>?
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
        openInternal(topBar: topBar, snippetsOnly: false)
    }

    func openSnippets(topBar: TopBarModel) {
        openInternal(topBar: topBar, snippetsOnly: true)
    }

    private func openInternal(topBar: TopBarModel, snippetsOnly: Bool) {
        self.topBar = topBar
        self.snippetsOnly = snippetsOnly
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
        snippetsOnly = false
        stopSpotlightSearch()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        panel?.orderOut(nil)
        menuScanGeneration &+= 1
        menuScanTask?.cancel()
        menuScanTask = nil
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
        case .calculator:
            if let topBar { ScreenUtilitiesController.copyPlainString(item.payload, topBar: topBar) }
        case .window:
            if let pid = pid_t(item.payload), pid > 0 {
                NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
                if AccessibilityGate.trusted {
                    Self.raiseWindow(pid: pid, title: item.title)
                }
            }
        case .emoji:
            if let topBar { ScreenUtilitiesController.pasteTextDirect(item.payload, topBar: topBar, targetPID: priorPID) }
        case .script:
            runSavedScript(id: item.payload, topBar: topBar)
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
                let alert = NSAlert()
                alert.messageText = "Stop \(item.title)?"
                alert.informativeText = "Send SIGTERM to process PID \(pid), or inspect all listeners in Port Manager."
                alert.addButton(withTitle: "Stop Process")
                alert.addButton(withTitle: "Open Port Manager")
                alert.addButton(withTitle: "Cancel")
                NSApp.activate(ignoringOtherApps: true)
                let response = alert.runModal()
                if response == .alertFirstButtonReturn {
                    let stopped = MaintenanceController.shared.stopPort(pid: pid)
                    topBar?.show(.hint(stopped ? "Sent stop signal to \(item.title)." : (MaintenanceController.shared.lastStatus ?? "Could not stop \(item.title).")))
                } else if response == .alertSecondButtonReturn {
                    MaintenanceController.shared.openWindow(tab: .ports)
                    MaintenanceController.shared.refreshPorts()
                }
            }
        case .setting:
            if let option = SettingsCatalog.all.first(where: { $0.id == item.payload }),
               let openSection = DeepLinks.openSettings {
                let targetSection: String
                if option.id.hasPrefix("privacy.") {
                    targetSection = "privacy"
                } else if option.id.hasPrefix("beamer.") {
                    targetSection = "beamer"
                } else if option.id.hasPrefix("about.") {
                    targetSection = "about"
                } else if option.id == "fastPath.enabled" {
                    targetSection = "engine"
                } else if option.id == "dictation.engine" {
                    targetSection = "murmure"
                } else if option.id == "insomnia.lidClosed" {
                    targetSection = "insomnia"
                } else if option.id == "keepAwake.whileMusic" {
                    targetSection = "general"
                } else if option.group == "Utilities" || option.section == .agents || option.section == .teleprompter {
                    targetSection = "features"
                } else {
                    targetSection = option.section.rawValue.lowercased()
                }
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
        case "quickPanel":
            if let topBar { QuickPanelController.shared.open(topBar: topBar) }
        case "floatingShelf":
            if let topBar { FloatingShelfController.shared.open(topBar: topBar) }
        case "quickToggles":
            if let topBar { QuickUtilitiesController.shared.openQuickToggles(topBar: topBar) }
        case "quitApps":
            if let topBar { QuickUtilitiesController.shared.openQuitApps(topBar: topBar) }
        case "ejectDisks":
            QuickUtilitiesController.shared.ejectExternalDisks { msg in topBar?.show(.hint(msg)) }
        case "emptyTrash":
            QuickUtilitiesController.shared.emptyTrashConfirmed { msg in topBar?.show(.hint(msg)) }
        case "lockScreen":
            QuickUtilitiesController.shared.lockScreen()
        case "appSwitcher":
            AppWindowSwitcherController.shared.open()
        case "captureSelector":
            if let topBar { CaptureEditorController.shared.openSelector(topBar: topBar) }
        case "screenshotArea":
            if let topBar { CaptureEditorController.shared.startAreaScreenshot(topBar: topBar) }
        case "screenshotWindow":
            if let topBar { CaptureEditorController.shared.startWindowScreenshot(topBar: topBar) }
        case "screenshotScreen":
            if let topBar { Task { await CaptureEditorController.shared.captureFullScreen(topBar: topBar) } }
        case "screenshotScrolling":
            if let topBar { CaptureEditorController.shared.startScrollingScreenshot(topBar: topBar) }
        case "ocr":
            if let topBar { ScreenUtilitiesController.shared.startRegionOCR(topBar: topBar) }
        case "qrScan":
            if let topBar { ScreenUtilitiesController.shared.startQRScan(topBar: topBar) }
        case "color":
            if let topBar { ScreenUtilitiesController.shared.pickColor(topBar: topBar) }
        case "colorHistory":
            if let topBar { ScreenUtilitiesController.shared.openColorHUD(topBar: topBar) }
        case "mediaTools":
            if let topBar { MediaToolsController.shared.open(topBar: topBar) }
        case "pastePlain":
            if let topBar { ScreenUtilitiesController.pasteWithoutFormatting(topBar: topBar, targetPID: priorPID) }
        case "cleanClipboardURL":
            let board = NSPasteboard.general
            if let raw = board.string(forType: .string), let cleaned = LinkClean.cleaned(raw) {
                if cleaned == LinkCleanBlankBox.trimmedLine(raw) {
                    topBar?.show(.hint("Clipboard URL is already clean."))
                } else {
                    topBar?.suppressClipboardReceipt = true
                    board.clearContents()
                    board.setString(cleaned, forType: .string)
                    topBar?.show(.hint("Cleaned tracking parameters from URL."))
                }
            } else {
                topBar?.show(.hint("No http or https URL on clipboard."))
            }
        case "finderNewFile":
            if SettingsStore.shared.bool(FinderNewFilePolicy.settingID) {
                if let topBar { FinderUtilityController.shared.openNewFilePicker(topBar: topBar) }
            } else {
                topBar?.show(.hint("Enable Finder New File templates in Settings > Features."))
            }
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
        case "movePrevDisplay":
            reactivatePriorApp(priorPID)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                _ = MenuBarSnapWindow.moveToDisplay(delta: -1)
            }
        case "restoreWindow":
            reactivatePriorApp(priorPID)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                _ = MenuBarSnapWindow.restorePreviousFrame()
            }
        case "snapLeft", "snapRight", "snapTop", "snapBottom", "snapCenter",
             "snapTopLeft", "snapTopRight", "snapBottomLeft", "snapBottomRight",
             "snapLeftThird", "snapCenterThird", "snapRightThird":
            let zone: WindowSnapZone = switch id {
            case "snapLeft": .leftHalf
            case "snapRight": .rightHalf
            case "snapTop": .topHalf
            case "snapBottom": .bottomHalf
            case "snapCenter": .center
            case "snapTopLeft": .topLeft
            case "snapTopRight": .topRight
            case "snapBottomLeft": .bottomLeft
            case "snapBottomRight": .bottomRight
            case "snapLeftThird": .leftThird
            case "snapCenterThird": .centerThird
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
        case "portsRefresh", "portManager":
            MaintenanceController.shared.openWindow(tab: .ports)
            MaintenanceController.shared.refreshPorts()
        case "appUpdater":
            MaintenanceController.shared.openWindow(tab: .updates)
            MaintenanceController.shared.checkInstalledAppUpdates()
        case "appCleaner":
            MaintenanceController.shared.openWindow(tab: .cleaner)
            MaintenanceController.shared.scanCleanerCandidates()
        case "messagingDownloads":
            MaintenanceController.shared.openWindow(tab: .messages)
            MaintenanceController.shared.scanMessagingDownloads()
        case "appUninstaller":
            MaintenanceController.shared.openWindow(tab: .uninstaller)
            MaintenanceController.shared.refreshInstalledApps()
        case "homebrewManager":
            MaintenanceController.shared.openWindow(tab: .homebrew)
            MaintenanceController.shared.checkHomebrew()
        case "processKiller":
            MaintenanceController.shared.openWindow(tab: .processes)
            MaintenanceController.shared.refreshProcesses()
        case "nextWallpaper":
            _ = WallpaperController.shared.nextWallpaper(topBar: topBar)
        case "connectedDevices":
            ConnectedDevicesSampler.shared.refresh()
            if let notch = NotchControllerBridge.controller {
                topBar?.selectedTab = .machine
                notch.show(.panel)
            }
        case "watchRegion":
            if let topBar {
                NotchWatchController.shared.startRegionSelection(topBar: topBar)
            }
        case "stopWatchRegion":
            NotchWatchController.shared.stopWatching()
            topBar?.show(.hint("Stopped Region Watch."))
        default:
            break
        }
    }

    func runSavedScript(id: String, topBar: TopBarModel?) {
        guard let script = savedScripts().first(where: { $0.id.uuidString == id }) else { return }
        if script.requiresConfirmation {
            let alert = NSAlert()
            alert.messageText = "Run \"\(script.name)\"?"
            alert.informativeText = script.command
            alert.addButton(withTitle: "Run")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let cmd = script.command
        let name = script.name
        Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", cmd]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let status: Int32 = await withCheckedContinuation { cont in
                process.terminationHandler = { p in cont.resume(returning: p.terminationStatus) }
                do { try process.run() } catch {
                    process.terminationHandler = nil
                    cont.resume(returning: -1)
                }
            }
            await MainActor.run {
                topBar?.show(.hint(status == 0 ? "Ran \(name)." : "\(name) exited with \(status)."))
            }
        }
    }

    private static var savedScriptsURL: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("saved-scripts.json")
    }

    func savedScripts() -> [CommandBarEngine.SavedScript] {
        guard let data = try? Data(contentsOf: Self.savedScriptsURL),
              let list = try? JSONDecoder().decode([CommandBarEngine.SavedScript].self, from: data) else { return [] }
        return list
    }

    func saveScript(name: String, command: String, requiresConfirmation: Bool = true) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedCmd.isEmpty else { return }
        var current = savedScripts()
        current.removeAll { $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame }
        current.append(CommandBarEngine.SavedScript(name: trimmedName, command: trimmedCmd, requiresConfirmation: requiresConfirmation))
        guard let data = try? JSONEncoder().encode(current) else { return }
        TopBarServices.writeOwnerOnlyAtomic(data, to: Self.savedScriptsURL)
    }

    func deleteScript(id: UUID) {
        var current = savedScripts()
        current.removeAll { $0.id == id }
        if let data = try? JSONEncoder().encode(current) {
            TopBarServices.writeOwnerOnlyAtomic(data, to: Self.savedScriptsURL)
        }
    }

    private static func raiseWindow(pid: pid_t, title: String) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var rawWins: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &rawWins) == .success,
              let wins = rawWins as? [AXUIElement] else { return }
        for win in wins {
            var rawTitle: CFTypeRef?
            let winTitle = (AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &rawTitle) == .success
                ? rawTitle as? String : nil) ?? ""
            if winTitle == title {
                _ = AXUIElementPerformAction(win, kAXRaiseAction as CFString)
                break
            }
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
                keywords: String(entry.text.prefix(512)),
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
        items.append(contentsOf: Self.openWindowItems())
        items.append(contentsOf: savedScripts().map { script in
            CommandBarEngine.Item(
                id: "script:\(script.id.uuidString)",
                category: .script,
                title: script.name,
                subtitle: script.command,
                keywords: "\(script.name) \(script.command) script shell",
                symbol: "terminal",
                payload: script.id.uuidString
            )
        })
        baseItems = items
        menuElementsByID.removeAll()
        menuScanGeneration &+= 1
        menuScanTask?.cancel()
        menuScanTask = nil
        if AccessibilityGate.trusted, frontAppPID > 0, frontAppPID != ProcessInfo.processInfo.processIdentifier {
            let pid = frontAppPID
            let gen = menuScanGeneration
            menuScanTask = Task { @MainActor [weak self] in
                let found = await Task.detached(priority: .userInitiated) {
                    Self.readFrontAppMenuItemsOffMain(pid: pid)
                }.value
                guard !Task.isCancelled, let self, self.menuScanGeneration == gen, self.isVisible else { return }
                for entry in found {
                    self.menuElementsByID[entry.item.id] = entry.element.raw
                }
                self.baseItems.append(contentsOf: found.map(\.item))
                self.refreshResults()
            }
        }
    }

    private static func openWindowItems() -> [CommandBarEngine.Item] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var out: [CommandBarEngine.Item] = []
        var seen = Set<String>()
        for entry in list {
            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            guard layer == 0,
                  let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ownPID,
                  let owner = entry[kCGWindowOwnerName as String] as? String, !owner.isEmpty else { continue }
            let rawTitle = (entry[kCGWindowName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = rawTitle.isEmpty ? owner : rawTitle
            let dedupKey = "\(pid):\(title)"
            guard seen.insert(dedupKey).inserted else { continue }
            out.append(CommandBarEngine.Item(
                id: "win:\(dedupKey)",
                category: .window,
                title: title,
                subtitle: owner,
                keywords: "\(owner) \(title) window switch",
                symbol: "macwindow",
                payload: String(pid)
            ))
            if out.count >= 40 { break }
        }
        return out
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
                    subtitle: "PID \(port.pid) (\(port.address)) - stop process",
                    keywords: "\(port.port) \(port.processName) port kill",
                    symbol: "network",
                    payload: String(port.pid)
                )
            })
            self.refreshResults()
        }
    }

    private func refreshResults() {
        if snippetsOnly {
            let snippetItems = baseItems.filter { $0.category == .snippet }
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                results = Array(snippetItems.prefix(24))
            } else {
                results = CommandBarEngine.search(trimmed, in: snippetItems, limit: 24)
            }
            if selectedIndex >= results.count { selectedIndex = max(0, results.count - 1) }
            return
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var dynamic: [CommandBarEngine.Item] = []
        if !trimmed.isEmpty, let calc = ZeusRustToolsBridge.evaluateQuery(trimmed) {
            dynamic.append(CommandBarEngine.Item(
                id: "calc:\(calc.formatted)",
                category: .calculator,
                title: calc.formatted,
                subtitle: "\(calc.detail) (Enter to copy)",
                keywords: trimmed,
                symbol: "equal.circle.fill",
                payload: calc.formatted
            ))
        }
        let lower = trimmed.lowercased()
        let wantsEmoji = lower == "emoji" || lower.hasPrefix("emoji ")
            || (trimmed.hasPrefix(":") && trimmed.count >= 2 && !trimmed.dropFirst().allSatisfy(\.isNumber))
        if wantsEmoji {
            let emojiHits = ZeusRustToolsBridge.searchEmoji(trimmed, limit: 8)
            for hit in emojiHits {
                dynamic.append(CommandBarEngine.Item(
                    id: "emoji:\(hit.id)",
                    category: .emoji,
                    title: "\(hit.glyph) \(hit.name)",
                    subtitle: "\(hit.category) (Enter to paste)",
                    keywords: "\(trimmed) \(hit.name) \(hit.category) emoji",
                    symbol: "face.smiling",
                    payload: hit.glyph
                ))
            }
        }
        let baseHits = CommandBarEngine.search(query, in: baseItems + spotlightItems, limit: 24)
        results = Array((dynamic + baseHits).prefix(24))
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

    private struct SendableAXMenuElement: @unchecked Sendable {
        let raw: AXUIElement
    }

    private nonisolated static func readFrontAppMenuItemsOffMain(pid: pid_t) -> [(item: CommandBarEngine.Item, element: SendableAXMenuElement)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var rawBar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &rawBar) == .success,
              let bar = rawBar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        let menuBar = bar as! AXUIElement // swiftlint:disable:this force_cast
        var rawChildren: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &rawChildren) == .success,
              let rootChildren = rawChildren as? [AXUIElement] else { return [] }
        var collected: [(item: CommandBarEngine.Item, element: SendableAXMenuElement)] = []
        collectMenuChildren(rootChildren, trail: [], into: &collected, budget: 80)
        return collected
    }

    private nonisolated static func collectMenuChildren(
        _ children: [AXUIElement],
        trail: [String],
        into out: inout [(item: CommandBarEngine.Item, element: SendableAXMenuElement)],
        budget: Int
    ) {
        guard out.count < budget, trail.count <= 3 else { return }
        for child in children {
            if out.count >= budget { break }
            var rawTitle: CFTypeRef?
            let title = (AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &rawTitle) == .success
                ? rawTitle as? String : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var rawSub: CFTypeRef?
            let subChildren = (AXUIElementCopyAttributeValue(child, kAXChildrenAttribute as CFString, &rawSub) == .success
                ? rawSub as? [AXUIElement] : nil) ?? []
            if !subChildren.isEmpty {
                let nextTrail = title.isEmpty ? trail : trail + [title]
                collectMenuChildren(subChildren, trail: nextTrail, into: &out, budget: budget)
            } else if !title.isEmpty, !trail.isEmpty {
                let id = "menu:\(out.count):\(title)"
                let item = CommandBarEngine.Item(
                    id: id,
                    category: .menuItem,
                    title: title,
                    subtitle: trail.joined(separator: " > "),
                    keywords: trail.joined(separator: " "),
                    symbol: "menubar.rectangle",
                    payload: id
                )
                out.append((item, SendableAXMenuElement(raw: child)))
            }
        }
    }

    private func showPanel() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let size = NSSize(width: 560, height: 392)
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
            let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if mods == .control {
                if event.keyCode == 45 { // Ctrl+N
                    MainActor.assumeIsolated { onMove(1) }
                    return nil
                }
                if event.keyCode == 35 { // Ctrl+P
                    MainActor.assumeIsolated { onMove(-1) }
                    return nil
                }
            }
            switch event.keyCode {
            case 125: // Down arrow
                MainActor.assumeIsolated { onMove(1) }
                return nil
            case 126: // Up arrow
                MainActor.assumeIsolated { onMove(-1) }
                return nil
            case 48: // Tab / Shift+Tab
                let step = event.modifierFlags.contains(.shift) ? -1 : 1
                MainActor.assumeIsolated { onMove(step) }
                return nil
            case 36, 76: // Return / Enter
                MainActor.assumeIsolated { onReturn() }
                return nil
            case 53: // Escape
                MainActor.assumeIsolated { onEscape() }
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
            .init(id: "act:cleanClipboardURL", category: .action, title: "Clean Clipboard URL", subtitle: "Strip tracking parameters and unwrap redirects on the clipboard link", keywords: "url link clean tracking utm redirect clipboard", symbol: "link.badge.plus", payload: "cleanClipboardURL"),
            .init(id: "act:finderNewFile", category: .action, title: "New File in Finder", subtitle: "Create a file from a template in the active Finder folder", keywords: "finder new file create template markdown text swift python", symbol: "doc.badge.plus", payload: "finderNewFile"),
            .init(id: "act:fill", category: .action, title: "Fill window (no Space)", subtitle: "Maximize the front window on this Space", keywords: "window maximize zoom fill", symbol: "arrow.up.left.and.arrow.down.right", payload: "fillWindow"),
            .init(id: "act:moveNextDisplay", category: .action, title: "Move window to next display", subtitle: "Move front window proportionally to the next screen", keywords: "window monitor screen display move next", symbol: "display.2", payload: "moveNextDisplay"),
            .init(id: "act:movePrevDisplay", category: .action, title: "Move window to previous display", subtitle: "Move front window proportionally to the previous screen", keywords: "window monitor screen display move previous", symbol: "display.2", payload: "movePrevDisplay"),
            .init(id: "act:restoreWindow", category: .action, title: "Restore previous window frame", subtitle: "Undo the last window snap or move", keywords: "window undo restore previous position", symbol: "arrow.uturn.backward", payload: "restoreWindow"),
            .init(id: "act:snapLeft", category: .action, title: "Snap window left half", subtitle: "Place front window on left half of screen", keywords: "window tile snap left", symbol: "rectangle.lefthalf.filled", payload: "snapLeft"),
            .init(id: "act:snapRight", category: .action, title: "Snap window right half", subtitle: "Place front window on right half of screen", keywords: "window tile snap right", symbol: "rectangle.righthalf.filled", payload: "snapRight"),
            .init(id: "act:snapTop", category: .action, title: "Snap window top half", subtitle: "Place front window on top half of screen", keywords: "window tile snap top", symbol: "rectangle.tophalf.filled", payload: "snapTop"),
            .init(id: "act:snapBottom", category: .action, title: "Snap window bottom half", subtitle: "Place front window on bottom half of screen", keywords: "window tile snap bottom", symbol: "rectangle.bottomhalf.filled", payload: "snapBottom"),
            .init(id: "act:snapCenter", category: .action, title: "Center window", subtitle: "Center front window on the current display", keywords: "window tile snap center", symbol: "rectangle.center.inset.filled", payload: "snapCenter"),
            .init(id: "act:snapTopLeft", category: .action, title: "Snap window top-left quarter", subtitle: "Place front window in top-left quarter", keywords: "window tile snap quarter top left", symbol: "rectangle.inset.topleft.filled", payload: "snapTopLeft"),
            .init(id: "act:snapTopRight", category: .action, title: "Snap window top-right quarter", subtitle: "Place front window in top-right quarter", keywords: "window tile snap quarter top right", symbol: "rectangle.inset.topright.filled", payload: "snapTopRight"),
            .init(id: "act:snapBottomLeft", category: .action, title: "Snap window bottom-left quarter", subtitle: "Place front window in bottom-left quarter", keywords: "window tile snap quarter bottom left", symbol: "rectangle.inset.bottomleft.filled", payload: "snapBottomLeft"),
            .init(id: "act:snapBottomRight", category: .action, title: "Snap window bottom-right quarter", subtitle: "Place front window in bottom-right quarter", keywords: "window tile snap quarter bottom right", symbol: "rectangle.inset.bottomright.filled", payload: "snapBottomRight"),
            .init(id: "act:snapLeftThird", category: .action, title: "Snap window left third", subtitle: "Place front window in left third", keywords: "window tile snap third", symbol: "rectangle.split.3x1", payload: "snapLeftThird"),
            .init(id: "act:snapCenterThird", category: .action, title: "Snap window center third", subtitle: "Place front window in center third", keywords: "window tile snap third center", symbol: "rectangle.split.3x1", payload: "snapCenterThird"),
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
            .init(id: "act:quickPanel", category: .action, title: "Quick Panel", subtitle: "Open favorites utility palette", keywords: "quick panel palette tools favorites", symbol: "bolt.square", payload: "quickPanel"),
            .init(id: "act:floatingShelf", category: .action, title: "Floating Drop Shelf", subtitle: "Near-cursor file, text, and link tray", keywords: "shelf drop tray park share", symbol: "tray.and.arrow.down", payload: "floatingShelf"),
            .init(id: "act:quickToggles", category: .action, title: "Quick Toggles", subtitle: "Dark mode, hidden files, icons, mute, disks, Trash, lock", keywords: "toggles quick dark hidden desktop eject trash lock", symbol: "switch.2", payload: "quickToggles"),
            .init(id: "act:quitApps", category: .action, title: "Quit Apps Manager", subtitle: "Quit individual apps, keep frontmost, or manage exclusions", keywords: "quit apps list close exclusions", symbol: "xmark.app", payload: "quitApps"),
            .init(id: "act:ejectDisks", category: .action, title: "Eject external disks", subtitle: "Safely unmount removable volumes", keywords: "eject unmount usb disk drive", symbol: "eject.fill", payload: "ejectDisks"),
            .init(id: "act:emptyTrash", category: .action, title: "Empty Trash", subtitle: "Ask before emptying Trash", keywords: "trash empty delete bin", symbol: "trash", payload: "emptyTrash"),
            .init(id: "act:lockScreen", category: .action, title: "Lock screen", subtitle: "Lock this Mac right now", keywords: "lock screen sleep security", symbol: "lock.fill", payload: "lockScreen"),
            .init(id: "act:captureSelector", category: .action, title: "Screen Capture Selector", subtitle: "Screenshot area, window, screen, scrolling, record area, OCR, QR, color", keywords: "capture screenshot selector record ocr qr color", symbol: "viewfinder", payload: "captureSelector"),
            .init(id: "act:screenshotArea", category: .action, title: "Screenshot Area", subtitle: "Capture a region and open Screenshot Editor", keywords: "screenshot area capture annotate editor", symbol: "rectangle.dashed", payload: "screenshotArea"),
            .init(id: "act:screenshotWindow", category: .action, title: "Screenshot Window", subtitle: "Capture a window and open Screenshot Editor", keywords: "screenshot window capture editor", symbol: "macwindow", payload: "screenshotWindow"),
            .init(id: "act:screenshotScreen", category: .action, title: "Screenshot Full Screen", subtitle: "Capture the display under the pointer", keywords: "screenshot full screen display capture", symbol: "display", payload: "screenshotScreen"),
            .init(id: "act:screenshotScrolling", category: .action, title: "Scrolling Screenshot", subtitle: "Capture and stitch a scrolling area", keywords: "scrolling screenshot stitch long capture", symbol: "arrow.up.and.down.text.horizontal", payload: "screenshotScrolling"),
            .init(id: "act:qrScan", category: .action, title: "Scan QR Code", subtitle: "Decode a QR code from the screen and confirm before opening links", keywords: "qr barcode scan code screen", symbol: "qrcode.viewfinder", payload: "qrScan"),
            .init(id: "act:colorHistory", category: .action, title: "Color History Swatches", subtitle: "View and copy recently sampled colors", keywords: "color picker swatch hex rgb history", symbol: "paintpalette", payload: "colorHistory"),
            .init(id: "act:mediaTools", category: .action, title: "Local Media Tools", subtitle: "Video compress & trim, batch image convert, GIF maker, image & PDF OCR", keywords: "media video compress trim image convert resize gif pdf ocr", symbol: "film.stack", payload: "mediaTools"),
            .init(id: "act:appUpdater", category: .action, title: "App Updater", subtitle: "Check Mac App Store, Homebrew, Sparkle, and GitHub Releases", keywords: "app update updater sparkle homebrew mas github", symbol: "arrow.down.circle", payload: "appUpdater"),
            .init(id: "act:appCleaner", category: .action, title: "Cleaner", subtitle: "Inspect caches, logs, and orphaned containers before moving to Trash", keywords: "cleaner cache logs orphan containers trash", symbol: "sparkles", payload: "appCleaner"),
            .init(id: "act:messagingDownloads", category: .action, title: "Messaging Downloads", subtitle: "Review attachments from Messages, WhatsApp, Telegram, Slack, Discord", keywords: "messaging downloads attachments whatsapp telegram slack discord", symbol: "message", payload: "messagingDownloads"),
            .init(id: "act:appUninstaller", category: .action, title: "App Uninstaller", subtitle: "Browse installed apps and preview ~/Library leftovers before Trash", keywords: "uninstall app remove leftovers trash", symbol: "trash", payload: "appUninstaller"),
            .init(id: "act:homebrewManager", category: .action, title: "Homebrew Manager", subtitle: "Search, install, upgrade, and uninstall Homebrew formulae and casks", keywords: "homebrew brew cask formula install upgrade", symbol: "shippingbox", payload: "homebrewManager"),
            .init(id: "act:ports", category: .action, title: "Port Manager", subtitle: "Search active TCP and UDP listeners, stop or force quit", keywords: "ports tcp udp lsof network kill listen", symbol: "network", payload: "portManager"),
            .init(id: "act:processes", category: .action, title: "Process Killer", subtitle: "Search running processes by CPU or memory, stop or force kill", keywords: "process killer cpu memory pid sigterm sigkill activity", symbol: "cpu", payload: "processKiller"),
            .init(id: "act:nextWallpaper", category: .action, title: "Next Wallpaper", subtitle: "Advance desktop wallpaper from your configured folder", keywords: "wallpaper desktop background rotate image", symbol: "photo.on.rectangle.angled", payload: "nextWallpaper"),
            .init(id: "act:connectedDevices", category: .action, title: "Connected Devices", subtitle: "Inspect Bluetooth batteries, USB, Thunderbolt, and audio peripherals", keywords: "devices bluetooth usb thunderbolt battery accessories", symbol: "cable.connector", payload: "connectedDevices"),
            .init(id: "act:watchRegion", category: .action, title: "Watch Screen Region", subtitle: "Monitor any screen region for change, settle, text, or number threshold", keywords: "watch region monitor notch alert ocr changes settles", symbol: "viewfinder", payload: "watchRegion"),
            .init(id: "act:stopWatchRegion", category: .action, title: "Stop Region Watch", subtitle: "Cancel the active Notch Screen Region Watch", keywords: "stop cancel watch region monitor", symbol: "stop.circle", payload: "stopWatchRegion"),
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
    @State private var hoveredIndex: Int?

    var body: some View {
        VStack(spacing: 0) {
            searchHeader
            Divider().overlay(Color.white.opacity(0.1))
            if controller.results.isEmpty {
                emptyResultsView
            } else {
                resultsList
            }
            Divider().overlay(Color.white.opacity(0.08))
            footerLegend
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
        .preferredColorScheme(.dark)
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: controller.snippetsOnly ? "text.insert" : "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.cloudSecondary)
            TextField(
                controller.snippetsOnly
                    ? "Search text snippets to insert…"
                    : "Search apps, actions, math, emoji, files, :ports…",
                text: Binding(
                    get: { controller.query },
                    set: { controller.query = $0 }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Theme.cloudPrimary)
            .focused($queryFocused)
            .accessibilityLabel("Zeus command search")
            Button {
                if !controller.query.isEmpty {
                    controller.query = ""
                    queryFocused = true
                } else {
                    controller.close()
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.cloudQuiet)
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(controller.query.isEmpty ? "Close search" : "Clear search")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .onAppear { queryFocused = true }
        .onChange(of: controller.openToken) { _, _ in
            hoveredIndex = nil
            queryFocused = true
        }
    }

    private var emptyResultsView: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(Theme.cloudQuiet)
            Text("No matches for \"\(controller.query)\"")
                .font(TopBarStyle.label(12))
                .foregroundStyle(Theme.cloudSecondary)
            if !controller.query.isEmpty {
                Button("Clear search") {
                    controller.query = ""
                    queryFocused = true
                }
                .buttonStyle(GSButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(controller.results.enumerated()), id: \.element.id) { index, item in
                        resultRow(index: index, item: item)
                    }
                }
                .padding(8)
            }
            .onChange(of: controller.selectedIndex) { _, next in
                proxy.scrollTo(next, anchor: .center)
            }
        }
    }

    private func resultRow(index: Int, item: CommandBarEngine.Item) -> some View {
        let selected = index == controller.selectedIndex
        let hovered = index == hoveredIndex
        let rowFill: Color = selected
            ? Color.white.opacity(0.14)
            : (hovered ? Color.white.opacity(0.06) : Color.clear)
        return Button {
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
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(rowFill))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hoveredIndex = inside ? index : (hoveredIndex == index ? nil : hoveredIndex)
        }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .id(index)
    }

    private var footerLegend: some View {
        HStack(spacing: 12) {
            Text("↑↓ or Tab to move")
            Text("Return to run")
            Text("Esc to close")
            Spacer()
            Text("\(controller.results.count) shown")
                .monospacedDigit()
        }
        .font(TopBarStyle.label(10))
        .foregroundStyle(Theme.cloudQuiet)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}
