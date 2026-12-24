import AppKit
import CoreAudio
import Darwin
import Observation
import SwiftUI
import ZeusCore

/// Hosts Quick Toggles, Quit All, Scratchpad, Radial Menu (with Reduce Motion list fallback),
/// and Cleaning Lock (with 2 s Escape hold + hard fail-safe timeout).
@MainActor
@Observable
final class QuickUtilitiesController {
    static let shared = QuickUtilitiesController()

    private(set) var cleaningLocked = false
    private(set) var cleaningTapActive = false
    private(set) var cleaningSecondsLeft = 0
    private(set) var cleaningEscapeProgress: Double = 0
    private(set) var cleaningOverlayStyle: CleaningLockOverlayStyle = .opaqueBlack
    private(set) var radialVisible = false
    private(set) var radialHoveredIndex: Int?
    private(set) var radialActiveSubmenu: [RadialMenuProfilePolicy.Sector]?
    private(set) var radialSubmenuTitle: String?
    private(set) var customRadialProfiles: [RadialMenuProfilePolicy.CustomProfile] = []
    @ObservationIgnored private var loadedCustomRadialProfiles = false
    private(set) var scratchpadVisible = false
    private(set) var scratchpadTabs = ScratchpadTabsState()
    private(set) var scratchpadFocusToken = 0
    private(set) var quickTogglesVisible = false
    private(set) var quitAppsVisible = false

    // Live observable Quick Toggles state (refreshed on open and after toggle actions).
    private(set) var isDarkMode = false
    private(set) var showsHiddenFiles = false
    private(set) var showsDesktopIcons = true
    private(set) var outputAudioMuted = false

    @ObservationIgnored private var lockMachine = CleaningLockMachine()
    @ObservationIgnored private var lockPanels: [NSPanel] = []
    @ObservationIgnored private var lockTimer: Timer?
    @ObservationIgnored private var lockKeyMonitor: Any?
    @ObservationIgnored private var lockTapRunner: CleaningLockTapRunner?
    @ObservationIgnored private var lockSleepObserver: NSObjectProtocol?

    @ObservationIgnored private var radialPanel: BorderlessKeyPanel?
    @ObservationIgnored private var radialMonitors: [Any] = []
    @ObservationIgnored private var radialResignObserver: NSObjectProtocol?
    @ObservationIgnored private var radialCenter: NSPoint = .zero
    @ObservationIgnored private var radialPriorPID: pid_t = 0
    @ObservationIgnored private weak var radialTopBar: TopBarModel?

    @ObservationIgnored private var scratchpadPanel: BorderlessKeyPanel?
    @ObservationIgnored private var quickTogglesPanel: BorderlessKeyPanel?
    @ObservationIgnored private var quickTogglesResignObserver: NSObjectProtocol?
    @ObservationIgnored private var quitAppsPanel: BorderlessKeyPanel?
    @ObservationIgnored private var quitAppsResignObserver: NSObjectProtocol?
    @ObservationIgnored private var quitAppsPriorBundleID: String?

    // MARK: Quick Toggles

    func refreshToggleStates() {
        isDarkMode = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        showsHiddenFiles = UserDefaults(suiteName: "com.apple.finder")?.bool(forKey: "AppleShowAllFiles") ?? false
        showsDesktopIcons = UserDefaults(suiteName: "com.apple.finder")?.object(forKey: "CreateDesktop") as? Bool ?? true
        outputAudioMuted = Self.readDefaultOutputMuted()
    }

