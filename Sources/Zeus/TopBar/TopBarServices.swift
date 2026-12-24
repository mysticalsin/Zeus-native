import AppKit
import CoreAudio
import AudioToolbox
import EventKit
import IOKit.ps
import Network
import ZeusCore

/// Feeds `TopBarModel` from the system. Every source is optional: nothing here asks for a
/// permission until the person opens the matching page and taps the button that needs it.
@MainActor
final class TopBarServices {
    let model: TopBarModel
    /// What the notch shows from Music, Spotify and later sources, and where a music command goes.
    let nowPlayingHub: NowPlayingHub
    private let musicFeed: MusicPlayerFeed
    private let browserFeed: BrowserMediaFeed
    /// A voice timer ran out (the voice says so; the notch cue and sound play either way).
    var onTimerFinished: () -> Void = {}
    private var timers: [Timer] = []
    private var clipboardPollTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var workspaceClipboardObservers: [NSObjectProtocol] = []
    private var workspaceLiveObservers: [NSObjectProtocol] = []
    private var distributedClipboardObservers: [NSObjectProtocol] = []
    private var flagsMonitor: Any?
    private var capsOn = NSEvent.modifierFlags.contains(.capsLock)
    private var lastChangeCount = NSPasteboard.general.changeCount
    /// The clipboard text Undo writes back. Paths and image bytes are not kept here.
    private var clipboardBaseline = ""
    private var clipboardAutoClearArm: ClipboardAutoClearPolicy.ArmState?
    private let eventStore = EKEventStore()
    private var volumeDevice = AudioObjectID(kAudioObjectUnknown)
    private var previousOutputMeta: (symbol: String, name: String)?
    private var defaultOutputWatchToken: DefaultOutputWatch.Token?
    private var volumeListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var lastVolume: Float32 = -1
    private var lastMuted = false
    private var weatherRetry = LiveDataRetrySchedule(delays: [2, 5, 12, 30, 60])
    private var weatherTask: Task<Void, Never>?
    private var weatherTaskGeneration: UInt64 = 0
    private var weatherRetryTask: Task<Void, Never>?
    private var networkMonitor: NWPathMonitor?
    private var lastNetworkSatisfied: Bool?
    private var lastBatteryCue: Int?
    private var keyMonitor: Any?
    private var systemKeyMonitor: Any?
    private var shiftGate = ShiftPeekGate()
    private var rainGate = RainAlertGate()
    private var hudMonitor: SystemHUDMonitor?
    private var intakeWatcher: AirDropScreenshotWatcher?
    private var intakeConfig: (airDrop: Bool, screenshot: Bool)?
    private(set) var flingService: FlingService?
    private var flingPrompts: FlingPromptPanelController?
    private var flingPapers: FlingPaperController?
    /// Whether the notch is open. Fling reads it only when background receiving is off.
    var notchIsOpen: @MainActor () -> Bool = { true }

    init(model: TopBarModel) {
        self.model = model
        nowPlayingHub = NowPlayingHub(model: model, ports: NowPlayingHub.livePorts(model: model))
        musicFeed = MusicPlayerFeed(hub: nowPlayingHub, model: model)
        browserFeed = BrowserMediaFeed(hub: nowPlayingHub, model: model)
    }