    private nonisolated static func defaultOutputAudioDevice() -> AudioObjectID? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != AudioObjectID(kAudioObjectUnknown) else { return nil }
        return device
    }

    private nonisolated static func readDefaultOutputMuted() -> Bool {
        guard let device = defaultOutputAudioDevice() else { return false }
        return SystemVolumeControl.isMuted(device: device)
    }

    func toggleDarkMode() {
        isDarkMode.toggle()
        Task { @MainActor [weak self] in
            await Task.detached(priority: .userInitiated) {
                await Self.runProcess("/usr/bin/osascript", [
                    "-e",
                    "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode",
                ])
            }.value
            self?.refreshToggleStates()
        }
    }

    func toggleHiddenFiles() {
        let next = !showsHiddenFiles
        showsHiddenFiles = next
        runDefaultsAndRestartFinder(key: "AppleShowAllFiles", value: next)
    }

    func toggleDesktopIcons() {
        let next = !showsDesktopIcons
        showsDesktopIcons = next
        runDefaultsAndRestartFinder(key: "CreateDesktop", value: next)
    }

    func toggleSystemOutputMute() {
        guard let device = Self.defaultOutputAudioDevice() else { return }
        SystemVolumeControl.toggleMute(device: device)
        outputAudioMuted = SystemVolumeControl.isMuted(device: device)
    }

    /// Safely unmounts all mounted removable/external volumes.
    func ejectExternalDisks(completion: @escaping @MainActor @Sendable (String) -> Void = { _ in }) {
        let keys: [URLResourceKey] = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeNameKey]
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        let removable = mounted.filter { url in
            guard let vals = try? url.resourceValues(forKeys: Set(keys)) else { return false }
            return (vals.volumeIsEjectable == true) || (vals.volumeIsRemovable == true)
        }
        guard !removable.isEmpty else {
            completion("No external disks to eject.")
            return
        }
        var ejected = 0
        for url in removable {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                ejected += 1
            } catch {
                continue
            }
        }
        completion(ejected == 0 ? "Could not eject busy disks." : "Ejected \(ejected) external disk\(ejected == 1 ? "" : "s").")
    }

    /// Prompts explicitly before emptying Trash via Finder.
    func emptyTrashConfirmed(completion: @escaping @MainActor @Sendable (String) -> Void = { _ in }) {
        let alert = NSAlert()
        alert.messageText = "Empty Trash?"
        alert.informativeText = "Items in Trash will be permanently deleted."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Empty Trash")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { @MainActor in
            let message = await Task.detached(priority: .userInitiated) {
                await Self.emptyTrash {
                    await TopBarProcessRunner.runStatus(executable: $0, arguments: $1, timeoutSeconds: $2)
                }
            }.value
            completion(message)
        }
    }

    /// Asks Finder to empty the Trash and says what happened.
    nonisolated static func emptyTrash(run: @Sendable (String, [String], TimeInterval?) async -> Bool) async -> String {
        // A full Trash takes minutes. No process limit, and AppleScript's own two minute limit is lifted.
        let script = ["-e", "with timeout of 86400 seconds",
                      "-e", "tell application \"Finder\" to empty trash",
                      "-e", "end timeout"]
        guard await run("/usr/bin/osascript", script, nil) else {
            return "Could not empty the Trash. Check that Zeus may control Finder in System Settings, Privacy & Security, Automation."
        }
        return "Emptied Trash."
    }

    /// Locks the Mac screen immediately using macOS sleep-display / CGSession lock.
    func lockScreen() {
        Task.detached(priority: .userInitiated) {
            let lockSession = "/System/Library/CoreServices/Menu Extras/User.menu/Contents/Resources/CGSession"
            if FileManager.default.isExecutableFile(atPath: lockSession) {
                await Self.runProcess(lockSession, ["-suspend"])
            } else {
                await Self.runProcess("/usr/bin/pmset", ["displaysleepnow"])
            }
        }
    }

    func openQuickToggles(topBar: TopBarModel) {
        refreshToggleStates()
        let size = NSSize(width: 300, height: 268)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin = screen.map { NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.maxY - size.height - 90) }
            ?? NSPoint(x: 300, y: 400)
        let panel = quickTogglesPanel ?? makeFloatingPanel(frame: NSRect(origin: origin, size: size))
        panel.onCancel = { [weak self] in self?.closeQuickToggles() }
        quickTogglesPanel = panel
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
        panel.contentView = FirstMouseHostingView(rootView: QuickTogglesPanelView(controller: self, topBar: topBar))
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        if let quickTogglesResignObserver { NotificationCenter.default.removeObserver(quickTogglesResignObserver) }
        quickTogglesResignObserver = nil
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        quickTogglesVisible = true
        quickTogglesResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeQuickToggles() }
        }
    }

    func closeQuickToggles() {
        quickTogglesVisible = false
        if let quickTogglesResignObserver { NotificationCenter.default.removeObserver(quickTogglesResignObserver) }
        quickTogglesResignObserver = nil
        quickTogglesPanel?.orderOut(nil)
    }

    private func runDefaultsAndRestartFinder(key: String, value: Bool) {
        Task { @MainActor [weak self] in
            await Task.detached(priority: .utility) {
                await Self.runProcess("/usr/bin/defaults", ["write", "com.apple.finder", key, "-bool", value ? "true" : "false"])
                await Self.runProcess("/usr/bin/killall", ["Finder"])
            }.value
            self?.refreshToggleStates()
        }
    }

    private nonisolated static func runProcess(_ path: String, _ arguments: [String]) async {
        _ = await TopBarProcessRunner.runStatus(executable: path, arguments: arguments)
    }

    // MARK: Quit Apps & Quit All

    func runningQuitCandidates() -> [QuitAllPolicy.AppInfo] {
        let own = Bundle.main.bundleIdentifier ?? ""
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular,
                  let id = app.bundleIdentifier,
                  id != own,
                  !QuitAllPolicy.alwaysProtected.contains(id) else { return nil }
            return QuitAllPolicy.AppInfo(bundleID: id, name: app.localizedName ?? id, isRegular: true)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func quitApp(bundleID: String) -> Bool {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else { return false }
        return app.terminate()
    }

    func excludedQuitApps() -> Set<String> {
        QuitAllPolicy.parseExcluded(SettingsStore.shared.string(QuitAllPolicy.excludedAppsSettingID))
    }

    func toggleExcludedQuitApp(_ bundleID: String) {
        var current = excludedQuitApps()
        if current.contains(bundleID) {
            current.remove(bundleID)
        } else {
            current.insert(bundleID)
        }
        SettingsStore.shared.set(QuitAllPolicy.excludedAppsSettingID, current.sorted().joined(separator: ", "))
    }

    @discardableResult
    func quitAllApps(excluded: Set<String> = [], excludeFrontmost: Bool = false) -> Int {
        let own = Bundle.main.bundleIdentifier ?? ""
        let running = NSWorkspace.shared.runningApplications
        let currentFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let frontBundle = (currentFront != nil && currentFront != own) ? currentFront : quitAppsPriorBundleID
        let infos = running.compactMap { app -> QuitAllPolicy.AppInfo? in
            guard let id = app.bundleIdentifier else { return nil }
            return QuitAllPolicy.AppInfo(
                bundleID: id,
                name: app.localizedName ?? id,
                isRegular: app.activationPolicy == .regular
            )
        }
        let allExcluded = excluded.union(excludedQuitApps())
        let targets = Set(
            QuitAllPolicy.targets(
                running: infos,
                ownBundleID: own,
                userExcluded: allExcluded,
                frontmostBundleID: frontBundle,
                excludeFrontmost: excludeFrontmost
            ).map(\.bundleID)
        )
        var count = 0
        for app in running {
            guard let id = app.bundleIdentifier, targets.contains(id) else { continue }
            if app.terminate() { count += 1 }
        }
        return count
    }

    func openQuitApps(topBar: TopBarModel) {
        let own = Bundle.main.bundleIdentifier
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, front != own {
            quitAppsPriorBundleID = front
        }
        let size = NSSize(width: 340, height: 320)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin = screen.map { NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.maxY - size.height - 90) }
            ?? NSPoint(x: 300, y: 400)
        let panel = quitAppsPanel ?? makeFloatingPanel(frame: NSRect(origin: origin, size: size))
        panel.onCancel = { [weak self] in self?.closeQuitApps() }
        quitAppsPanel = panel
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
        panel.contentView = FirstMouseHostingView(rootView: QuitAppsPanelView(controller: self, topBar: topBar))
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        if let quitAppsResignObserver { NotificationCenter.default.removeObserver(quitAppsResignObserver) }
        quitAppsResignObserver = nil
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        quitAppsVisible = true
        quitAppsResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeQuitApps() }
        }
    }

    func closeQuitApps() {
        quitAppsVisible = false
        quitAppsPriorBundleID = nil
        if let quitAppsResignObserver { NotificationCenter.default.removeObserver(quitAppsResignObserver) }
        quitAppsResignObserver = nil
        quitAppsPanel?.orderOut(nil)
    }

    // MARK: Multi-Tab Scratchpad

    private static var scratchpadTabsURL: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("scratchpad-tabs.json")
    }

    private func loadScratchpadTabs(topBar: TopBarModel) {
        if !TopBarStyle.isSnapshot,
           let data = try? Data(contentsOf: Self.scratchpadTabsURL),
           let decoded = try? JSONDecoder().decode(ScratchpadTabsState.self, from: data),
           !decoded.tabs.isEmpty {
            scratchpadTabs = decoded
        } else if scratchpadTabs.tabs.count == 1 && scratchpadTabs.tabs[0].body.isEmpty && !topBar.note.isEmpty {
            scratchpadTabs.updateActiveBody(topBar.note)
        }
    }

    func persistScratchpadTabs(syncing topBar: TopBarModel?) {
        if let topBar, scratchpadTabs.activeTabID == scratchpadTabs.tabs.first?.id {
            topBar.note = scratchpadTabs.activeTab.body
        }
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA,
              let data = try? JSONEncoder().encode(scratchpadTabs) else { return }
        let url = Self.scratchpadTabsURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    func addScratchpadTab(topBar: TopBarModel) {
        _ = scratchpadTabs.addTab()
        persistScratchpadTabs(syncing: topBar)
        scratchpadFocusToken &+= 1
    }

    func selectScratchpadTab(_ id: UUID) {
        if scratchpadTabs.tabs.contains(where: { $0.id == id }) {
            scratchpadTabs.activeTabID = id
            scratchpadFocusToken &+= 1
        }
    }

    func updateActiveScratchpadBody(_ text: String, topBar: TopBarModel) {
        scratchpadTabs.updateActiveBody(text)
        persistScratchpadTabs(syncing: topBar)
    }

    func removeScratchpadTab(_ id: UUID, topBar: TopBarModel) {
        scratchpadTabs.removeTab(id: id)
        persistScratchpadTabs(syncing: topBar)
        scratchpadFocusToken &+= 1
    }

    func renameScratchpadTab(_ id: UUID, title: String, topBar: TopBarModel) {
        scratchpadTabs.renameTab(id: id, to: title)
        persistScratchpadTabs(syncing: topBar)
    }

    func exportActiveScratchpadTab(ext: String = "md", topBar: TopBarModel? = nil) {
        let tab = scratchpadTabs.activeTab
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = ScratchpadTabsState.safeExportFilename(title: tab.title, ext: ext)
        savePanel.canCreateDirectories = true
        if savePanel.runModal() == .OK, let dest = savePanel.url {
            do {
                try tab.body.write(to: dest, atomically: true, encoding: .utf8)
                topBar?.show(.hint("Saved \(dest.lastPathComponent)."))
            } catch {
                topBar?.show(.hint("Could not save note: \(error.localizedDescription)"))
            }
        }
    }

    func toggleScratchpad(topBar: TopBarModel) {
        if scratchpadVisible {
            closeScratchpad()
        } else {
            openScratchpad(topBar: topBar)
        }
    }

    func openScratchpad(topBar: TopBarModel) {
        loadScratchpadTabs(topBar: topBar)
        let size = NSSize(width: 420, height: 300)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin = screen.map { NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.maxY - size.height - 90) }
            ?? NSPoint(x: 300, y: 400)
        let panel = scratchpadPanel ?? makeFloatingPanel(frame: NSRect(origin: origin, size: size))
        panel.onCancel = { [weak self] in self?.closeScratchpad() }
        scratchpadPanel = panel
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
        panel.contentView = FirstMouseHostingView(rootView: ScratchpadView(controller: self, topBar: topBar) { [weak self] in
            self?.closeScratchpad()
        })
        let visibleInShare = ZeusWindowSharing.policy(
            showInScreenSharing: SettingsStore.shared.bool(ZeusScreenSharePolicy.showInSharingKey),
            meetingActive: MeetingState.active,
            teleprompterSessionHidden: false
        )
        ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        scratchpadVisible = true
        scratchpadFocusToken &+= 1
    }

    func closeScratchpad() {
        scratchpadVisible = false
        scratchpadPanel?.orderOut(nil)
    }

    // MARK: Radial Menu (profiles + custom profiles + submenus; static list under Reduce Motion)

    private static var radialProfilesURL: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("radial-profiles.json")
    }

    func ensureCustomRadialProfilesLoaded() {
        guard !loadedCustomRadialProfiles else { return }
        loadedCustomRadialProfiles = true
        guard !TopBarStyle.isSnapshot,
              let data = try? Data(contentsOf: Self.radialProfilesURL) else { return }
        customRadialProfiles = RadialMenuProfilePolicy.decodeCustomProfiles(data)
    }

    func reloadCustomRadialProfiles() {
        loadedCustomRadialProfiles = false
        ensureCustomRadialProfilesLoaded()
    }

    private func persistCustomRadialProfiles() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA,
              let data = RadialMenuProfilePolicy.encodeCustomProfiles(customRadialProfiles) else { return }
        TopBarServices.writeOwnerOnlyAtomic(data, to: Self.radialProfilesURL)
    }

    func saveCustomRadialProfile(_ profile: RadialMenuProfilePolicy.CustomProfile) {
        ensureCustomRadialProfilesLoaded()
        let cleanedName = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty, !profile.sectors.isEmpty else { return }
        var normalized = profile
        normalized.name = cleanedName
        if let idx = customRadialProfiles.firstIndex(where: { $0.id == normalized.id || $0.name == cleanedName }) {
            customRadialProfiles[idx] = normalized
        } else {
            customRadialProfiles.append(normalized)
        }
        persistCustomRadialProfiles()
    }

    func deleteCustomRadialProfile(id: String) {
        ensureCustomRadialProfilesLoaded()
        let removedName = customRadialProfiles.first(where: { $0.id == id })?.name
        customRadialProfiles.removeAll { $0.id == id }
        persistCustomRadialProfiles()
        if let removedName, SettingsStore.shared.string(RadialMenuGeometry.profileSettingID) == removedName {
            SettingsStore.shared.set(RadialMenuGeometry.profileSettingID, "Essentials")
        }
    }

    var allRadialProfileNames: [String] {
        ensureCustomRadialProfilesLoaded()
        return RadialMenuProfilePolicy.allProfileNames(customProfiles: customRadialProfiles)
    }

    struct RadialAction: Identifiable {
        let id: String
        let title: String
        let symbol: String
    }

    static let radialActions: [RadialAction] = [
        RadialAction(id: "search", title: "Search", symbol: "magnifyingglass"),
        RadialAction(id: "ocr", title: "OCR", symbol: "text.viewfinder"),
        RadialAction(id: "color", title: "Color", symbol: "eyedropper"),
        RadialAction(id: "pastePlain", title: "Plain Paste", symbol: "doc.plaintext"),
        RadialAction(id: "fill", title: "Fill", symbol: "arrow.up.left.and.arrow.down.right"),
        RadialAction(id: "scratchpad", title: "Note", symbol: "square.and.pencil"),
    ]

    var activeRadialSectors: [RadialMenuProfilePolicy.Sector] {
        if let submenu = radialActiveSubmenu { return submenu }
        ensureCustomRadialProfilesLoaded()
        let profile = SettingsStore.shared.string(RadialMenuGeometry.profileSettingID)
        return RadialMenuProfilePolicy.sectors(forProfile: profile, customProfiles: customRadialProfiles)
    }

    func toggleRadialMenu(topBar: TopBarModel) {
        if radialVisible {
            closeRadialMenu()
        } else {
            openRadialMenu(topBar: topBar)
        }
    }

    func openRadialMenu(topBar: TopBarModel) {
        ensureCustomRadialProfilesLoaded()
        radialTopBar = topBar
        radialHoveredIndex = Motion.reduced ? 0 : nil
        radialActiveSubmenu = nil
        radialSubmenuTitle = nil
        let currentPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        if currentPID != ProcessInfo.processInfo.processIdentifier {
            radialPriorPID = currentPID
        }
        let mouse = NSEvent.mouseLocation
        let size: NSSize = Motion.reduced ? NSSize(width: 236, height: 312) : NSSize(width: 264, height: 264)
        var x = mouse.x - size.width / 2
        var y = mouse.y - size.height / 2
        if let visible = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
            y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        let rect = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        radialCenter = NSPoint(x: rect.midX, y: rect.midY)
        let panel = radialPanel ?? makeFloatingPanel(frame: rect)
        panel.onCancel = { [weak self] in self?.handleRadialEscape() }
        radialPanel = panel
        panel.setFrame(rect, display: false)
        panel.contentView = FirstMouseHostingView(rootView: RadialMenuView(controller: self))
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        if let radialResignObserver { NotificationCenter.default.removeObserver(radialResignObserver) }
        radialResignObserver = nil
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        radialVisible = true
        for monitor in radialMonitors { NSEvent.removeMonitor(monitor) }
        radialMonitors = Self.installRadialMonitors(
            panelFrame: { [weak panel] in panel?.frame ?? .zero },
            onMove: { [weak self] point in self?.updateRadialHover(at: point) },
            onKeyDown: { [weak self] keyCode in self?.handleRadialKeyDown(keyCode: keyCode) ?? false },
            onClickOutside: { [weak self] in self?.closeRadialMenu() }
        )
        radialResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeRadialMenu() }
        }
    }

    func resizeRadialPanelForMotion() {
        guard radialVisible, let panel = radialPanel else { return }
        let size: NSSize = Motion.reduced ? NSSize(width: 236, height: 312) : NSSize(width: 264, height: 264)
        var x = radialCenter.x - size.width / 2
        var y = radialCenter.y - size.height / 2
        if let visible = (NSScreen.screens.first { $0.frame.contains(radialCenter) } ?? NSScreen.main)?.visibleFrame {
            x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
            y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        panel.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height), display: true)
    }

    func closeRadialMenu() {
        radialVisible = false
        radialHoveredIndex = nil
        radialActiveSubmenu = nil
        radialSubmenuTitle = nil
        for monitor in radialMonitors { NSEvent.removeMonitor(monitor) }
        radialMonitors.removeAll()
        if let radialResignObserver { NotificationCenter.default.removeObserver(radialResignObserver) }
        radialResignObserver = nil
        radialPanel?.orderOut(nil)
    }

    func handleRadialEscape() {
        if radialActiveSubmenu != nil {
            popRadialSubmenu()
        } else {
            closeRadialMenu()
        }
    }

    @discardableResult
    func handleRadialKeyDown(keyCode: UInt16) -> Bool {
        guard radialVisible else { return false }
        let sectors = activeRadialSectors
        switch keyCode {
        case 53: // Esc
            handleRadialEscape()
            return true
        case 125: // Down
            guard !sectors.isEmpty else { return true }
            let next = radialHoveredIndex.map { ($0 + 1) % sectors.count } ?? 0
            radialHoveredIndex = next
            return true
        case 126: // Up
            guard !sectors.isEmpty else { return true }
            let next = radialHoveredIndex.map { ($0 - 1 + sectors.count) % sectors.count } ?? (sectors.count - 1)
            radialHoveredIndex = next
            return true
        case 123: // Left (pop submenu)
            if radialActiveSubmenu != nil {
                popRadialSubmenu()
                return true
            }
            return false
        case 36, 76: // Return / Enter
            if let idx = radialHoveredIndex, sectors.indices.contains(idx) {
                triggerRadialSector(sectors[idx])
                return true
            }
            return false
        default:
            return false
        }
    }

    func triggerRadialSector(_ sector: RadialMenuProfilePolicy.Sector) {
        if !sector.submenu.isEmpty {
            radialActiveSubmenu = sector.submenu
            radialSubmenuTitle = sector.title
            radialHoveredIndex = Motion.reduced ? 0 : nil
            return
        }
        let topBar = radialTopBar
        switch sector.kind {
        case .app:
            closeRadialMenu()
            guard let target = sector.target?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty else { return }
            let appURL: URL?
            if target.hasPrefix("/") {
                let candidate = URL(fileURLWithPath: target).standardizedFileURL
                var st = stat()
                if candidate.pathExtension.lowercased() == "app",
                   lstat(candidate.path, &st) == 0,
                   (st.st_mode & S_IFMT) == S_IFDIR,
                   Bundle(url: candidate)?.bundleIdentifier != nil {
                    appURL = candidate
                } else {
                    appURL = nil
                }
            } else {
                appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target)
            }
            guard let appURL else {
                topBar?.show(.hint("App not found for \(sector.title)."))
                return
            }
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        case .shortcut:
            closeRadialMenu()
            guard let shortcutName = sector.target?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !shortcutName.isEmpty,
                  !shortcutName.hasPrefix("-"),
                  !shortcutName.contains("\n"),
                  !shortcutName.contains("\r") else {
                topBar?.show(.hint("Invalid Shortcut name."))
                return
            }
            topBar?.show(.hint("Running \(shortcutName)…"))
            Task.detached(priority: .userInitiated) {
                await Self.runProcess("/usr/bin/shortcuts", ["run", shortcutName])
            }
        case .builtIn, .submenu:
            triggerRadialAction(RadialAction(id: sector.id, title: sector.title, symbol: sector.symbol))
        }
    }

    func popRadialSubmenu() {
        radialActiveSubmenu = nil
        radialSubmenuTitle = nil
        radialHoveredIndex = Motion.reduced ? 0 : nil
    }

    func triggerRadialAction(_ action: RadialAction) {
        let topBar = radialTopBar
        let priorPID = radialPriorPID
        closeRadialMenu()
        guard let topBar else { return }
        switch action.id {
        case "search": CommandBarController.shared.open(topBar: topBar)
        case "captureSelector": CaptureEditorController.shared.openSelector(topBar: topBar)
        case "ocr": ScreenUtilitiesController.shared.startRegionOCR(topBar: topBar)
        case "qr": ScreenUtilitiesController.shared.startQRScan(topBar: topBar)
        case "color": ScreenUtilitiesController.shared.pickColor(topBar: topBar)
        case "mediaTools": MediaToolsController.shared.open(topBar: topBar)
        case "pastePlain": ScreenUtilitiesController.pasteWithoutFormatting(topBar: topBar, targetPID: priorPID)
        case "cameraPreview": CameraPreviewController.shared.toggle()
        case "micMute": SoundDeskModel.shared.toggleMicrophoneMute()
        case "outputMute": toggleSystemOutputMute()
        case "finderNewFile": FinderUtilityController.shared.openNewFilePicker(topBar: topBar)
        case "nextWallpaper": _ = WallpaperController.shared.nextWallpaper(topBar: topBar)
        case "cycleOutput":
            let devices = OutputDevices.all()
            if devices.count > 1, let cur = devices.firstIndex(where: \.isDefault) {
                let next = devices[(cur + 1) % devices.count]
                OutputDevices.setDefault(next.id)
                topBar.show(.hint("Output: \(next.name)"))
            }
        case "fill", "snapLeft", "snapRight", "snapCenter", "moveNextDisplay", "restoreWindow":
            let actionID = action.id
            let runWindowAction: @MainActor () -> Void = {
                switch actionID {
                case "fill": _ = TilingController.shared.fillFocusedWindow()
                case "snapLeft": _ = MenuBarSnapWindow.snap(zone: .leftHalf)
                case "snapRight": _ = MenuBarSnapWindow.snap(zone: .rightHalf)
                case "snapCenter": _ = MenuBarSnapWindow.snap(zone: .center)
                case "moveNextDisplay": _ = MenuBarSnapWindow.moveToDisplay(delta: 1)
                case "restoreWindow": _ = MenuBarSnapWindow.restorePreviousFrame()
                default: break
                }
            }
            if priorPID > 0, priorPID != ProcessInfo.processInfo.processIdentifier {
                NSRunningApplication(processIdentifier: priorPID)?.activate()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    runWindowAction()
                }
            } else {
                runWindowAction()
            }
        case "scratchpad": openScratchpad(topBar: topBar)
        default: break
        }
    }

    private func updateRadialHover(at screenPoint: NSPoint) {
        let dx = Double(screenPoint.x - radialCenter.x)
        let dy = Double(screenPoint.y - radialCenter.y)
        radialHoveredIndex = RadialMenuGeometry.sectorIndex(dx: dx, dy: dy, count: activeRadialSectors.count)
    }

    // MARK: Cleaning Lock

    func startCleaningLock(duration: TimeInterval = CleaningLockMachine.defaultMaxDuration) {
        stopCleaningLock()
        let style = CleaningLockOverlayStyle.resolve(SettingsStore.shared.string(CleaningLockOverlayStyle.settingID))
        cleaningOverlayStyle = style
        lockMachine = CleaningLockMachine(maxDuration: duration)
        lockMachine.lock(at: Date())
        cleaningLocked = true
        cleaningTapActive = false
        cleaningSecondsLeft = lockMachine.remainingSeconds(at: Date())
        cleaningEscapeProgress = 0

        let targetScreens = style == .opaqueBlack ? NSScreen.screens : [NSScreen.main ?? NSScreen.screens.first].compactMap { $0 }
        for screen in targetScreens {
            let panelRect: NSRect = style == .opaqueBlack
                ? screen.frame
                : NSRect(
                    x: screen.visibleFrame.midX - 180,
                    y: screen.visibleFrame.maxY - 128,
                    width: 360,
                    height: 92
                )
            let panel = CleaningLockPanel(
                contentRect: panelRect,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            ZeusWindowSharing.applyCurrent(to: panel)
            panel.animationBehavior = .none
            panel.isOpaque = style == .opaqueBlack
            panel.backgroundColor = style == .opaqueBlack ? NSColor.black : NSColor.clear
            panel.hasShadow = style == .compactIndicator
            panel.hidesOnDeactivate = false
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.isReleasedWhenClosed = false
            panel.contentView = FirstMouseHostingView(rootView: CleaningLockOverlayView(controller: self))
            ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
            panel.makeKeyAndOrderFront(nil)
            lockPanels.append(panel)
        }
        NSApp.activate(ignoringOtherApps: true)

        if AccessibilityGate.trusted {
            let runner = CleaningLockTapRunner(
                onEscapeDown: { [weak self] in self?.lockMachine.escapeDown(at: Date()) },
                onEscapeUp: { [weak self] in self?.lockMachine.escapeUp() },
                onTapStarted: { [weak self] active in
                    guard let self, self.cleaningLocked else { return }
                    self.cleaningTapActive = active
                }
            )
            runner.start()
            lockTapRunner = runner
        }
        lockKeyMonitor = Self.installCleaningKeyMonitor(
            onEscapeDown: { [weak self] in self?.lockMachine.escapeDown(at: Date()) },
            onEscapeUp: { [weak self] in self?.lockMachine.escapeUp() }
        )
        lockSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopCleaningLock() }
        }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickCleaningLock() }
        }
        RunLoop.main.add(timer, forMode: .common)
        lockTimer = timer
    }

    func stopCleaningLock() {
        lockMachine.unlock()
        cleaningLocked = false
        cleaningTapActive = false
        cleaningSecondsLeft = 0
        cleaningEscapeProgress = 0
        lockTimer?.invalidate()
        lockTimer = nil
        lockTapRunner?.stop()
        lockTapRunner = nil
        if let lockKeyMonitor { NSEvent.removeMonitor(lockKeyMonitor) }
        lockKeyMonitor = nil
        if let lockSleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(lockSleepObserver) }
        lockSleepObserver = nil
        for panel in lockPanels {
            panel.orderOut(nil)
            panel.close()
        }
        lockPanels.removeAll()
    }

    private func tickCleaningLock() {
        let now = Date()
        if lockMachine.tick(at: now) {
            stopCleaningLock()
            return
        }
        cleaningSecondsLeft = lockMachine.remainingSeconds(at: now)
        cleaningEscapeProgress = lockMachine.escapeProgress(at: now)
    }

    private func makeFloatingPanel(frame: NSRect) -> BorderlessKeyPanel {
        BorderlessKeyPanel(
            contentRect: frame,
            nonActivating: false,
            level: NSWindow.Level(rawValue: GlanceTopBar.windowLayer + 1)
        )
    }

    private nonisolated static func installRadialMonitors(
        panelFrame: @escaping @MainActor @Sendable () -> NSRect,
        onMove: @escaping @MainActor @Sendable (NSPoint) -> Void,
        onKeyDown: @escaping @MainActor @Sendable (UInt16) -> Bool,
        onClickOutside: @escaping @MainActor @Sendable () -> Void
    ) -> [Any] {
        var monitors: [Any] = []
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown, .leftMouseDown], handler: { event in
            if event.type == .keyDown {
                let code = event.keyCode
                let handled = MainActor.assumeIsolated { onKeyDown(code) }
                if handled { return nil }
            }
            if event.type == .mouseMoved {
                let loc = NSEvent.mouseLocation
                Task { @MainActor in onMove(loc) }
            }
            if event.type == .leftMouseDown {
                let loc = NSEvent.mouseLocation
                let outside = MainActor.assumeIsolated { !panelFrame().contains(loc) }
                if outside {
                    Task { @MainActor in onClickOutside() }
                }
            }
            return event
        }) {
            monitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .keyDown, .leftMouseDown], handler: { event in
            if event.type == .keyDown {
                let code = event.keyCode
                Task { @MainActor in _ = onKeyDown(code) }
                return
            }
            if event.type == .mouseMoved {
                let loc = NSEvent.mouseLocation
                Task { @MainActor in onMove(loc) }
            }
            if event.type == .leftMouseDown {
                let loc = NSEvent.mouseLocation
                Task { @MainActor in
                    if !panelFrame().contains(loc) { onClickOutside() }
                }
            }
        }) {
            monitors.append(global)
        }
        return monitors
    }

    private nonisolated static func installCleaningKeyMonitor(
        onEscapeDown: @escaping @MainActor @Sendable () -> Void,
        onEscapeUp: @escaping @MainActor @Sendable () -> Void
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            if event.keyCode == 53 {
                if event.type == .keyDown {
                    Task { @MainActor in onEscapeDown() }
                } else {
                    Task { @MainActor in onEscapeUp() }
                }
            }
            return nil
        }
    }
}

/// Dedicated background-thread `CGEventTap` that swallows keyboard and pointer input globally while
/// Cleaning Lock is active, forwarding only physical Escape down/up transitions to `CleaningLockMachine`.
private final class CleaningLockTapRunner: @unchecked Sendable {
    private let onEscapeDown: @MainActor @Sendable () -> Void
    private let onEscapeUp: @MainActor @Sendable () -> Void
    private let onTapStarted: @MainActor @Sendable (Bool) -> Void
    private let lock = NSLock()
    private var thread: Thread?
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var stopped = false

    init(
        onEscapeDown: @escaping @MainActor @Sendable () -> Void,
        onEscapeUp: @escaping @MainActor @Sendable () -> Void,
        onTapStarted: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        self.onEscapeDown = onEscapeDown
        self.onEscapeUp = onEscapeUp
        self.onTapStarted = onTapStarted
    }

    func start() {
        let worker = Thread { [self] in self.run() }
        worker.name = "zeus.cleaning-lock-tap"
        worker.qualityOfService = .userInteractive
        lock.withLock { thread = worker }
        worker.start()
    }

    func stop() {
        let state: (CFMachPort?, CFRunLoop?, Thread?) = lock.withLock {
            stopped = true
            let current = (tap, runLoop, thread)
            tap = nil
            runLoop = nil
            thread = nil
            return current
        }
        if let existingTap = state.0 {
            CGEvent.tapEnable(tap: existingTap, enable: false)
        }
        if let existingLoop = state.1 {
            CFRunLoopPerformBlock(existingLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            CFRunLoopWakeUp(existingLoop)
        }
        state.2?.cancel()
    }

    fileprivate func reenableIfActive() {
        let currentTap: CFMachPort? = lock.withLock { stopped ? nil : tap }
        if let currentTap { CGEvent.tapEnable(tap: currentTap, enable: true) }
    }

    private func run() {
        let eventTypes: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged,
            .leftMouseDown, .leftMouseUp,
            .rightMouseDown, .rightMouseUp,
            .otherMouseDown, .otherMouseUp,
            .scrollWheel,
        ]
        let mask = eventTypes.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let created = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: refcon
        ) else {
            let report = onTapStarted
            Task { @MainActor in report(false) }
            return
        }