    func start() {
        nowPlayingHub.attach()
        model.chooseOutputDevice = { [weak self] in self?.showOutputDevices() }
        model.requestCalendarAccess = { [weak self] in self?.requestCalendar() }
        model.refreshWeather = { [weak self] in self?.fetchWeather(force: true) }
        model.fetchEvents = { [weak self] start, end in self?.events(from: start, to: end) ?? [] }
        model.createEvent = { [weak self] parsed in await self?.saveEvent(parsed) ?? .failed("Calendar isn't available.") }

        musicFeed.start()
        browserFeed.start()
        observeClipboard()
        observeCapsLock()
        observeVolume()
        let monitor = SystemHUDMonitor(model: model)
        hudMonitor = monitor
        monitor.start(volumeDevice: { [weak self] in self?.volumeDevice ?? AudioObjectID(kAudioObjectUnknown) },
                      currentVolume: { [weak self] in self?.currentVolume() })
        pollBattery()
        PowerMonitor.shared.onTopBarChange = { [weak self] in self?.pollBattery() }
        PowerMonitor.shared.start(for: .topBar)
        refreshCalendarIfAllowed()
        // Auto-pull every live TopBar feed on startup without waiting for a manual click (never prompts for OS permissions).
        fetchWeather(force: true)
        RemindersController.shared.refresh()
        NotificationsController.shared.refresh()
        if !TopBarStyle.isSnapshot {
            Task { await TodayController.shared.refresh(force: true) }
        }
        updateIntakeWatcher()
        updateFlingService()
        BannerAutoDismisser.shared.update()
        startLiveDataMonitors()

        every(1) { [weak self] in
            self?.tickFocus()
            self?.checkClipboardAutoClear()
        }
        every(60) { [weak self] in
            guard let self else { return }
            self.pollBattery()
            self.refreshCalendarIfAllowed()
            self.fetchWeather(force: false)
            RemindersController.shared.refresh()
            NotificationsController.shared.refresh()
            if !TopBarStyle.isSnapshot {
                Task { await TodayController.shared.refresh(force: false) }
            }
            self.updateIntakeWatcher()
            BannerAutoDismisser.shared.update()
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .EKEventStoreChanged, object: eventStore, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshCalendarIfAllowed() }
        })
        observers.append(center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleLiveDataWakeOrDayChange(forceWeather: true) }
        })
    }

    /// Watches sleep/wake and network reachability so every live feed reloads automatically when online or awake.
    private func startLiveDataMonitors() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspaceLiveObservers.append(wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleLiveDataWakeOrDayChange(forceWeather: true) }
            })
        }
        networkMonitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            MainActor.assumeIsolated {
                guard let self else { return }
                let wasSatisfied = self.lastNetworkSatisfied
                self.lastNetworkSatisfied = satisfied
                // Only reload on genuine offline -> online transitions (not the initial launch status callback).
                if satisfied && wasSatisfied == false {
                    self.handleLiveDataWakeOrDayChange(forceWeather: self.model.weather == nil)
                }
            }
        }
        monitor.start(queue: .main)
        networkMonitor = monitor
    }

    private func handleLiveDataWakeOrDayChange(forceWeather: Bool) {
        guard !TopBarStyle.isSnapshot else { return }
        weatherRetry.resetBackoff()
        fetchWeather(force: forceWeather || model.weather == nil)
        pollBattery()
        refreshCalendarIfAllowed()
        RemindersController.shared.refresh()
        NotificationsController.shared.refresh()
        Task { await TodayController.shared.refresh(force: true) }
        ArtworkStore.shared.retryAfterConnectivityChange(for: model.nowPlaying)
        LyricsStore.shared.retryIfUnavailable()
        UpdateCoordinator.shared.handleConnectivityOrWake()
    }

    /// Tears down all timers, monitors, observers, CoreAudio listeners, intake watcher, HUD monitor, and Fling.
    func stop() {
        weatherTaskGeneration &+= 1
        weatherTask?.cancel(); weatherTask = nil
        weatherRetryTask?.cancel(); weatherRetryTask = nil
        networkMonitor?.cancel(); networkMonitor = nil
        lastNetworkSatisfied = nil
        PowerMonitor.shared.onTopBarChange = {}
        PowerMonitor.shared.stop(for: .topBar)
        browserFeed.stop()
        musicFeed.stop()
        clipboardPollTimer?.invalidate()
        clipboardPollTimer = nil
        for timer in timers { timer.invalidate() }
        timers.removeAll()
        let center = NotificationCenter.default
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceClipboardObservers { wsCenter.removeObserver(observer) }
        workspaceClipboardObservers.removeAll()
        for observer in workspaceLiveObservers { wsCenter.removeObserver(observer) }
        workspaceLiveObservers.removeAll()
        let distCenter = DistributedNotificationCenter.default()
        for observer in distributedClipboardObservers { distCenter.removeObserver(observer) }
        distributedClipboardObservers.removeAll()
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let systemKeyMonitor { NSEvent.removeMonitor(systemKeyMonitor) }
        flagsMonitor = nil; keyMonitor = nil; systemKeyMonitor = nil
        removeVolumeListeners()
        if let token = defaultOutputWatchToken {
            DefaultOutputWatch.shared.unsubscribe(token)
            defaultOutputWatchToken = nil
        }
        volumeDevice = AudioObjectID(kAudioObjectUnknown)
        hudMonitor?.stop(); hudMonitor = nil
        intakeWatcher?.stop(); intakeWatcher = nil; intakeConfig = nil
        flingPrompts?.stop(); flingPrompts = nil
        flingPapers?.closeAll(); flingPapers = nil
        flingService?.stop(); flingService = nil
        MusicLaunchBlockerController.shared.stop()
        SleepBluetoothController.shared.stop()
        DisplayDeskController.shared.stop()
        ScreenUtilitiesController.shared.cancelOCRSelection()
        DockUtilityController.shared.stop()
        MouseUtilityController.shared.stop()
        KeyboardUtilityController.shared.stop()
        WindowUtilitiesController.shared.stop()
        AppWindowSwitcherController.shared.close()
        FinderUtilityController.shared.stop()
        CameraPreviewController.shared.close()
        CommandBarController.shared.close()
        QuickUtilitiesController.shared.stopCleaningLock()
        QuickUtilitiesController.shared.closeRadialMenu()
        QuickUtilitiesController.shared.closeScratchpad()
    }

    private func every(_ seconds: TimeInterval, _ body: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { _ in MainActor.assumeIsolated { body() } }
        timer.tolerance = min(seconds * 0.25, 10)
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    // MARK: Output devices

    private func showOutputDevices() {
        let devices = OutputDevices.all()
        let menu = NSMenu(title: "Output")
        for device in devices {
            let item = NSMenuItem(title: device.name, action: #selector(OutputDeviceTarget.choose(_:)), keyEquivalent: "")
            item.target = OutputDeviceTarget.shared
            item.representedObject = device.id
            item.state = device.isDefault ? .on : .off
            menu.addItem(item)
        }
        if devices.isEmpty { menu.addItem(withTitle: "No outputs found", action: nil, keyEquivalent: "") }
        model.menuOpen = true
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        model.menuOpen = false
    }

    // MARK: Clipboard (concealed and transient items, like passwords, are never kept)

    private static var clipboardPersistenceURL: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("clipboard-history.json")
    }

    private func startClipboardPolling() {
        guard clipboardPollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkClipboard() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        clipboardPollTimer = timer
    }

    private func pauseClipboardPolling() {
        clipboardPollTimer?.invalidate()
        clipboardPollTimer = nil
    }

    private func observeClipboard() {
        loadPersistedClipboardIfEnabled()
        // Installed after the load: saving while loading would drop entries whose files are away for now.
        model.onClipboardHistoryChange = { [weak self] in self?.savePersistedClipboardIfEnabled() }
        startClipboardPolling()
        let wsCenter = NSWorkspace.shared.notificationCenter
        let wsSleepObserver = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pauseClipboardPolling()
                self?.handleClipboardClearEvent(.sleep)
            }
        }
        let wsWakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.startClipboardPolling() }
        }
        workspaceClipboardObservers.append(contentsOf: [wsSleepObserver, wsWakeObserver])
        let distCenter = DistributedNotificationCenter.default()
        let lockObserver = distCenter.addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.pauseClipboardPolling()
                self?.handleClipboardClearEvent(.screenLock)
            }
        }
        let unlockObserver = distCenter.addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.startClipboardPolling() }
        }
        distributedClipboardObservers.append(contentsOf: [lockObserver, unlockObserver])
    }

    private func handleClipboardClearEvent(_ event: ClipboardAutoClearPolicy.ClearEvent) {
        let store = SettingsStore.shared
        guard ClipboardAutoClearPolicy.shouldClearForEvent(
            clearOnSleep: store.bool(ClipboardAutoClearPolicy.clearOnSleepSettingID),
            clearOnLock: store.bool(ClipboardAutoClearPolicy.clearOnLockSettingID),
            event: event
        ) else { return }
        let board = NSPasteboard.general
        clipboardAutoClearArm = nil
        board.clearContents()
        lastChangeCount = board.changeCount
        clipboardBaseline = ""
    }

    private func checkClipboard() {
        let board = NSPasteboard.general
        guard board.changeCount != lastChangeCount else { return }
        lastChangeCount = board.changeCount
        if model.suppressClipboardReceipt {
            model.suppressClipboardReceipt = false
            if let text = board.string(forType: .string) { clipboardBaseline = text }
            return
        }
        let types = board.types ?? []
        let skip = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"]
        if types.contains(where: { skip.contains($0.rawValue) }) {
            // Still arm auto-clear for passwords/concealed copies without recording them in Zeus history.
            armClipboardAutoClear(changeCount: board.changeCount)
            return
        }
        let frontApp = NSWorkspace.shared.frontmostApplication
        let app = frontApp?.localizedName
        let ignoredRaw = SettingsStore.shared.string(ClipboardAutoClearPolicy.ignoredAppsSettingID)
        if ClipboardAutoClearPolicy.shouldIgnoreApp(bundleID: frontApp?.bundleIdentifier, appName: app, ignoredRaw: ignoredRaw) {
            armClipboardAutoClear(changeCount: board.changeCount)
            return
        }
        let added: Bool
        var withheld: [String] = []
        switch ClipboardMedia.read(board) {
        case .files(let urls):
            FinderUtilityController.shared.updateClipboardImageState(false)
            added = model.clipboard.addFiles(urls.map(\.path), sourceApp: app)
            withheld = urls.map(\.path) + urls.map(\.lastPathComponent)
        case .image(let file, let width, let height):
            FinderUtilityController.shared.updateClipboardImageState(true)
            added = model.clipboard.addImage(file: file, width: width, height: height, sourceApp: app)
            withheld = [file]
        case .none:
            FinderUtilityController.shared.updateClipboardImageState(ClipboardMedia.hasImageWithoutFiles(board))
            guard var text = board.string(forType: .string) else { return }
            if SettingsStore.shared.bool(ClipboardAutoClearPolicy.autoCleanURLsSettingID) {
                var cleanedText: String?
                var detailHint = "Cleaned tracking URL."
                if let unwrapped = LinkClean.cleaned(text), unwrapped != LinkCleanBlankBox.trimmedLine(text) {
                    cleanedText = unwrapped
                }
                if let hit = ZeusRustToolsBridge.cleanURL(cleanedText ?? text),
                   (hit.status == .cleaned || hit.status == .plain),
                   hit.cleaned != text {
                    cleanedText = hit.cleaned
                    if hit.strippedCount > 0 {
                        detailHint = "Cleaned tracking parameters (\(hit.strippedCount))."
                    }
                }
                if let cleanedText, cleanedText != text {
                    text = cleanedText
                    board.clearContents()
                    board.setString(text, forType: .string)
                    lastChangeCount = board.changeCount
                    model.show(.hint(detailHint))
                }
            }
            added = model.clipboard.add(text, sourceApp: app)
            withheld = [text]
        }
        if added {
            ClipboardMedia.prune(keeping: model.clipboard.imageFilesInUse)
            let restore = clipboardBaseline
            let token = model.clipboard.entries.first?.id.uuidString ?? ""
            model.recordPrivateAction(kind: .clipboard, withheld: withheld, restore: restore, token: token)
            model.flash(.copySweep)
        }
        armClipboardAutoClear(changeCount: board.changeCount)
        if let text = board.string(forType: .string) { clipboardBaseline = text }
    }

    func syncClipboardAutoClear() {
        if SettingsStore.shared.bool(ClipboardAutoClearPolicy.enabledSettingID) {
            armClipboardAutoClear(changeCount: NSPasteboard.general.changeCount)
        } else {
            clipboardAutoClearArm = nil
        }
        if SettingsStore.shared.bool(ClipboardAutoClearPolicy.persistHistorySettingID) {
            savePersistedClipboardIfEnabled()
        } else {
            try? FileManager.default.removeItem(at: Self.clipboardPersistenceURL)
        }
    }

    private func loadPersistedClipboardIfEnabled() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA,
              SettingsStore.shared.bool(ClipboardAutoClearPolicy.persistHistorySettingID),
              let data = try? Data(contentsOf: Self.clipboardPersistenceURL),
              let saved = try? JSONDecoder().decode([ClipboardEntry].self, from: data) else { return }
        for entry in saved.reversed() {
            let added: Bool
            switch entry.kind {
            case .text, .link:
                added = model.clipboard.add(entry.text, sourceApp: entry.sourceApp, at: entry.date)
            case .file:
                let existing = entry.filePaths.filter { FileManager.default.fileExists(atPath: $0) }
                added = existing.isEmpty ? false : model.clipboard.addFiles(existing, sourceApp: entry.sourceApp, at: entry.date)
            case .image:
                added = false
            }
            if added, entry.pinned, let first = model.clipboard.entries.first {
                model.clipboard.togglePin(first.id)
            }
        }
    }

    private nonisolated static let clipboardPersistQueue = DispatchQueue(label: "zeus.clipboard.persist", qos: .utility)

    func savePersistedClipboardIfEnabled() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        let url = Self.clipboardPersistenceURL
        guard SettingsStore.shared.bool(ClipboardAutoClearPolicy.persistHistorySettingID) else {
            Self.clipboardPersistQueue.async {
                try? FileManager.default.removeItem(at: url)
            }
            return
        }
        let persistable = model.clipboard.entries.filter {
            $0.kind == .text || $0.kind == .link || $0.kind == .file
        }
        Self.clipboardPersistQueue.async {
            guard let data = try? JSONEncoder().encode(persistable) else { return }
            Self.writeOwnerOnlyAtomic(data, to: url)
        }
    }

    nonisolated static func writeOwnerOnlyAtomic(_ data: Data, to url: URL) {
        try? writeOwnerOnlyAtomicThrowing(data, to: url)
    }

    nonisolated static func writeOwnerOnlyAtomicThrowing(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        do {
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: url)
            }
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    private func armClipboardAutoClear(changeCount: Int) {
        if SettingsStore.shared.bool(ClipboardAutoClearPolicy.enabledSettingID) {
            let seconds = ClipboardAutoClearPolicy.seconds(
                forChoice: SettingsStore.shared.string(ClipboardAutoClearPolicy.durationSettingID)
            )
            clipboardAutoClearArm = ClipboardAutoClearPolicy.ArmState(
                changeCount: changeCount,
                armedAt: Date(),
                durationSeconds: seconds
            )
        } else {
            clipboardAutoClearArm = nil
        }
    }

    private func checkClipboardAutoClear() {
        let enabled = SettingsStore.shared.bool(ClipboardAutoClearPolicy.enabledSettingID)
        guard enabled, let arm = clipboardAutoClearArm else {
            if !enabled { clipboardAutoClearArm = nil }
            return
        }
        let board = NSPasteboard.general
        guard ClipboardAutoClearPolicy.shouldClear(
            enabled: enabled,
            arm: arm,
            currentChangeCount: board.changeCount,
            now: Date()
        ) else {
            if board.changeCount != arm.changeCount { clipboardAutoClearArm = nil }
            return
        }
        clipboardAutoClearArm = nil
        board.clearContents()
        lastChangeCount = board.changeCount
        clipboardBaseline = ""
    }

    // MARK: Caps Lock

    private func observeCapsLock() {
        AccessibilityGate.whenTrusted { [weak self] in self?.observeKeys() }
    }

    private func observeKeys() {
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let on = flags.contains(.capsLock)
            let shiftAlone = flags.subtracting(.capsLock) == .shift
            MainActor.assumeIsolated {
                guard let self else { return }
                self.shift(down: shiftAlone)
                guard on != self.capsOn else { return }
                self.capsOn = on
                self.model.show(.capsLock(on))
                self.model.flash(.capsLock(on))
            }
        }
        // ⌘ shortcut peeks, and any key cancels a pending Shift peek. Needs Accessibility; silent without it.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let command = flags.contains(.command) && !flags.contains(.control) && !flags.contains(.option)
            let chars = event.charactersIgnoringModifiers ?? ""
            let shift = flags.contains(.shift)
            let code = event.keyCode
            MainActor.assumeIsolated {
                guard let self else { return }
                self.shiftGate.otherKey()
                if code == 144 || code == 145 { self.brightnessChanged() }
                if PrivateActionLedger.claimsUndo(characters: chars, command: command, shift: shift,
                                                   option: flags.contains(.option), control: flags.contains(.control),
                                                   decisionRowVisible: self.model.decisionRowOwnsUndo,
                                                   receiptVisible: self.model.actionReceipts.current != nil,
                                                   panelOpen: self.notchIsOpen()) {
                    self.model.performPrivateUndo()
                    return
                }
                guard command, let peek = ShortcutPeek.lookup(chars, shift: shift),
                      SettingsStore.shared.bool("lights.shortcutPeeks") else { return }
                self.model.show(.shortcut(peek))
                self.model.flash(.shortcut(peek.motion))
            }
        }
        // Brightness keys arrive as system-defined events (subtype 8, key 2 up / 3 down).
        systemKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            guard event.subtype.rawValue == 8 else { return }
            let key = (event.data1 & 0xFFFF0000) >> 16
            let down = ((event.data1 & 0xFF00) >> 8) == 0xA
            guard down, key == 2 || key == 3 else { return }
            MainActor.assumeIsolated { self?.brightnessChanged() }
        }
    }

    private func shift(down: Bool) {
        shiftGate.shift(down: down, at: Date())
        guard down else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(520))
            guard let self, self.shiftGate.fire(at: Date()) else { return }
            self.model.flash(.shiftCrest)
        }
    }

    private func brightnessChanged() {
        hudMonitor?.brightnessAccelerator()
    }

    // MARK: Volume (Core Audio listener on the default output)

    private func observeVolume() {
        defaultOutputWatchToken = DefaultOutputWatch.shared.subscribe { [weak self] in
            Task { @MainActor [weak self] in
                self?.attachVolumeListener()
            }
        }
        attachVolumeListener()
    }

    private func removeVolumeListeners() {
        for (device, address, block) in volumeListeners {
            var mutable = address
            AudioObjectRemovePropertyListenerBlock(device, &mutable, .main, block)
        }
        volumeListeners.removeAll()
    }

    private func attachVolumeListener() {
        guard let device = DefaultOutput.current(),
              device != volumeDevice else { return }
        let priorMeta = previousOutputMeta
        removeVolumeListeners()
        volumeDevice = device
        let currentMeta = Self.outputDeviceMeta(for: device)
        previousOutputMeta = currentMeta
        if let priorMeta, SettingsStore.shared.bool("audio.headphoneQuiet"),
           let current = currentVolume() {
            let ceiling = HeadphoneQuiet.parseCeiling(SettingsStore.shared.string(HeadphoneQuiet.ceilingSettingID))
            if let drop = HeadphoneQuiet.drop(symbol: priorMeta.symbol, name: priorMeta.name, current: String(current), ceiling: ceiling) {
                SystemVolumeControl.setScalar(Float(drop.unit), device: device)
            }
        }
        lastVolume = currentVolume() ?? -1
        lastMuted = isMuted()
        model.outputMuted = lastMuted
        VoiceLog.log("cue", "volume listener on output device \(device), volume \(lastVolume)")
        // The virtual main volume is synthesized by AudioHardwareService and often never notifies;
        // the device's own scalar volume (main element and the stereo channels) does. Listen to all.
        let listens: [(AudioObjectPropertySelector, AudioObjectPropertyElement)] = [
            (kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyVolumeScalar, 1), (kAudioDevicePropertyVolumeScalar, 2),
            (kAudioDevicePropertyMute, kAudioObjectPropertyElementMain),
        ]
        for (selector, element) in listens {
            var volumeAddress = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
            guard AudioObjectHasProperty(device, &volumeAddress) else { continue }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.volumeChanged() }
            }
            if AudioObjectAddPropertyListenerBlock(device, &volumeAddress, .main, block) == noErr {
                volumeListeners.append((device, volumeAddress, block))
            }
        }
        // Also watch output data source so unplugging wired 3.5 mm headphones ('hdpn' -> 'ispk') triggers headphoneQuiet.
        var sourceAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(device, &sourceAddress) {
            let sourceBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.outputDataSourceChanged() }
            }
            if AudioObjectAddPropertyListenerBlock(device, &sourceAddress, .main, sourceBlock) == noErr {
                volumeListeners.append((device, sourceAddress, sourceBlock))
            }
        }
    }

    private func outputDataSourceChanged() {
        guard volumeDevice != AudioObjectID(kAudioObjectUnknown) else { return }
        let priorMeta = previousOutputMeta
        let currentMeta = Self.outputDeviceMeta(for: volumeDevice)
        previousOutputMeta = currentMeta
        if let priorMeta, currentMeta?.symbol == "speaker.wave.2",
           SettingsStore.shared.bool("audio.headphoneQuiet"),
           let current = currentVolume() {
            let ceiling = HeadphoneQuiet.parseCeiling(SettingsStore.shared.string(HeadphoneQuiet.ceilingSettingID))
            if let drop = HeadphoneQuiet.drop(symbol: priorMeta.symbol, name: priorMeta.name, current: String(current), ceiling: ceiling) {
                SystemVolumeControl.setScalar(Float(drop.unit), device: volumeDevice)
            }
        }
    }

    private func currentVolume() -> Float32? {
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                 mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(volumeDevice, &address, 0, nil, &size, &volume) == noErr else { return nil }
        return volume
    }

    private func isMuted() -> Bool {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(volumeDevice, &address, 0, nil, &size, &muted) == noErr else { return false }
        return muted != 0
    }

    private func volumeChanged() {
        guard let volume = currentVolume() else { return }
        let muted = isMuted()
        defer { lastVolume = volume; lastMuted = muted }
        // Only a real level or mute-edge change; a stuck mute must not re-enter on every CoreAudio callback.
        guard abs(volume - lastVolume) > 0.001 || muted != lastMuted else { return }
        model.outputMuted = muted
        if muted { InstalledTalkCuePlayer.shared.stopAmbient() }
        hudMonitor?.volumeChanged(volume: volume, muted: muted)
    }

    private static func outputDeviceMeta(for device: AudioObjectID) -> (symbol: String, name: String)? {
        guard device != AudioObjectID(kAudioObjectUnknown) else { return nil }
        let name = OutputDevices.all().first(where: { $0.id == device })?.name ?? ""
        let lower = name.lowercased()
        let symbol: String
        if lower.contains("airpods max") {
            symbol = "airpodsmax"
        } else if lower.contains("airpods pro") {
            symbol = "airpodspro"
        } else if lower.contains("airpods") {
            symbol = "airpods"
        } else if lower.contains("beats") {
            symbol = "beats.headphones"
        } else if lower.contains("headphone") || lower.contains("earbud") || lower.contains("headset") {
            symbol = "headphones"
        } else {
            var source: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDataSource,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            // 'hdpn' (0x6864706E) is macOS Core Audio's wired headphone jack data source.
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &source) == noErr, source == 0x6864706E {
                symbol = "headphones"
            } else {
                symbol = "speaker.wave.2"
            }
        }
        return (symbol, name)
    }

    // MARK: Battery

    private func pollBattery() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (info[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let level = current * 100 / max
            let charging = info[kIOPSIsChargingKey] as? Bool ?? false
            let plugged = (info[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let previous = model.battery
            if previous?.level != level || previous?.charging != charging || previous?.pluggedIn != plugged {
                model.battery = .init(level: level, charging: charging, pluggedIn: plugged)
            }
            if let previous, previous.pluggedIn != plugged {
                if plugged { model.show(.charging(level)) }
                model.flash(.battery(level: Double(level) / 100, charging: plugged))
            } else if !plugged, level <= 10, lastBatteryCue != level {
                lastBatteryCue = level
                model.show(.lowBattery(level))
            }
            return
        }
    }

    // MARK: Calendar and reminders (EventKit). Prompted only from an explicit user Agenda/Calendar button.

    private func requestCalendar() {
        Task { @MainActor in
            let already = EKEventStore.authorizationStatus(for: .event) == .fullAccess
            let events: Bool
            if already {
                events = true
            } else if CalendarAccessPolicy.mayRequestFullAccess(.agendaToggle) {
                events = (try? await eventStore.requestFullAccessToEvents()) ?? false
            } else {
                events = false
            }
            _ = try? await eventStore.requestFullAccessToReminders()
            model.calendarAccess = events ? .granted : .denied
            refreshCalendarIfAllowed()
        }
    }

    /// Events between two dates, as the page shows them (nothing without full access; never asks).
    private func events(from start: Date, to end: Date) -> [TopBarModel.CalendarItem] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
        return eventStore.events(matching: predicate)
            .filter { $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }
            .prefix(300)
            .map(Self.item)
    }

    private static func item(_ event: EKEvent) -> TopBarModel.CalendarItem {
        TopBarModel.CalendarItem(
            id: event.eventIdentifier ?? UUID().uuidString, title: event.title ?? "Event",
            start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
            colorHex: hex(event.calendar?.color), location: event.location,
            meetingURL: event.url.flatMap { MeetingLink.find(in: [$0.absoluteString]) } ?? MeetingLink.find(in: [event.location, event.notes]),
            calendarName: event.calendar?.title, notes: event.notes
        )
    }

    /// Saves an event on the default calendar. Full calendar access is not asked here. Without a grant
    /// already on the Mac, the save reports that access is needed.
    private func saveEvent(_ parsed: CalendarQuickAdd.Parsed) async -> TopBarModel.EventCreateResult {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            break
        case .notDetermined:
            guard CalendarAccessPolicy.mayRequestFullAccess(.topBar) else {
                model.calendarAccess = .denied
                return .needsAccess
            }
            let granted = (try? await eventStore.requestFullAccessToEvents()) ?? false
            guard granted else { model.calendarAccess = .denied; return .needsAccess }
            model.calendarAccess = .granted
        default:
            model.calendarAccess = .denied
            return .needsAccess
        }
        guard let calendar = eventStore.defaultCalendarForNewEvents else { return .failed("No calendar accepts new events. Add one in Calendar.") }
        let event = EKEvent(eventStore: eventStore)
        event.calendar = calendar
        event.title = parsed.title
        event.startDate = parsed.start
        event.endDate = parsed.end
        event.isAllDay = parsed.isAllDay
        do {
            try eventStore.save(event, span: .thisEvent)
        } catch {
            return .failed("The calendar wouldn't save that event.")
        }
        refreshCalendarIfAllowed()
        return .created(id: event.eventIdentifier ?? "")
    }

    private func refreshCalendarIfAllowed() {
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 2, to: start) ?? start

        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess:
            model.calendarAccess = .granted
            let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
            model.events = eventStore.events(matching: predicate)
                .filter { $0.status != .canceled }
                .sorted { $0.startDate < $1.startDate }
                .prefix(20)
                .map(Self.item)
            model.refreshCalendarMonth()
        case .denied, .restricted, .writeOnly:
            model.calendarAccess = .denied
        default:
            model.calendarAccess = .unknown
        }

        // Reminders permission is independent of Calendar permission: always load if Reminders is granted.
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return }
        let reminderPredicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        eventStore.fetchReminders(matching: reminderPredicate) { [weak self] reminders in
            let items = (reminders ?? []).prefix(20).map {
                TopBarModel.ReminderItem(id: $0.calendarItemIdentifier, title: $0.title ?? "Reminder",
                                         due: $0.dueDateComponents?.date, done: $0.isCompleted)
            }
            Task { @MainActor [weak self] in self?.model.reminders = Array(items) }
        }
    }

    private static func hex(_ color: NSColor?) -> UInt32 {
        guard let rgb = color?.usingColorSpace(.sRGB) else { return 0x4DA3FF }
        return UInt32(rgb.redComponent * 255) << 16 | UInt32(rgb.greenComponent * 255) << 8 | UInt32(rgb.blueComponent * 255)
    }

    // MARK: Weather (Open-Meteo: free, no key; the city comes from Settings or the time zone)

    private func fetchWeather(force: Bool) {
        guard !TopBarStyle.isSnapshot else { return }
        guard weatherRetry.shouldRefresh(hasData: model.weather != nil, refreshInterval: 20 * 60, force: force) else { return }
        if !force && weatherTask != nil { return }
        let configured = model.weatherCity.trimmingCharacters(in: .whitespacesAndNewlines)
        let city = configured.isEmpty ? Self.cityFromTimeZone() : configured
        guard !city.isEmpty else { return }

        weatherRetryTask?.cancel()
        weatherRetryTask = nil
        weatherTaskGeneration &+= 1
        let gen = weatherTaskGeneration
        weatherTask?.cancel()
        weatherTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.weatherTaskGeneration == gen {
                    self.weatherTask = nil
                }
            }
            do {
                let place = try await Self.geocode(city)
                guard !Task.isCancelled, self.weatherTaskGeneration == gen else { return }
                let (data, _) = try await URLSession.shared.data(from: WeatherSnapshot.url(latitude: place.lat, longitude: place.lon))
                guard !Task.isCancelled, self.weatherTaskGeneration == gen else { return }
                let snapshot = try WeatherSnapshot.decode(data)
                self.weatherRetry.recordSuccess()
                self.model.weather = snapshot
                if let minutes = self.rainGate.minutesUntilRain(snapshot) { self.model.show(.rain(minutes: minutes)) }
                self.model.weatherPlace = place.name
                self.model.weatherError = nil
            } catch {
                guard !Task.isCancelled, self.weatherTaskGeneration == gen else { return }
                if self.model.weather == nil {
                    self.model.weatherError = "Retrying live weather..."
                }
                let delay = self.weatherRetry.recordFailure()
                self.weatherRetryTask?.cancel()
                self.weatherRetryTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let self else { return }
                    self.weatherRetryTask = nil
                    self.fetchWeather(force: true)
                }
            }
        }
    }

    /// "America/Sao_Paulo" → "Sao Paulo". Good enough for a zero-setup default.
    static func cityFromTimeZone() -> String {
        let id = TimeZone.current.identifier
        guard id.contains("/") else { return "" }
        return String(id.split(separator: "/").last ?? "").replacingOccurrences(of: "_", with: " ")
    }

    private struct Place: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
        var lat: Double { latitude }
        var lon: Double { longitude }
    }

    private static func geocode(_ city: String) async throws -> Place {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        parts.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1")]
        struct Response: Decodable { let results: [Place]? }
        let (data, _) = try await URLSession.shared.data(from: parts.url!)
        guard let place = try JSONDecoder().decode(Response.self, from: data).results?.first else {
            throw URLError(.cannotFindHost)
        }
        return place
    }

    // MARK: Fling

    /// Builds Fling once and lets Settings drive it. Nothing listens until `fling.enabled` is on.
    func updateFlingService() {
        if flingService == nil {
            let service = FlingService(model: model, transport: FlingService.liveEndpoint())
            service.notchIsOpen = { [weak self] in self?.notchIsOpen() ?? true }
            model.shelfPersistence = FlingShelfPersistence(url: FlingService.supportDirectory.appendingPathComponent("Shelf/shelf.json"))
            model.loadPersistedShelf()
            model.fling = service
            flingService = service
            FlingService.current = service
            flingPrompts = FlingPromptPanelController(fling: service)
            let papers = FlingPaperController()
            flingPapers = papers
            service.presentPapers = { [weak papers] urls, peer in papers?.show(urls: urls, from: peer) }
            service.observeSettings()
        }
        flingService?.reconfigure()
    }

    // MARK: Intake (AirDrop and Screenshots)

    func updateIntakeWatcher() {
        let store = SettingsStore.shared
        let airDropEnabled = store.bool("lights.airDrop") && FolderAccess.status(for: .downloads) == .granted
        let screenshotEnabled = store.bool("lights.screenshot") && FolderAccess.status(for: .desktop) == .granted

        guard airDropEnabled || screenshotEnabled else {
            intakeWatcher?.stop()
            intakeWatcher = nil
            intakeConfig = nil
            return
        }
        if let current = intakeConfig, current.airDrop == airDropEnabled, current.screenshot == screenshotEnabled, intakeWatcher != nil {
            return
        }
        intakeConfig = (airDropEnabled, screenshotEnabled)
        intakeWatcher?.stop()
        intakeWatcher = AirDropScreenshotWatcher(
            watchDownloads: airDropEnabled,
            watchScreenshots: screenshotEnabled,
            onAirDrop: { [weak self] url in
                MainActor.assumeIsolated {
                    self?.model.addToShelf([url], isAirDrop: true)
                }
            },
            onScreenshot: { [weak self] url in
                MainActor.assumeIsolated {
                    self?.model.show(.screenshot(title: url.lastPathComponent))
                    self?.model.addToShelf([url], isAirDrop: false)
                }
            }
        )
    }

    // MARK: Focus

    private func tickFocus() {
        guard model.focus.phase != .idle else { return }
        let plainTimer = model.focus.isPlainTimer
        guard let finished = model.focus.tick() else { return }
        if plainTimer {
            model.show(.focusFinished("Time's up."))
            onTimerFinished()
        } else {
            model.show(.focusFinished(finished == .focus ? "Focus done. Take a break." : "Break over. Back to it."))
            model.speakFocus(finished == .focus ? .focusDone : .breakOver)
        }
    }
}