        let loop = CFRunLoopGetCurrent()
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        if let source { CFRunLoopAddSource(loop, source, .commonModes) }

        let alreadyStopped: Bool = lock.withLock {
            if stopped { return true }
            tap = created
            runLoop = loop
            CGEvent.tapEnable(tap: created, enable: true)
            return false
        }
        if alreadyStopped {
            CGEvent.tapEnable(tap: created, enable: false)
            if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
            CFMachPortInvalidate(created)
            return
        }
        let report = onTapStarted
        Task { @MainActor in report(true) }

        CFRunLoopRun()
        CGEvent.tapEnable(tap: created, enable: false)
        if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
        CFMachPortInvalidate(created)
        lock.withLock {
            tap = nil
            runLoop = nil
            thread = nil
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let runner = Unmanaged<CleaningLockTapRunner>.fromOpaque(refcon).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            runner.reenableIfActive()
            return Unmanaged.passUnretained(event)
        }
        if type == .keyDown || type == .keyUp {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if keyCode == 53 {
                let isDown = (type == .keyDown)
                Task { @MainActor in
                    if isDown { runner.onEscapeDown() } else { runner.onEscapeUp() }
                }
            }
        }
        return nil
    }
}

private struct ScratchpadView: View {
    let controller: QuickUtilitiesController
    let topBar: TopBarModel
    let onClose: () -> Void
    @State private var previewMarkdown = false
    @State private var copiedFeedback = false
    @State private var renamingTabID: UUID?
    @State private var renameDraft = ""
    @FocusState private var editorFocused: Bool
    @FocusState private var renameFocused: Bool

    private var activeTab: ScratchpadTab { controller.scratchpadTabs.activeTab }

    private func beginRename(_ tab: ScratchpadTab) {
        renamingTabID = tab.id
        renameDraft = tab.title
        renameFocused = true
    }

    private func commitRename() {
        if let id = renamingTabID {
            let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                controller.renameScratchpadTab(id, title: trimmed, topBar: topBar)
            }
        }
        renamingTabID = nil
        renameFocused = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Scratchpad")
                    .font(TopBarStyle.label(12, .bold))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer()
                Button(previewMarkdown ? "Edit" : "Preview") {
                    previewMarkdown.toggle()
                    if !previewMarkdown { editorFocused = true }
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(previewMarkdown ? Theme.accent : Theme.cloudSecondary)
                Button(copiedFeedback ? "Copied" : "Copy") {
                    ScreenUtilitiesController.copyPlainString(activeTab.body, topBar: topBar)
                    copiedFeedback = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(1200))
                        copiedFeedback = false
                    }
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(copiedFeedback ? Theme.accent : Theme.cloudSecondary)
                Menu("Export") {
                    Button("Markdown (.md)") { controller.exportActiveScratchpadTab(ext: "md", topBar: topBar) }
                    Button("Plain Text (.txt)") { controller.exportActiveScratchpadTab(ext: "txt", topBar: topBar) }
                }
                .menuStyle(.borderlessButton)
                .font(TopBarStyle.label(10, .semibold))
                .fixedSize()
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.cloudQuiet)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close scratchpad")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(controller.scratchpadTabs.tabs) { tab in
                        let selected = tab.id == activeTab.id
                        HStack(spacing: 2) {
                            if renamingTabID == tab.id {
                                TextField("Tab title", text: $renameDraft)
                                    .textFieldStyle(.plain)
                                    .font(TopBarStyle.label(10, .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 78)
                                    .focused($renameFocused)
                                    .onSubmit { commitRename() }
                                Button {
                                    commitRename()
                                } label: {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(Theme.accent)
                                        .frame(width: 18, height: 18)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Save tab name")
                            } else {
                                Button(tab.title) {
                                    if selected {
                                        beginRename(tab)
                                    } else {
                                        controller.selectScratchpadTab(tab.id)
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(TopBarStyle.label(10, selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .white : Theme.cloudSecondary)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                if selected {
                                    Button {
                                        beginRename(tab)
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(Theme.cloudQuiet)
                                            .frame(width: 18, height: 18)
                                            .contentShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Rename \(tab.title)")
                                }
                            }
                            if controller.scratchpadTabs.tabs.count > 1 && renamingTabID != tab.id {
                                Button {
                                    controller.removeScratchpadTab(tab.id, topBar: topBar)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(Theme.cloudQuiet)
                                        .frame(width: 20, height: 20)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Close \(tab.title)")
                            }
                        }
                        .padding(.leading, 8)
                        .padding(.trailing, (controller.scratchpadTabs.tabs.count > 1 || selected) ? 3 : 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(selected ? 0.16 : 0.06)))
                    }
                    if controller.scratchpadTabs.tabs.count < ScratchpadTabsState.maxTabs {
                        Button {
                            commitRename()
                            controller.addScratchpadTab(topBar: topBar)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.cloudSecondary)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                                .contentShape(Circle())
                        }
                        .keyboardShortcut("n", modifiers: .command)
                        .buttonStyle(.plain)
                        .accessibilityLabel("New note tab")
                    }
                }
            }

            if previewMarkdown {
                ScrollView {
                    ScratchpadMarkdownView(markdown: activeTab.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
            } else {
                ZStack(alignment: .topLeading) {
                    if activeTab.body.isEmpty {
                        Text("Write a quick note…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.cloudQuiet)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: Binding(
                        get: { activeTab.body },
                        set: { controller.updateActiveScratchpadBody($0, topBar: topBar) }
                    ))
                    .focused($editorFocused)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.cloudPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
                .onAppear { editorFocused = true }
                .onChange(of: controller.scratchpadFocusToken) { _, _ in
                    if !previewMarkdown { editorFocused = true }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }
}

private struct ScratchpadMarkdownView: View {
    let markdown: String

    private enum Block: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case bullet(id: Int, marker: String, text: String)
        case quote(id: Int, text: String)
        case code(id: Int, code: String)
        case rule(id: Int)
        case paragraph(id: Int, text: String)

        var id: Int {
            switch self {
            case .heading(let id, _, _),
                 .bullet(let id, _, _),
                 .quote(let id, _),
                 .code(let id, _),
                 .rule(let id),
                 .paragraph(let id, _):
                return id
            }
        }
    }

    private var blocks: [Block] {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lines = markdown.components(separatedBy: .newlines)
        var out: [Block] = []
        var idx = 0
        var nextID = 0
        while idx < lines.count {
            let raw = lines[idx]
            let s = raw.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("```") {
                idx += 1
                var codeLines: [String] = []
                while idx < lines.count && !lines[idx].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[idx])
                    idx += 1
                }
                if idx < lines.count { idx += 1 }
                out.append(.code(id: nextID, code: codeLines.joined(separator: "\n")))
                nextID += 1
                continue
            }
            if s.isEmpty {
                idx += 1
                continue
            }
            if s == "---" || s == "***" || s == "___" {
                out.append(.rule(id: nextID))
                nextID += 1
                idx += 1
                continue
            }
            if s.hasPrefix("### ") {
                out.append(.heading(id: nextID, level: 3, text: String(s.dropFirst(4))))
                nextID += 1
                idx += 1
                continue
            }
            if s.hasPrefix("## ") {
                out.append(.heading(id: nextID, level: 2, text: String(s.dropFirst(3))))
                nextID += 1
                idx += 1
                continue
            }
            if s.hasPrefix("# ") {
                out.append(.heading(id: nextID, level: 1, text: String(s.dropFirst(2))))
                nextID += 1
                idx += 1
                continue
            }
            if s.hasPrefix("- ") || s.hasPrefix("* ") {
                out.append(.bullet(id: nextID, marker: "•", text: String(s.dropFirst(2))))
                nextID += 1
                idx += 1
                continue
            }
            if let dotIdx = s.firstIndex(of: "."),
               dotIdx > s.startIndex,
               s[s.startIndex..<dotIdx].allSatisfy(\.isNumber),
               s.index(after: dotIdx) < s.endIndex,
               s[s.index(after: dotIdx)] == " " {
                let num = String(s[s.startIndex...dotIdx])
                let rest = String(s[s.index(dotIdx, offsetBy: 2)...])
                out.append(.bullet(id: nextID, marker: num, text: rest))
                nextID += 1
                idx += 1
                continue
            }
            if s.hasPrefix("> ") {
                out.append(.quote(id: nextID, text: String(s.dropFirst(2))))
                nextID += 1
                idx += 1
                continue
            }
            out.append(.paragraph(id: nextID, text: raw))
            nextID += 1
            idx += 1
        }
        return out
    }

    private func inlineText(_ text: String) -> Text {
        let attributed = (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
        return Text(attributed)
    }

    var body: some View {
        if blocks.isEmpty {
            Text("Empty note")
                .font(.system(size: 12.5))
                .italic()
                .foregroundStyle(Theme.cloudQuiet)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(blocks) { block in
                    switch block {
                    case .heading(_, let level, let text):
                        inlineText(text)
                            .font(.system(size: level == 1 ? 16 : (level == 2 ? 14 : 13), weight: .bold))
                            .foregroundStyle(Theme.cloudPrimary)
                            .padding(.top, level == 1 ? 4 : 2)
                    case .bullet(_, let marker, let text):
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(marker)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                            inlineText(text)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.cloudPrimary)
                        }
                        .padding(.leading, 4)
                    case .quote(_, let text):
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(Theme.accent.opacity(0.7))
                                .frame(width: 2)
                            inlineText(text)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.cloudSecondary)
                        }
                    case .code(_, let code):
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(code)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.cloudPrimary)
                                .padding(8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.08)))
                    case .rule:
                        Divider().overlay(Color.white.opacity(0.14))
                    case .paragraph(_, let text):
                        inlineText(text)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.cloudPrimary)
                    }
                }
            }
        }
    }
}

private struct RadialMenuView: View {
    let controller: QuickUtilitiesController

    var body: some View {
        Group {
            if Motion.reduced {
                reducedList
            } else {
                radialRing
            }
        }
        .onChange(of: MotionCenter.shared.reduced) { _, _ in
            controller.resizeRadialPanelForMotion()
        }
    }

    private var reducedList: some View {
        let sectors = controller.activeRadialSectors
        return VStack(spacing: 4) {
            HStack {
                if controller.radialActiveSubmenu != nil {
                    Button {
                        controller.popRadialSubmenu()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.cloudSecondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to main radial menu")
                }
                Text(controller.radialSubmenuTitle ?? "Quick actions")
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(Theme.cloudQuiet)
                Spacer()
                Button {
                    controller.closeRadialMenu()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.cloudSecondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel radial menu")
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
            ForEach(Array(sectors.enumerated()), id: \.element.id) { index, sector in
                let active = controller.radialHoveredIndex == index
                Button {
                    controller.triggerRadialSector(sector)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: sector.symbol).frame(width: 18)
                        Text(sector.title).font(TopBarStyle.label(12, .semibold))
                        Spacer()
                        if !sector.submenu.isEmpty {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(active ? Color.black.opacity(0.75) : Theme.cloudQuiet)
                        }
                    }
                    .foregroundStyle(active ? Color.black : Theme.cloudPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(active ? Theme.accent : Color.white.opacity(0.08))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.94)))
    }

    private var radialRing: some View {
        let sectors = controller.activeRadialSectors
        return ZStack {
            Circle()
                .fill(Color.black.opacity(0.88))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                .frame(width: 248, height: 248)
            ForEach(Array(sectors.enumerated()), id: \.element.id) { index, sector in
                radialButton(index: index, total: sectors.count, sector: sector)
            }
            Button {
                controller.handleRadialEscape()
            } label: {
                VStack(spacing: 1) {
                    Image(systemName: controller.radialActiveSubmenu != nil ? "chevron.left" : "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.cloudSecondary)
                    if let title = controller.radialSubmenuTitle {
                        Text(title)
                            .font(TopBarStyle.label(8, .semibold))
                            .foregroundStyle(Theme.cloudQuiet)
                            .lineLimit(1)
                    }
                }
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(controller.radialActiveSubmenu != nil ? "Back from \(controller.radialSubmenuTitle ?? "submenu")" : "Cancel radial menu")
        }
    }

    private func radialButton(index: Int, total: Int, sector: RadialMenuProfilePolicy.Sector) -> some View {
        let angle = (Double(index) / Double(max(1, total))) * 2 * .pi - .pi / 2
        let radius = 82.0
        let active = controller.radialHoveredIndex == index
        let xOffset = CGFloat(cos(angle) * radius)
        let yOffset = CGFloat(sin(angle) * radius)
        return Button {
            controller.triggerRadialSector(sector)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: sector.symbol)
                    .font(.system(size: 14, weight: .semibold))
                Text(sector.title)
                    .font(TopBarStyle.label(9.5, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(active ? Color.black : Theme.cloudPrimary)
            .padding(.horizontal, 4)
            .frame(width: 68, height: 50)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(active ? Theme.accent : Color.white.opacity(0.08))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .offset(x: xOffset, y: yOffset)
    }
}

private struct QuickTogglesPanelView: View {
    let controller: QuickUtilitiesController
    let topBar: TopBarModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "switch.2")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Quick Toggles")
                    .font(TopBarStyle.label(12, .bold))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer()
                Button {
                    controller.closeQuickToggles()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.cloudQuiet)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close quick toggles")
            }

            toggleRow("Dark Mode", badge: controller.isDarkMode ? "Dark" : "Light", active: controller.isDarkMode, symbol: "moon.fill") {
                controller.toggleDarkMode()
            }
            toggleRow("Hidden Files", badge: controller.showsHiddenFiles ? "Shown" : "Hidden", active: controller.showsHiddenFiles, symbol: "eye") {
                controller.toggleHiddenFiles()
            }
            toggleRow("Desktop Icons", badge: controller.showsDesktopIcons ? "Shown" : "Hidden", active: controller.showsDesktopIcons, symbol: "menubar.dock.rectangle") {
                controller.toggleDesktopIcons()
            }
            toggleRow("Output Audio", badge: controller.outputAudioMuted ? "Muted" : "On", active: controller.outputAudioMuted, symbol: controller.outputAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                controller.toggleSystemOutputMute()
            }
            toggleRow("Eject External Disks", badge: "Run", active: false, symbol: "eject.fill") {
                controller.ejectExternalDisks { msg in topBar.show(.hint(msg)) }
            }
            toggleRow("Empty Trash", badge: "Confirm", active: false, symbol: "trash") {
                controller.emptyTrashConfirmed { msg in topBar.show(.hint(msg)) }
            }
            toggleRow("Lock Screen", badge: "Now", active: false, symbol: "lock.fill") {
                controller.closeQuickToggles()
                controller.lockScreen()
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }

    private func toggleRow(_ title: String, badge: String, active: Bool, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 16)
                Text(title)
                    .font(TopBarStyle.label(11.5, .medium))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer()
                Text(badge)
                    .font(TopBarStyle.label(9.5, .semibold))
                    .foregroundStyle(active ? Color.black : Theme.cloudSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(active ? Theme.accent : Color.white.opacity(0.1)))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.05)))
        }
        .buttonStyle(.plain)
        .accessibilityValue(badge)
    }
}

private struct QuitAppsPanelView: View {
    let controller: QuickUtilitiesController
    let topBar: TopBarModel
    @State private var apps: [QuitAllPolicy.AppInfo] = []
    @State private var excluded: Set<String> = []
    @State private var quittingBundleIDs: Set<String> = []
    @State private var confirmQuitAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            bulkActionsRow
            appList
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
        .onAppear { reload() }
    }

    private var headerRow: some View {
        HStack {
            Image(systemName: "xmark.app")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text("Quit Apps")
                .font(TopBarStyle.label(12, .bold))
                .foregroundStyle(Theme.cloudPrimary)
            Spacer()
            Button {
                controller.closeQuitApps()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.cloudQuiet)
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close quit apps")
        }
    }

    private var bulkActionsRow: some View {
        let quitAllForeground: Color = confirmQuitAll ? .white : Color.red.opacity(0.92)
        let quitAllFill: Color = confirmQuitAll ? Color.red.opacity(0.85) : Color.red.opacity(0.16)
        return HStack(spacing: 6) {
            Button(confirmQuitAll ? "Confirm Quit All" : "Quit All") {
                if confirmQuitAll {
                    confirmQuitAll = false
                    let count = controller.quitAllApps()
                    topBar.show(.hint(count == 0 ? "No other apps to quit." : "Asked \(count) apps to quit."))
                    scheduleReload()
                } else {
                    confirmQuitAll = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(3))
                        confirmQuitAll = false
                    }
                }
            }
            .buttonStyle(PressableStyle())
            .font(TopBarStyle.label(10.5, .semibold))
            .foregroundStyle(quitAllForeground)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(quitAllFill))

            Button("Quit All Except Front") {
                confirmQuitAll = false
                let count = controller.quitAllApps(excludeFrontmost: true)
                topBar.show(.hint(count == 0 ? "No background apps to quit." : "Asked \(count) apps to quit."))
                scheduleReload()
            }
            .buttonStyle(PressableStyle())
            .font(TopBarStyle.label(10.5, .semibold))
            .foregroundStyle(Theme.cloudPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.10)))
            Spacer()
        }
    }

    private var appList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(apps, id: \.bundleID) { app in
                    appRow(app)
                }
                if apps.isEmpty {
                    Text("No other running apps.")
                        .font(TopBarStyle.label(11))
                        .foregroundStyle(Theme.cloudQuiet)
                        .padding(.vertical, 8)
                }
            }
        }
    }

    private func appRow(_ app: QuitAllPolicy.AppInfo) -> some View {
        let isProtected = excluded.contains(app.bundleID)
        let isQuitting = quittingBundleIDs.contains(app.bundleID)
        return HStack(spacing: 6) {
            Text(app.name)
                .font(TopBarStyle.label(11, .medium))
                .foregroundStyle(isQuitting ? Theme.cloudQuiet : Theme.cloudPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
            Button(isProtected ? "Kept" : "Keep") {
                controller.toggleExcludedQuitApp(app.bundleID)
                reload()
            }
            .buttonStyle(PressableStyle())
            .font(TopBarStyle.label(9.5, .semibold))
            .foregroundStyle(isProtected ? Theme.accent : Theme.cloudQuiet)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(isProtected ? 0.14 : 0.06)))
            Button(isQuitting ? "Quitting…" : "Quit") {
                quittingBundleIDs.insert(app.bundleID)
                _ = controller.quitApp(bundleID: app.bundleID)
                scheduleReload()
            }
            .disabled(isQuitting)
            .buttonStyle(PressableStyle())
            .font(TopBarStyle.label(9.5, .semibold))
            .foregroundStyle(isQuitting ? Theme.cloudQuiet : Theme.cloudPrimary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.1)))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    private func reload() {
        apps = controller.runningQuitCandidates()
        excluded = controller.excludedQuitApps()
        let activeIDs = Set(apps.map(\.bundleID))
        quittingBundleIDs = quittingBundleIDs.intersection(activeIDs)
    }

    private func scheduleReload() {
        reload()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            reload()
        }
    }
}

private struct CleaningLockOverlayView: View {
    let controller: QuickUtilitiesController

    private func openAccessibilitySettings() {
        controller.stopCleaningLock()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    var body: some View {
        if controller.cleaningOverlayStyle == .compactIndicator {
            HStack(spacing: 12) {
                Image(systemName: controller.cleaningTapActive ? "lock.rectangle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(controller.cleaningTapActive ? Theme.accent : Color.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text(controller.cleaningTapActive ? "Cleaning Lock Active" : "Global input not blocked")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                    Text(
                        controller.cleaningTapActive
                            ? "Hold Esc 2s to unlock (\(controller.cleaningSecondsLeft)s)"
                            : "Accessibility required to block global input (\(controller.cleaningSecondsLeft)s)"
                    )
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.75))
                    ProgressView(value: controller.cleaningEscapeProgress)
                        .frame(width: 160, height: 6)
                        .tint(Theme.accent)
                        .opacity(controller.cleaningEscapeProgress > 0 ? 1 : 0)
                }
                Spacer(minLength: 0)
                if !controller.cleaningTapActive {
                    Button("Accessibility") { openAccessibilitySettings() }
                        .buttonStyle(.bordered)
                    Button("Unlock") { controller.stopCleaningLock() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.92))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 12) {
                Image(systemName: controller.cleaningTapActive ? "lock.rectangle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(controller.cleaningTapActive ? Theme.accent : Color.orange)
                Text(controller.cleaningTapActive ? "Keyboard cleaning lock active" : "Global input not blocked")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Text(
                    controller.cleaningTapActive
                        ? "Hold Escape for 2 seconds to unlock, or wait \(controller.cleaningSecondsLeft)s."
                        : "Grant Accessibility to block global keyboard and trackpad input (\(controller.cleaningSecondsLeft)s)."
                )
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
                ProgressView(value: controller.cleaningEscapeProgress)
                    .frame(width: 180, height: 6)
                    .tint(Theme.accent)
                    .opacity(controller.cleaningEscapeProgress > 0 ? 1 : 0)
                if !controller.cleaningTapActive {
                    HStack(spacing: 10) {
                        Button("Open Accessibility") { openAccessibilitySettings() }
                            .buttonStyle(.bordered)
                        Button("Unlock now") { controller.stopCleaningLock() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(0.95))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
        }
    }
}

private final class CleaningLockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
