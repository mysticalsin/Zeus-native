import AppKit
import Carbon.HIToolbox
import SwiftUI
import ZeusCore
import ZeusWhisperKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// What this launch may start. `.normal` (the default) allows everything, as before.
    private let policy: StartupPolicy
    private func on(_ service: StartupService) -> Bool { policy.allows(service) }

    init(policy: StartupPolicy = .normal) {
        self.policy = policy
        // Preferences.shared writes the talk key's default when it is missing, so a QA startup (panel denied,
        // the only user) never builds it. Normal mode builds it first, as the property initializer did.
        preferences = policy.allows(.panelUI) ? Preferences.shared : nil
        // ChatWindowController() builds ChatModel.shared, which reads the chat history from disk, so a QA
        // startup (chat window denied) never builds it. Normal mode builds it here, as before.
        chatWindow = policy.allows(.chatWindow) ? ChatWindowController() : nil
        super.init()
    }

    private var statusItem: NSStatusItem!
    private var menuBarMeters: MenuBarMetersController?
    private var menuBarSound: MenuBarSoundController?
    /// menuBarSnap: snap actions on the existing Zeus icon. Nil when a QA startup denies it.
    private var menuBarSnap: MenuBarSnapController?
    private var panel: MenuBarPanel!
    private var menuBarClipboard: MenuBarClipboardController?
    private let preferences: Preferences?
    private let connections = ConnectionsModel()
    private let buddy = BuddyController()
    private let notch = NotchController()
    /// Closes the notch and caption after a finished task when the bolt is not always on.
    private var taskDismiss: Task<Void, Never>?
    private let permissions = PermissionsModel()
    private let hotkey = HotkeyMonitor()
    /// One microphone prompt for a run of talk presses, and one start when it returns.
    private var hotkeyPermissions = HotkeyPermissionPass()
    /// menuBarAppSwitcher: front app on the existing Zeus icon. Nil when a QA startup denies it.
    private var menuBarAppSwitcher: MenuBarAppSwitcherController?
    /// menuBarNightShift: Night Shift on the existing Zeus icon. Nil when a QA startup denies it.
    private var menuBarNightShift: MenuBarNightShiftController?
    /// menuBarFocus: Focus state on the existing Zeus icon. Nil when a QA startup denies it.
    private var menuBarFocus: MenuBarFocusController?
    /// menuBarBrightness: display brightness on the existing Zeus icon. Nil when a QA startup denies it.
    private var menuBarBrightness: MenuBarBrightnessController?
    /// menuBarTrueTone: True Tone on the existing Zeus icon. Nil when a QA startup denies it.
    private var menuBarTrueTone: MenuBarTrueToneController?
    private var talkChordDefaultsObserver: NSObjectProtocol?
    /// The talk chord and the second talk key as the last sync point worked them out. The talk monitor reads them on every key
    /// event and hold tick, so they are stored here and never worked out in the key path (no access check, no Carbon call).
    private var cachedTalkChord: Shortcut?
    private var cachedSecondTalkKey: Shortcut?
    private var cancelTalkChordVoiceOverWatch: (() -> Void)?
    private var demo: DemoDirector!
    private var voice: VoiceTurnController!
    private var agentServer: AgentEventServer!
    private var commands: CommandCenter!
    private let topBar = TopBarModel()
    private let earbudsNotch = EarbudsNotchPresenter()
    private let earbudsWatch = EarbudsOutputWatch()
    private var topBarServices: TopBarServices!
    private var dictation: DictationController!
    private var teleprompter: TeleprompterController!
    private let keepAwake = KeepAwake()
    private let chatWindow: ChatWindowController?
    private var explanation: ExplanationController?
    private var pointing: PointingController?
    private var pointingProviders: PointingProviders?
    private var pointingMicIndicator = MicIndicator()
    private var pointingSettingsObserver: NSObjectProtocol?
    private var tilingSettingsObserver: NSObjectProtocol?
    private var syncingDictationPreset = false
    private var explanationQuitToken: UUID?
    /// The per-app equaliser. Built with its live ports; only the owner's switch starts it, live or as stored at launch.
    private var equaliser: EqualiserController?
    private var explanationDeletionTasks: [UUID: Task<Void, Never>] = [:]
    /// History UUID -> conversation UUID. Retained until exact deletion succeeds.
    private var failedExplanationDeletions: [UUID: UUID] = [:]

    private var recordingQuitWaiting = false
    private static let quitNoticeKey = "quit.unfinishedRecording"
    private static let quitWaitSeconds = 60.0

    /// Quit, log out and restart all come here. A live recording is finished first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if recordingQuitWaiting { return .terminateLater }
        // A QA startup without the panel has no recorders and must not read saved meetings.
        guard on(.notchUI) else { return terminateAfterSaves(sender) }
        let wait = quitRecordingWait()
        guard let reason = wait.reason else { return terminateAfterSaves(sender) }
        recordingQuitWaiting = true
        topBar.show(.hint(reason))
        Task { @MainActor [weak self] in
            guard let self else { return sender.reply(toApplicationShouldTerminate: true) }
            await self.finishRecordings(wait)
            self.recordingQuitWaiting = false
            if self.terminateAfterSaves(sender) == .terminateNow { sender.reply(toApplicationShouldTerminate: true) }
        }
        return .terminateLater
    }

    private func quitRecordingWait() -> QuitRecordingWait {
        let scribe = ScribeController.shared
        return QuitRecordingWait(scribe: scribe.phase, scribeSaveFailed: scribe.completionSaveIssue != nil,
                                 screenRecording: RecordlyController.shared.isCaptureBusy)
    }

    /// Ends both recorders and waits, for a bounded time. Zeus then quits either way, and says where
    /// anything unfinished is (now, and again at the next launch).
    private func finishRecordings(_ wait: QuitRecordingWait) async {
        let scribe = ScribeController.shared
        let screen = RecordlyController.shared
        if wait.meeting { scribe.finishForQuit() }
        if wait.screen { Task { await screen.finishForQuit() } }
        let finished = await QuitRecordingWait.wait(
            limit: Self.quitWaitSeconds, step: 0.2,
            sleep: { try? await Task.sleep(for: .seconds($0)) },
            done: { self.quitRecordingWait().isEmpty })
        var notices: [String] = []
        if !finished {
            if scribe.phase.isActive {
                scribe.keepTranscriptForQuit()
                notices.append("Zeus quit before your meeting notes were ready. The transcript is under Meetings.")
            }
            if screen.isCaptureBusy {
                let folder = RecordlyCheckpointStore.productionMediaRootURL()?.path ?? "the Zeus recordings folder"
                notices.append("Zeus quit before your screen recording was finished. The partial file is in \(folder).")
            }
        }
        if wait.meeting, let unsaved = scribe.unsavedMeetings.first { notices.append(unsaved.message) }
        if wait.screen, let problem = screen.failureReason { notices.append(problem) }
        guard !notices.isEmpty else { return }
        let notice = notices.joined(separator: " ")
        UserDefaults.standard.set(notice, forKey: Self.quitNoticeKey)
        topBar.show(.hint(notice))
        try? await Task.sleep(for: .seconds(4))
    }

    /// What the last quit could not finish, said once.
    private func showQuitNotice() {
        guard let notice = UserDefaults.standard.string(forKey: Self.quitNoticeKey) else { return }
        UserDefaults.standard.removeObject(forKey: Self.quitNoticeKey)
        topBar.show(.hint(notice))
    }

    private func terminateAfterSaves(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let chat = on(.chatWindow) ? ChatModel.shared : nil
        chat?.retryVisualConversationLinks()
        for (historyID, id) in failedExplanationDeletions where explanationDeletionTasks[historyID] == nil {
            deleteExplanationHistory(id, historyID: historyID)
        }
        explanation?.beginClosing()
        let pending = {
            self.explanation?.hasUnsavedHistory == true || chat?.hasUnsavedVisualLinks == true
                || !self.failedExplanationDeletions.isEmpty || !self.explanationDeletionTasks.isEmpty
        }
        guard pending() else { return .terminateNow }
        guard explanationQuitToken == nil else { return .terminateLater }
        let token = UUID(); explanationQuitToken = token
        Task { @MainActor [weak self] in
            await self?.explanation?.flushPendingSaves()
            guard let self, self.explanationQuitToken == token else { return }
            for deletion in Array(self.explanationDeletionTasks.values) { await deletion.value }
            guard self.explanationQuitToken == token else { return }
            chat?.retryVisualConversationLinks()
            self.explanationQuitToken = nil
            if pending() {
                self.explanation?.resumeAfterCancelledQuit()
                self.topBar.show(.hint("Zeus is waiting for explanation saves or deletions. Resolve the storage error before quitting."))
            }
            sender.reply(toApplicationShouldTerminate: !pending())
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, self.explanationQuitToken == token else { return }
            self.explanationQuitToken = nil
            self.explanation?.resumeAfterCancelledQuit()
            self.topBar.show(.hint("Saving the explanation is taking longer than expected. Zeus stayed open to preserve it."))
            sender.reply(toApplicationShouldTerminate: false)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        avatarFeedTimer?.invalidate()
        avatarFeedTimer = nil
        sensitiveCueTask?.cancel()
        sensitiveCueTask = nil
        if let observer = talkChordDefaultsObserver { NotificationCenter.default.removeObserver(observer); talkChordDefaultsObserver = nil }
        if let observer = pointingSettingsObserver { NotificationCenter.default.removeObserver(observer); pointingSettingsObserver = nil }
        if let observer = tilingSettingsObserver { NotificationCenter.default.removeObserver(observer); tilingSettingsObserver = nil }
        cancelTalkChordVoiceOverWatch?()
        cancelTalkChordVoiceOverWatch = nil
        // The sound readout's timer goes with the process. The icon itself is the status item.
        menuBarSound?.stop()
        // Quitting while Zeus listens or speaks must not leave the Mac's output at the lowered volume.
        SystemAudioDucker.end()
        explanation?.stop()
        pointing?.stop()
        WhiteboardGlassOverlay.shared.hide()
        // Every shaping tap is destroyed and the claim released, so no app is left muted.
        equaliser?.shutdown()
        // The copy readout's timer goes with the process. The icon itself is the status item.
        menuBarClipboard?.stop()
        topBarServices?.stop()
        if on(.facePresence) { FacePresenceController.shared.stop() }
        if on(.notchUI) { notch.stop() }
        if on(.buddy) { buddy.stop() }
        if on(.lockChimes) { LockChimeController.shared.stop() }
        // Tiling removes its key tap, observers and overlays. It never moves a window on the way out. The controller
        // is not even made when the service is denied.
        if on(.tiling) { TilingController.shared.stop() }
        // A lid-closed session puts sleep, sound, Low Power and frozen apps back before Zeus goes.
        if on(.insomniaShutdown) { InsomniaController.shared.shutdown() }
        // The meters item and its two-second refresh go with the process.
        menuBarMeters?.stop()
        // menuBarSnap: the snap actions go with the process. The icon stays the status item.
        menuBarSnap?.stop()
        // A Memory edit typed inside its 600 ms pause is written before Zeus goes.
        if on(.panelUI) { WikiController.shared.flushEdit() }
        // menuBarAppSwitcher: the front-app watch ends with the process. The icon stays the status item.
        menuBarAppSwitcher?.stop()
        // menuBarNightShift: the readout ends with the process. The icon stays the status item.
        menuBarNightShift?.stop()
        // menuBarFocus: the Focus readout ends with the process. The icon stays the status item.
        menuBarFocus?.stop()
        // menuBarBrightness: the brightness watch ends with the process. The icon stays the status item.
        menuBarBrightness?.stop()
        // menuBarTrueTone: the True Tone watch ends with the process. The icon stays the status item.
        menuBarTrueTone?.stop()
        MusicLaunchBlockerController.shared.stop()
        SleepBluetoothController.shared.stop()
        DockUtilityController.shared.stop()
        MouseUtilityController.shared.stop()
        BrowserPageWatchController.shared.stop()
        KeyboardUtilityController.shared.stop()
        WindowUtilitiesController.shared.stop()
        AppWindowSwitcherController.shared.close()
        FinderUtilityController.shared.stop()
        CameraPreviewController.shared.close()
        QuickUtilitiesController.shared.stopCleaningLock()
        QuickUtilitiesController.shared.closeRadialMenu()
        QuickUtilitiesController.shared.closeScratchpad()
        QuickUtilitiesController.shared.closeQuickToggles()
        QuickUtilitiesController.shared.closeQuitApps()
        QuickPanelController.shared.close()
        FloatingShelfController.shared.stop()
        FloatingShelfController.shared.close()
        WallpaperController.shared.stop()
        NotchWatchController.shared.stopWatching()
        ConnectedDevicesSampler.shared.stop()
        AudioPriorityController.shared.stop()
        CommandBarController.shared.close()
        ScreenUtilitiesController.shared.cancelOCRSelection()
        ScreenUtilitiesController.shared.closeColorHUD()
        CaptureEditorController.shared.closeSelector()
        CaptureEditorController.shared.closeEditor()
        CaptureEditorController.shared.stopScrollingCapture()
        CaptureEditorController.shared.closeAllPinned()
        MediaToolsController.shared.close()
        MaintenanceController.shared.closeWindow()
        MaintenanceController.shared.syncCleanerReminder(topBar: nil)
        DisplayDeskController.shared.stop()
        FanControlController.shared.stop(immediate: true)
        KeepAwakeSession.shared.stopAutoTriggers()
        GeminiVoiceStudio.shared.stopAudio()
        OpenAILiveController.shared.stop()
        GeminiLiveController.shared.stop()
        DesktopCopilotAgent.shared.stop()
        DesktopCopilotBarController.shared.close()
        DesktopOverlayMarksController.shared.clear()
        DesktopActionReviewController.shared.cancelActive()
        KevSidecarController.shared.shutdown()
        MachineGlanceModel.shared.stopAll()
        SystemFocusNotchController.shared.stop()
        LockScreenCoordinator.shared.willQuit()
        ListeningModeController.shared.switchChanged(on: false)
        VisualizePresenter.shared.close()
        pointing?.clearSessionMemory()
    }

    /// A voice saved outside the app (a script, another ZEUS) is picked up when the app comes forward.
    func applicationDidBecomeActive(_ notification: Notification) {
        Task.detached(priority: .utility) { _ = Keychain.fresh("elevenlabs.voice-id") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Load the Keychain cache off the main thread early; every later read is a dictionary lookup.
        Task.detached(priority: .userInitiated) { Keychain.store.load() }
        // The notch timer does not survive a relaunch, so drop a timer notification left from the previous run.
        TimerRing.shared.clearStale()
        // The Ultron stock lines come from the bundled dialogue file; a missing file keeps the compiled lines.
        PersonalityAssets.installDialogue()
        // Before anything can touch ScribeController.shared: the automatic start opt-in is decided by its stamp.
        if on(.settingsCatalog) { ScribeAutoStartController.migrateOptInAtLaunch() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Brand.menuBarImage
            button.setAccessibilityLabel("ZEUS")
            button.toolTip = "ZEUS"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        // N2: menu bar status item defaults visible so Zeus is reachable on displays without a notch.
        statusItem.isVisible = Preferences.shared.showMenuBarIcon
        Preferences.shared.onMenuBarIconChange = { [weak self] visible in
            self?.statusItem?.isVisible = visible
        }
        // A second item: compact CPU, memory and battery. It opens its own panel. QA keeps only the icon above.
        if on(.menuBarMeters) {
            let meters = MenuBarMetersController()
            meters.start()
            menuBarMeters = meters
        }
        // Microphone mute and playing apps, on this same icon. QA keeps the icon alone.
        if on(.menuBarSound), let button = statusItem.button {
            let sound = MenuBarSoundController(item: statusItem, button: button)
            sound.start()
            menuBarSound = sound
        }
        // menuBarSnap: left, right, top and a named preset on this same icon. A QA startup keeps the icon alone.
        if on(.menuBarSnap) {
            let snap = MenuBarSnapController(item: statusItem)
            snap.start()
            menuBarSnap = snap
        }

        if on(.buddy) {
            buddy.start()
            BuddyPreference.shared.onChange = { [weak self] choice in self?.buddy.showPolicy = choice }
        }
        // Recent text copies on this same icon. A QA startup keeps the icon alone.
        if on(.menuBarClipboard), let button = statusItem.button {
            let clipboard = MenuBarClipboardController(item: statusItem, button: button)
            clipboard.start()
            menuBarClipboard = clipboard
        }
        notch.topBar = topBar
        notch.onPresentationChange = { [weak self] presentation in self?.buddy.setHiddenForPanel(presentation == .panel) }
        if on(.notchUI) { notch.start(); DrawnNotchModel.shared.start(); showQuitNotice() }
        // menuBarAppSwitcher: a short front-app readout on this same icon. A QA startup keeps the icon alone.
        if on(.menuBarAppSwitcher), let button = statusItem.button {
            let switcher = MenuBarAppSwitcherController(item: statusItem, button: button)
            switcher.start()
            menuBarAppSwitcher = switcher
        }
        // menuBarNightShift: a short Night Shift readout on this same icon. A QA startup keeps the icon alone.
        if on(.menuBarNightShift), let button = statusItem.button {
            let nightShift = MenuBarNightShiftController(item: statusItem, button: button)
            nightShift.start()
            menuBarNightShift = nightShift
        }
        // menuBarFocus: a short Focus readout on this same icon. A QA startup keeps the icon alone.
        if on(.menuBarFocus), let button = statusItem.button {
            let focus = MenuBarFocusController(item: statusItem, button: button)
            focus.start()
            menuBarFocus = focus
        }
        // menuBarBrightness: a short display-brightness readout on this same icon. A QA startup keeps the icon alone.
        if on(.menuBarBrightness), let button = statusItem.button {
            let brightness = MenuBarBrightnessController(item: statusItem, button: button)
            brightness.start()
            menuBarBrightness = brightness
        }
        // menuBarTrueTone: a short True Tone readout on this same icon. A QA startup keeps the icon alone.
        if on(.menuBarTrueTone), let button = statusItem.button {
            let trueTone = MenuBarTrueToneController(item: statusItem, button: button)
            trueTone.start()
            menuBarTrueTone = trueTone
        }
        MenuBarToolkitBridge.setMeter = { [weak self] meter, on in self?.menuBarMeters?.set(meter, on: on) }
        MenuBarToolkitBridge.setShowFans = { [weak self] on in self?.menuBarMeters?.setShowFans(on) }
        MenuBarToolkitBridge.setShowNetwork = { [weak self] on in self?.menuBarMeters?.setShowNetwork(on) }
        MenuBarToolkitBridge.setShowBars = { [weak self] on in self?.menuBarMeters?.setShowBars(on) }
        MenuBarToolkitBridge.setShowTemp = { [weak self] on in self?.menuBarMeters?.setShowTemp(on) }
        MenuBarToolkitBridge.setShowGPU = { [weak self] on in self?.menuBarMeters?.setShowGPU(on) }
        MenuBarToolkitBridge.setSound = { [weak self] lane, on in self?.menuBarSound?.set(lane, on: on) }
        MenuBarToolkitBridge.setFocus = { [weak self] on in self?.menuBarFocus?.setEnabled(on) }
        MenuBarToolkitBridge.setBrightness = { [weak self] on in self?.menuBarBrightness?.setEnabled(on) }
        MenuBarToolkitBridge.setNightShift = { [weak self] on in self?.menuBarNightShift?.setEnabled(on) }
        MenuBarToolkitBridge.setTrueTone = { [weak self] on in self?.menuBarTrueTone?.setEnabled(on) }
        MenuBarToolkitBridge.setClipboard = { [weak self] on in self?.menuBarClipboard?.setEnabled(on) }
        MenuBarToolkitBridge.setAppSwitcher = { [weak self] on in self?.menuBarAppSwitcher?.setEnabled(on) }
        MenuBarToolkitBridge.setSnap = { [weak self] on in self?.menuBarSnap?.setEnabled(on) }
        MenuBarToolkitBridge.setSnapPreset = { [weak self] name in self?.menuBarSnap?.setPresetName(name) }
        if on(.notchUI) { ScreenCornerOverlay.shared.start() }
        // A permission cue is eligible for a system notification, which reads SettingsStore.shared (migration
        // writes), so a QA startup never wires it.
        if on(.systemNotifications) {
            // Attaches the banner tap handler (no prompt) so "Open" on a banner from before a relaunch still routes.
            SystemNotificationService.installResponseHandler()
            topBar.onSystemNotification = { [weak self] cue in
                guard let self, self.notch.model.presentation == .closed else { return }
                let sharingOrFullscreen = MeetingState.active || FullScreenDetector.frontAppIsFullScreen()
                if sharingOrFullscreen && ExtraPreferences.shared.quietWhileSharing { return }
                Task { await SystemNotificationService.shared.deliver(cue) }
            }
        }

        // Top bar live data (music, clipboard, system cues, weather, calendar on request).
        if on(.topBarServices) {
            topBarServices = TopBarServices(model: topBar)
            topBarServices.notchIsOpen = { [weak self] in self?.notch.model.presentation != .closed }
            topBarServices.start()
            OutputListController.shared.topBar = topBar
            ListeningModeController.shared.switchChanged(on: SettingsStore.shared.bool(EarbudsSwitchForwarder.modeID))
            SystemFocusNotchController.shared.launch(topBar: topBar)
            LockScreenCoordinator.shared.launch(topBar: topBar)
        }
        // Continuity: a cue from Zeus when Beamer moves your keyboard to another machine.
        if on(.beamer) {
            BeamerModel.shared.speakPlace = { [weak self] in self?.voice.sayBeamerPlace() }
            BeamerModel.shared.onCrossing = { [weak self] crossed in self?.topBar.flash(.entrance(.sweep, crossed ? .cyan : .mint)) }
            BeamerModel.shared.startBackgroundWatch()
            BeamerModel.shared.startIfWanted()
        }
        // Dictation: hold its key anywhere, speak, release, the words are typed where you are.
        if on(.dictation) {
            let dictationRoot = ZeusPaths.supportDirectory.appendingPathComponent("Dictation", isDirectory: true)
            dictation = DictationController(topBar: topBar, store: DictationStore(root: dictationRoot))
            topBar.toggleDictation = { [weak self] in
                guard let self else { return }
                if self.topBar.dictationPhase == .listening { self.dictation.finish() } else if !self.topBar.isDictating { self.dictation.begin() }
            }
            dictation.rewrite = { prompt in try await ClaudeRewriter.rewrite(prompt) }
            dictation.start()
            // Continue language packs the owner chose earlier. Returns at once; installs run off the main actor.
            LanguagePackController.shared.resumeOnLaunch()
        }
        // Teleprompter under the camera, hidden from screen shares while it runs.
        if on(.teleprompter) {
            teleprompter = TeleprompterController(topBar: topBar)
            teleprompter.setPrivate = { [weak self] hidden in
                self?.teleprompterPrivate = hidden
                ZeusWindowSharing.refreshFromAppState(teleprompterSessionHidden: hidden)
            }
            teleprompter.start()
        }
        if on(.prompterWatcher) {
            PrompterHub.shared.topBar = topBar
            PrompterHub.shared.onHotkeysChange = { [weak self] in self?.registerShortcuts() }
            PrompterHub.shared.updateWatcher()
        }
        topBar.onKeepAwake = { [weak self] on in self?.keepAwake.set(on) }
        // The optional display hold that lasts only while music plays. Separate from the cup and sessions.
        topBar.onMusicPlaying = { playing in MusicAwakeHold.shared.setPlaying(playing) }
        MusicAwakeHold.shared.setEnabled(SettingsStore.shared.bool(MusicAwakeHold.settingID))
        // The hold shares the session's battery floor and heat setting, so a change there re-runs its rule.
        KeepAwakeSession.shared.onRulesChange = { MusicAwakeHold.shared.evaluate() }
        topBar.onOpenTab = { [weak self] tab in guard let self else { return }; self.topBar.selectedTab = tab; self.notch.show(.panel) }
        // A session that ends (time, battery, heat) also lets the Home cup's display hold go.
        KeepAwakeSession.shared.onEnd = { [weak self] in self?.topBar.keepAwake = false }
        KeepAwakeSession.shared.onNotice = { [weak self] text in self?.topBar.show(.keepAwake(text)) }
        KeepAwakeSession.shared.speak = { [weak self] speech in self?.voice.sayKeepAwake(speech) }
        // Insomnia: undo a lid-closed session a crash left behind, and read whether the admin rule is set up.
        if on(.insomniaLaunch), !TopBarStyle.isSnapshot { InsomniaController.shared.launch() }
        topBar.openSettings = { [weak self] in self?.showSettings() }
        DeepLinks.openSettings = { [weak self] section in
            let key = section?.lowercased()
            self?.showSettings(GSSection.allCases.first { $0.rawValue.lowercased() == key && $0.isShown }
                ?? section.flatMap(GSSection.matching).flatMap { $0.isShown ? $0 : nil })
        }
        topBar.openPermissions = { [weak self] in self?.showPermissions() }
        // Typed chat: one store behind the notch Chat tab and the floating window.
        if on(.chatBrain) {
            ChatModel.shared.brain = ClaudeCLIProvider()
            ChatModel.shared.speakChats = { [weak self] in self?.voice.sayChats() }
        }
        if on(.chatWindow) {
            ChatModel.shared.speakChats = { [weak self] in self?.voice.sayChats() }
            ChatModel.shared.openWindow = { [weak self] in self?.chatWindow?.show() }
            chatWindow?.makeExplanation = { [weak self] in self?.visualExplanation() }
            chatWindow?.stopExplanation = { [weak self] in self?.explanation?.stop() }
            ChatModel.shared.onDeleteConversation = { [weak self] id, historyID in
                self?.deleteExplanationHistory(id, historyID: historyID)
            }
        }
        if on(.chatHotkey) { ChatHotkeyMonitor.shared.start { [weak self] in self?.chatWindow?.toggle() } }
        // Usage and limits from the agents' local logs; a cue when a limit gets close.
        if on(.usage) {
            UsageModel.shared.onAlert = { [weak self] text in self?.topBar.show(.usageAlert(text)) }
            UsageModel.shared.speakToday = { [weak self] in self?.voice.sayUsage() }
            UsageModel.shared.start()
        }
        if on(.proactive) { ProactiveController.shared.start() }
        if on(.stickiesRestore) { StickiesController.shared.restore() }
        if on(.routines) { RoutineRunner.shared.start() }
        demo = DemoDirector(buddy: buddy, notch: notch, statusItemFrame: { [weak self] in
            guard let item = self?.statusItem else { return nil }
            return item.button?.window?.frame
        }, say: { [weak self] text in
            self?.voice?.say(text)
        })

        // Real agent events from Claude Code hooks. The socket starts only after `commandHandler`
        // is wired below so `zeus debug dictate-file` never runs while launch is still wiring handlers.
        if on(.agentServer) {
            // Read this app's own signature now, off the main thread, before the socket opens: once Zeus.app is
            // replaced on disk while this process runs, the running copy can no longer be validated, and every
            // command that needs the peer check would be refused until the next launch.
            Task.detached(priority: .utility) { _ = PeerSigning.captureOwnIdentity() }
            agentServer = AgentEventServer(notch: notch)
        }
        if on(.helperRefresh) {
            if ClaudeHookInstaller.isInstalled() || AgentHookConfig.Agent.allCases.contains(where: AgentHookInstaller.isInstalled) {
                try? ClaudeHookInstaller.refreshHelper()
            }
            if ChromeInstaller.isInstalled() {
                try? HelperInstaller.refresh("zeus-bridge")
                try? ChromeInstaller.refreshExtension()
            }
        }

        // Push-to-talk → Claude CLI → spoken, captioned answer + spark.
        if on(.voiceTurn) {
            let primaryBrain = ClaudeCLIProvider()
            voice = VoiceTurnController(buddy: buddy, notch: notch, brain: primaryBrain)
            voice.onTurnFinished = { [weak self] in self?.dismissAfterFinishedTask() }
            voice.onStuckChrome = { [weak self] in self?.dismissAfterFinishedTask() }
            commands = CommandCenter(voice: voice)
            DesktopCopilotAgent.shared.brain = primaryBrain
            DesktopCopilotBarController.shared.bindExecutor()
        }
        // The fast path: instant app, media, volume, to-do, timer, link and lock commands.
        if on(.voiceTurn) { FastActions.shared.topBar = topBar }
        if on(.appIndex) { AppIndex.shared.start() }
        if on(.projectScanner) { ProjectScanner.shared.start() }
        if on(.topBarServices) {
            topBarServices.onTimerFinished = { [weak self] in self?.voice?.timerFinished() }
            // Each opt-in utility defaults to off and installs zero hooks or permission prompts while off.
            SleepBluetoothController.shared.launch()
            MusicLaunchBlockerController.shared.hasActiveMedia = { [weak self] in
                self?.topBar.nowPlaying?.isPlaying == true
            }
            MusicLaunchBlockerController.shared.sync()
            DockUtilityController.shared.sync()
            MouseUtilityController.shared.onOpenCommandBar = { [weak self] in
                if let topBar = self?.topBar { CommandBarController.shared.toggle(topBar: topBar) }
            }
            MouseUtilityController.shared.sync()
            KeyboardUtilityController.shared.onUtilityAction = { [weak self] action in
                self?.runUtilityShortcutAction(action)
            }
            KeyboardUtilityController.shared.onSuppressClipboardReceipt = { [weak self] in
                self?.topBar.suppressClipboardReceipt = true
            }
            KeyboardUtilityController.shared.sync()
            WindowUtilitiesController.shared.sync()
            FinderUtilityController.shared.sync()
            FanControlController.shared.sync()
            DisplayDeskController.shared.syncXDR()
            AudioPriorityController.shared.sync()
            FloatingShelfController.shared.attach(topBar: topBar)
            FloatingShelfController.shared.sync()
            WallpaperController.shared.sync()
            NotchWatchController.shared.sync()
            ConnectedDevicesSampler.shared.start(topBar: topBar)
            SoundDeskModel.shared.onMicFeedback = { [weak self] message in
                self?.topBar.show(.hint(message))
            }
            KeepAwakeSession.shared.syncAutoTriggers()
            MachineGlanceModel.shared.syncBackgroundAlerts(topBar: topBar)
            MaintenanceController.shared.syncCleanerReminder(topBar: topBar)
        }
        if on(.macControl) { startMacControl() }
        if on(.avatarFeed) { startAvatarFeed() }
        if on(.shortcuts) { registerShortcuts() }
        if on(.todo) {
            TodoController.shared.start()
            TodoController.shared.onReminderSaved = { [weak self] in self?.topBar.flash(.reminderPinned) }
            TodoController.shared.onCompleted = { AvatarStatus.shared.flash(.done) }
        }
        if on(.sleepWatch) { AvatarStatus.shared.startSleepWatch() }
        if on(.lockChimes) { LockChimeController.shared.start() }
        if on(.intelligence) {
            IntelligenceCenter.shared.onDecided = { [weak self] engine, intent in self?.topBar.show(.decided(engine: engine, summary: intent)) }
        }
        notch.allowKeyboard { [weak self] in
            guard self?.notch.model.presentation == .panel,
                  let tab = self?.notch.topBar?.selectedTab else { return false }
            if tab == .recordly { return RecordlyController.shared.isCountingDown }
            return tab == .todo || tab == .reminders || tab == .chat || tab == .clipboard
                || tab == .home || tab == .calendar || tab == .scribe
        }
        AgentHub.shared.notch = notch
        if on(.notificationPeeker) {
            notificationPeeker.notch = notch
            notificationPeeker.start()
            notch.openNotificationLine = { line in NotificationsController.shared.openApp(line.app) }
        }
        // The notch mic: same dictation as the key, pasted where you were typing.
        if on(.voiceTurn) {
            topBar.speakBrief = { [weak self] text in self?.voice.sayTodayBrief(text) }
            topBar.speakNowPlaying = { [weak self] title, artist, playing in
                self?.voice.sayNowPlaying(title: title, artist: artist, playing: playing)
            }
            topBar.speakNothingPlaying = { [weak self] in self?.voice.sayNothingPlaying() }
            topBar.speakWeather = { [weak self] degrees, phrase, place in
                self?.voice.sayWeather(degrees: degrees, phrase: phrase, place: place)
            }
            topBar.speakWeatherNotReady = { [weak self] in self?.voice.sayWeatherNotReady() }
            topBar.speakBattery = { [weak self] level, charging, pluggedIn in
                self?.voice.sayBattery(level: level, charging: charging, pluggedIn: pluggedIn)
            }
            topBar.speakNoBattery = { [weak self] in self?.voice.sayNoBattery() }
            RemindersController.shared.speakAdded = { [weak self] result in self?.voice.sayReminder(result) }
            topBar.speakMeeting = { [weak self] title, place in self?.voice.sayMeeting(title: title, place: place) }
            topBar.speakNoMeeting = { [weak self] in self?.voice.sayNoMeeting() }
            topBar.speakNextEvent = { [weak self] title, when, allDay in
                self?.voice.sayNextEvent(title: title, when: when, allDay: allDay)
            }
            topBar.speakNoNextEvent = { [weak self] in self?.voice.sayNoNextEvent() }
            topBar.speakClock = { [weak self] time, period in
                self?.voice.sayClock(time: time, period: period)
            }
            topBar.speakWorldClock = { [weak self] readings in
                self?.voice.sayWorldClock(readings)
            }
            topBar.speakCountdown = { [weak self] title, days in
                self?.voice.sayCountdown(title: title, days: days)
            }
            topBar.speakNoCountdown = { [weak self] in self?.voice.sayNoCountdown() }
            topBar.speakDate = { [weak self] weekday, date in
                self?.voice.sayDate(weekday: weekday, date: date)
            }
            topBar.speakNote = { [weak self] text in self?.voice.sayNote(text) }
            topBar.speakNoNote = { [weak self] in self?.voice.sayNoNote() }
            topBar.speakSecretNote = { [weak self] in self?.voice.saySecretNote() }
            topBar.speakAgents = { [weak self] in self?.voice.sayAgents() }
            topBar.speakTimeLeft = { [weak self] in self?.voice.sayTimeLeft() }
            topBar.speakNextReminder = { [weak self] title, when in
                self?.voice.sayNextReminder(title: title, when: when)
            }
            topBar.speakNoNextReminder = { [weak self] in self?.voice.sayNoNextReminder() }
            topBar.speakNextReminderAccess = { [weak self] in self?.voice.sayNextReminderAccess() }
            topBar.speakAlerts = { [weak self] in self?.voice.sayAlerts() }
            topBar.speakTodoCount = { [weak self] in self?.voice.sayTodoCount() }
            topBar.speakAgenda = { [weak self] in self?.voice.sayAgenda() }
            topBar.speakShelf = { [weak self] in self?.voice.sayShelf() }
            topBar.speakRain = { [weak self] in self?.voice.sayRain() }
            topBar.speakWeek = { [weak self] in self?.voice.sayWeek() }
            topBar.speakClipboard = { [weak self] in self?.voice.sayClipboard() }
            topBar.speakRounds = { [weak self] in self?.voice.sayRounds() }
            topBar.speakWords = { [weak self] in self?.voice.sayWords() }
            topBar.speakDictation = { [weak self] in self?.voice.sayDictation() }
            topBar.speakPolyglot = { [weak self] in self?.voice.sayPolyglot() }
            topBar.speakRecording = { [weak self] in self?.voice.sayRecording() }
            topBar.speakDarkMode = { [weak self] in self?.voice.sayDarkMode() }
            topBar.speakTiling = { [weak self] in self?.voice.sayTiling() }
            topBar.speakScreens = { [weak self] in self?.voice.sayScreens() }
            topBar.speakEarbuds = { [weak self] in self?.voice.sayEarbuds() }
            topBar.speakOutput = { [weak self] in self?.voice.sayOutput() }
            topBar.speakScript = { [weak self] in self?.voice.sayScript() }
            InsomniaController.shared.speakLid = { [weak self] in self?.voice.sayLid() }
            InsomniaController.shared.speakHeat = { [weak self] in self?.voice.sayHeat() }
            WakeWordController.shared.speakWake = { [weak self] in self?.voice.sayHeyZeus() }
            VoiceSettings.shared.speakVoice = { [weak self] in self?.voice.sayVoiceChoice() }
            LicenseManager.shared.speakLicense = { [weak self] in self?.voice.sayLicense() }
            PermissionsModel.speakScreen = { [weak self] in self?.voice.sayScreenRecording() }
            DriveController.speakDrive = { [weak self] in self?.voice.sayDriveAutonomy() }
            NotchController.speakNotch = { [weak self] in self?.voice.sayNotchPlace() }
            NotchController.speakOpen = { [weak self] in self?.voice.sayNotchOpen() }
            HaloStyle.speakLight = { [weak self] in self?.voice.sayHaloLight() }
            HomeSlots.speakHome = { [weak self] in self?.voice.sayHomeCards() }
            SystemHUDSettings.speakLights = { [weak self] in self?.voice.sayNotchLights() }
            TopBarLayout.liveTitles = { [weak self] in
                self?.topBar.layout.trimmedToRow().tabs.map(\.title) ?? TopBarLayout.standard.trimmedToRow().tabs.map(\.title)
            }
            TopBarLayout.speakTabs = { [weak self] in self?.voice.sayTopBarTabs() }
            SoundCatalog.speakCues = { [weak self] in self?.voice.sayCueSounds() }
            DictationSettings.speakSetup = { [weak self] in self?.voice.sayDictationSetup() }
            ExtraPreferences.speakVoiceCues = { [weak self] in self?.voice.sayVoiceCues() }
            DayToDayVoice.speakDay = { [weak self] in self?.voice.sayDayToDay() }
            PrompterSetupVoice.speakSetup = { [weak self] in self?.voice.sayPrompterSetup() }
            BrowserAgentVoice.speakAgent = { [weak self] in self?.voice.sayBrowserAgent() }
            PolyglotSettings.speakSetup = { [weak self] in self?.voice.sayPolyglotSetup() }
            KeepAwakeSession.speakSetup = { [weak self] in self?.voice.sayKeepAwakeSetup() }
            FlingVoice.speakFling = { [weak self] in self?.voice.sayFlingSetup() }
            TilingSetupVoice.speakSetup = { [weak self] in self?.voice.sayTilingSetup() }
            CodingSetupVoice.speakSetup = { [weak self] in self?.voice.sayCodingSetup() }
            NotifySetupVoice.speakNotices = { [weak self] in self?.voice.sayNotifySetup() }
            FlingVoice.speakReceive = { [weak self] in self?.voice.sayReceiveSetup() }
            BeamerSetupVoice.speakSetup = { [weak self] in self?.voice.sayBeamerSetup() }
            PolyglotSettings.speakCaptions = { [weak self] in self?.voice.sayCaptionSetup() }
            PolyglotSettings.speakChord = { [weak self] in self?.voice.sayPolyglotChord() }
            AwakeHoldVoice.speakHold = { [weak self] in self?.voice.sayAwakeHold() }
            LiveTouchVoice.speakTouch = { [weak self] in self?.voice.sayLiveTouch() }
            PointerGlideVoice.speakGlide = { [weak self] in self?.voice.sayPointerGlide() }
            RoutineListVoice.speakList = { [weak self] in self?.voice.sayRoutineList() }
            RecordlyCaptureVoice.speakCapture = { [weak self] in self?.voice.sayRecordlyCapture() }
            AnswerPathVoice.speakPath = { [weak self] in self?.voice.sayAnswerPath() }
            AskFinishVoice.speakAsks = { [weak self] in self?.voice.sayAskFinish() }
            ShareSeenVoice.speakSeen = { [weak self] in self?.voice.sayShareSeen() }
            ModelCapVoice.speakCap = { [weak self] in self?.voice.sayModelCap() }
            FocusLengthVoice.speakLength = { [weak self] in self?.voice.sayFocusLength() }
            PlaybackModeVoice.speakModes = { [weak self] in self?.voice.sayPlaybackMode() }
            ReminderListVoice.speakList = { [weak self] in self?.voice.sayReminderList() }
            ClipboardFilterVoice.speakFilter = { [weak self] in self?.voice.sayClipboardFilter() }
            ChromeLinkVoice.bridgeOn = { [weak self] in self?.permissions.chromeHostInstalled ?? false }
            ChromeLinkVoice.extensionOn = { [weak self] in self?.permissions.chromeConnected ?? false }
            ChromeLinkVoice.speakLink = { [weak self] in self?.voice.sayChromeLink() }
            MemoryLearnVoice.speakLearn = { [weak self] in self?.voice.sayMemoryLearn() }
            ChatHubVoice.speakHub = { [weak self] in self?.voice.sayChatHub() }
            CalendarPageVoice.speakPage = { [weak self] in self?.voice.sayCalendarPage() }
            ShelfStackVoice.speakStacks = { [weak self] in self?.voice.sayShelfStacks() }
            OpenPageVoice.speakPage = { [weak self] in self?.voice.sayOpenPage() }
            TodoShownVoice.speakList = { [weak self] in self?.voice.sayTodoShown() }
            FocusClockVoice.speakClock = { [weak self] in self?.voice.sayFocusClock() }
            QuickTodoVoice.speakKey = { [weak self] in self?.voice.sayQuickTodo() }
            PrompterRollVoice.speakRoll = { [weak self] in self?.voice.sayPrompterRoll() }
            FlingNearbyVoice.speakNearby = { [weak self] in self?.voice.sayFlingNearby() }
            PrompterWindowVoice.speakWindow = { [weak self] in self?.voice.sayPrompterWindow() }
            TeachYouVoice.speakYou = { [weak self] in self?.voice.sayTeachYou() }
            ChatPaneVoice.windowOpen = { [weak self] in self?.chatWindow?.isShowing ?? false }
            ChatPaneVoice.pinnedCount = { [weak self] in
                guard self?.chatWindow != nil else { return 0 }
                return ChatModel.shared.conversations.filter(\.pinned).count
            }
            ChatPaneVoice.speakPane = { [weak self] in self?.voice.sayChatPane() }
            LyricShowVoice.speakLyrics = { [weak self] in self?.voice.sayLyricShow() }
            UsageMeterVoice.speakMeter = { [weak self] in self?.voice.sayUsageMeter() }
            PolyglotBarVoice.speakBar = { [weak self] in self?.voice.sayPolyglotBar() }
            ExtraModeVoice.speakExtra = { [weak self] in self?.voice.sayExtraMode() }
            StickyBoardVoice.speakBoard = { [weak self] in self?.voice.sayStickyBoard() }
            BandLiveVoice.snapshot = { [weak self] in
                guard let state = self?.equaliser?.state else { return ("Not checked", "0") }
                return BandLiveVoice.parts(of: state)
            }
            BandRowVoice.snapshot = { [weak self] in
                guard let rows = self?.equaliser?.status.rows else { return ("Away", "Hidden", "Hidden") }
                guard !rows.isEmpty else { return ("Empty", "Hidden", "Hidden") }
                let playing = rows.filter(\.isPlaying).count
                let play = playing == 0 ? "None" : (playing == rows.count ? "All" : "Some")
                let left = rows.filter { $0.exclusion != nil }.count
                let skip = left == 0 ? "None" : (left == rows.count ? "All" : "Some")
                return ("Ready", play, skip)
            }
            BandStopVoice.snapshot = { [weak self] in
                guard let stop = self?.equaliser?.status.stop else {
                    return self?.equaliser == nil ? ("Away", "Hidden") : ("Here", "Hidden")
                }
                switch stop {
                case .silentWhilePlaying: return ("Here", "Both")
                case .repeatedFailures, .startFailed: return ("Here", "Again")
                }
            }
            BandLiveVoice.speakLive = { [weak self] in self?.voice.sayBandLive() }
            MusicHoldVoice.speakHold = { [weak self] in self?.voice.sayMusicHold() }
            AlertMirrorVoice.speakMirror = { [weak self] in self?.voice.sayAlertMirror() }
            ChimeLoudVoice.speakLoud = { [weak self] in self?.voice.sayChimeLoud() }
            ClipSearchVoice.speakSearch = { [weak self] in self?.voice.sayClipSearch() }
            RecordlyScreenVoice.speakScreen = { [weak self] in self?.voice.sayRecordlyScreen() }
            CalendarGridVoice.speakGrid = { [weak self] in self?.voice.sayCalendarGrid() }
            WavesLiveVoice.speakLive = { [weak self] in self?.voice.sayWavesLive() }
            LearnedBoardVoice.speakBoard = { [weak self] in self?.voice.sayLearnedBoard() }
            ChatSearchVoice.speakSearch = { [weak self] in self?.voice.sayChatSearch() }
            WeatherPageVoice.speakPage = { [weak self] in self?.voice.sayWeatherPage() }
            HomeNoteVoice.speakNote = { [weak self] in self?.voice.sayHomeNote() }
            AgentWorkVoice.speakWork = { [weak self] in self?.voice.sayAgentWork() }
            DictationListVoice.speakList = { [weak self] in self?.voice.sayDictationList() }
            TodoLineVoice.speakLine = { [weak self] in self?.voice.sayTodoLine() }
            MeetingListVoice.speakList = { [weak self] in self?.voice.sayMeetingList() }
            TileLayoutVoice.speakLayout = { [weak self] in self?.voice.sayTileLayout() }
            AwakeRunVoice.speakRun = { [weak self] in self?.voice.sayAwakeRun() }
            DayEventsVoice.speakDay = { [weak self] in self?.voice.sayDayEvents() }
            ReminderCountVoice.speakCount = { [weak self] in self?.voice.sayReminderCount() }
            ShelfMediaVoice.speakMedia = { [weak self] in self?.voice.sayShelfMedia() }
            PairListVoice.speakList = { [weak self] in self?.voice.sayPairList() }
            RoutineHistoryVoice.speakHistory = { [weak self] in self?.voice.sayRoutineHistory() }
            ClipKindsVoice.speakKinds = { [weak self] in self?.voice.sayClipKinds() }
            AlertGroupsVoice.speakGroups = { [weak self] in self?.voice.sayAlertGroups() }
            MemoryPagesVoice.speakPages = { [weak self] in self?.voice.sayMemoryPages() }
            RecordlyButtonVoice.speakButton = { [weak self] in self?.voice.sayRecordlyButton() }
            NewChatFormVoice.speakForm = { [weak self] in self?.voice.sayNewChatForm() }
            UsageCardsVoice.speakCards = { [weak self] in self?.voice.sayUsageCards() }
            FolderScopeVoice.speakFolders = { [weak self] in self?.voice.sayFolderScope() }
            SessionReplyVoice.speakReply = { [weak self] in self?.voice.saySessionReply() }
            TrackPlaceVoice.speakPlace = { [weak self] in self?.voice.sayTrackPlace() }
            MeetingNotesVoice.speakNotes = { [weak self] in self?.voice.sayMeetingNotes() }
            WorldClockCardVoice.speakCities = { [weak self] in self?.voice.sayWorldClockCard() }
            NotchShapeVoice.speakShape = { [weak self] in self?.voice.sayNotchShape() }
            BrainTodayVoice.speakToday = { [weak self] in self?.voice.sayBrainToday() }
            ClipTextVoice.speakText = { [weak self] in self?.voice.sayClipText() }
            CalendarSideVoice.speakSide = { [weak self] in self?.voice.sayCalendarSide() }
            ScribeNoticeVoice.speakNotices = { [weak self] in self?.voice.sayScribeNotice() }
            TodayListVoice.speakList = { [weak self] in self?.voice.sayTodayList() }
            WeatherAirVoice.speakAir = { [weak self] in self?.voice.sayWeatherAir() }
            AgentListVoice.speakList = { [weak self] in self?.voice.sayAgentList() }
            DictationShownVoice.speakShown = { [weak self] in self?.voice.sayDictationShown() }
            ScriptPreviewVoice.speakPreview = { [weak self] in self?.voice.sayScriptPreview() }
            AgendaCardVoice.speakCard = { [weak self] in self?.voice.sayAgendaCard() }
            HourStripVoice.speakStrip = { [weak self] in self?.voice.sayHourStrip() }
            FocusRingVoice.speakRing = { [weak self] in self?.voice.sayFocusRing() }
            WeekStripVoice.speakStrip = { [weak self] in self?.voice.sayWeekStrip() }
            MusicButtonsVoice.speakButtons = { [weak self] in self?.voice.sayMusicButtons() }
            DayRowVoice.speakRow = { [weak self] in self?.voice.sayDayRow() }
            UpNextVoice.speakCard = { [weak self] in self?.voice.sayUpNext() }
            MonthCardVoice.speakCard = { [weak self] in self?.voice.sayMonthCard() }
            ShelfGridVoice.speakGrid = { [weak self] in self?.voice.sayShelfGrid() }
            TodoMicVoice.speakMic = { [weak self] in self?.voice.sayTodoMic() }
            SourceChipVoice.speakChips = { [weak self] in self?.voice.saySourceChips() }
            ReminderLineVoice.speakLine = { [weak self] in self?.voice.sayReminderLine() }
            FeelsCardVoice.speakCard = { [weak self] in self?.voice.sayFeelsCard() }
            NextCardVoice.speakCard = { [weak self] in self?.voice.sayNextCard() }
            RecordlyClockVoice.speakClock = { [weak self] in self?.voice.sayRecordlyClock() }
            ScribeEndVoice.speakEnd = { [weak self] in self?.voice.sayScribeEnd() }
            WindCardVoice.speakCard = { [weak self] in self?.voice.sayWindCard() }
            ClockCardVoice.speakCard = { [weak self] in self?.voice.sayClockCard() }
            MusicCardVoice.speakCard = { [weak self] in self?.voice.sayMusicCard() }
            FocusCardVoice.speakCard = { [weak self] in self?.voice.sayFocusCard() }
            SummaryCardVoice.speakCard = { [weak self] in self?.voice.saySummaryCard() }
            BatteryCardVoice.speakCard = { [weak self] in self?.voice.sayBatteryCard() }
            CountCardVoice.speakCard = { [weak self] in self?.voice.sayCountCard() }
            AgentCardVoice.speakCard = { [weak self] in self?.voice.sayAgentCard() }
            ApprovalCardVoice.speakCard = { [weak self] in self?.voice.sayApprovalCard() }
            ZoneDayVoice.speakDays = { [weak self] in self?.voice.sayZoneDay() }
            CalendarAddVoice.speakNote = { [weak self] in self?.voice.sayCalendarAdd() }
            TodoNoticeVoice.speakNotice = { [weak self] in self?.voice.sayTodoNotice() }
            ScribeStageVoice.speakStage = { [weak self] in self?.voice.sayScribeStage() }
            ClosedWingVoice.speakWings = { [weak self] in self?.voice.sayClosedWings() }
            RecordlyBannerVoice.speakBanner = { [weak self] in self?.voice.sayRecordlyBanner() }
            ShelfDropVoice.speakDrop = { [weak self] in self?.voice.sayShelfDrop() }
            ChatLineVoice.speakLine = { [weak self] in self?.voice.sayChatLine() }
            TabRowVoice.speakRow = { [weak self] in self?.voice.sayTabRow() }
            DictationChipVoice.speakChip = { [weak self] in self?.voice.sayDictationChip() }
            WavesHintVoice.speakHint = { [weak self] in self?.voice.sayWavesHint() }
            RecordlyChipVoice.speakChips = { [weak self] in self?.voice.sayRecordlyChips() }
            PolyglotBannerVoice.speakBanner = { [weak self] in self?.voice.sayPolyglotBanner() }
            AwakeMenuVoice.speakMenu = { [weak self] in self?.voice.sayAwakeMenu() }
            ChatLinkVoice.speakLink = { [weak self] in self?.voice.sayChatLink() }
            TilingAccessVoice.speakAccess = { [weak self] in self?.voice.sayTilingAccess() }
            ScribeLineVoice.speakLine = { [weak self] in self?.voice.sayScribeLine() }
            AwakeStatusVoice.speakStatus = { [weak self] in self?.voice.sayAwakeStatus() }
            RoutineWhenVoice.speakWhen = { [weak self] in self?.voice.sayRoutineWhen() }
            MemoryBannerVoice.speakBanner = { [weak self] in self?.voice.sayMemoryBanner() }
            BandShapeVoice.speakShape = { [weak self] in self?.voice.sayBandShape() }
            ContinuityButtonVoice.speakButtons = { [weak self] in self?.voice.sayContinuityButtons() }
            RecordlyClipVoice.speakClip = { [weak self] in self?.voice.sayRecordlyClip() }
            ClipboardPageVoice.speakPage = { [weak self] in self?.voice.sayClipboardPage() }
            VolumeMarkVoice.speakMark = { [weak self] in self?.voice.sayVolumeMark() }
            PrompterPlayVoice.speakPlay = { [weak self] in self?.voice.sayPrompterPlay() }
            FocusButtonVoice.speakButtons = { [weak self] in self?.voice.sayFocusButtons() }
            MemoryReviewVoice.speakReview = { [weak self] in self?.voice.sayMemoryReview() }
            AlertButtonVoice.speakButtons = { [weak self] in self?.voice.sayAlertButtons() }
            RoutineEngineVoice.speakEngine = { [weak self] in self?.voice.sayRoutineEngine() }
            AwakeSideVoice.speakSide = { [weak self] in self?.voice.sayAwakeSide() }
            RecordlyNewVoice.speakNew = { [weak self] in self?.voice.sayRecordlyNew() }
            ScribeSpeakerVoice.speakSpeakers = { [weak self] in self?.voice.sayScribeSpeakers() }
            MusicOpenVoice.speakOpen = { [weak self] in self?.voice.sayMusicOpen() }
            ShelfSendVoice.speakSend = { [weak self] in self?.voice.sayShelfSend() }
            ClipboardPinVoice.speakPin = { [weak self] in self?.voice.sayClipboardPin() }
            TodoClearVoice.speakClear = { [weak self] in self?.voice.sayTodoClear() }
            PrompterMoveVoice.speakMove = { [weak self] in self?.voice.sayPrompterMove() }
            ScribeButtonVoice.speakButtons = { [weak self] in self?.voice.sayScribeButtons() }
            DictationCopyVoice.speakCopy = { [weak self] in self?.voice.sayDictationCopy() }
            FocusChipVoice.speakChips = { [weak self] in self?.voice.sayFocusChips() }
            TilingPauseVoice.speakPause = { [weak self] in self?.voice.sayTilingPause() }
            ChatMenuVoice.speakMenu = { [weak self] in self?.voice.sayChatMenu() }
            ShelfGroupVoice.speakGroup = { [weak self] in self?.voice.sayShelfGroup() }
            BandRowVoice.speakRows = { [weak self] in self?.voice.sayBandRows() }
            PrompterStartVoice.speakStart = { [weak self] in self?.voice.sayPrompterStart() }
            ScribeDeleteVoice.speakDelete = { [weak self] in self?.voice.sayScribeDelete() }
            FlingStripVoice.speakStrip = { [weak self] in self?.voice.sayFlingStrip() }
            ScribeInputVoice.speakInput = { [weak self] in self?.voice.sayScribeInput() }
            ReminderButtonVoice.speakButtons = { [weak self] in self?.voice.sayReminderButtons() }
            ChatBarVoice.speakBar = { [weak self] in self?.voice.sayChatBar() }
            NotchAlertVoice.speakAlert = { [weak self] in self?.voice.sayNotchAlert() }
            PrompterSlidesVoice.speakSlides = { [weak self] in self?.voice.sayPrompterSlides() }
            ModeButtonVoice.speakModes = { [weak self] in self?.voice.sayModeButtons() }
            HomeStripVoice.speakStrip = { [weak self] in self?.voice.sayHomeStrip() }
            ReceiptButtonVoice.speakReceipt = { [weak self] in self?.voice.sayReceiptButton() }
            TodoRowVoice.speakRow = { [weak self] in self?.voice.sayTodoRow() }
            CalendarJoinVoice.speakJoin = { [weak self] in self?.voice.sayCalendarJoin() }
            TilingKeyVoice.speakKeys = { [weak self] in self?.voice.sayTilingKeys() }
            RecordlyGoVoice.speakGo = { [weak self] in self?.voice.sayRecordlyGo() }
            ShelfBrainVoice.speakBrain = { [weak self] in self?.voice.sayShelfBrain() }
            MusicScrubVoice.speakScrub = { [weak self] in self?.voice.sayMusicScrub() }
            MuteButtonVoice.speakMute = { [weak self] in self?.voice.sayMuteButtons() }
            ChatBubbleVoice.speakBubble = { [weak self] in self?.voice.sayChatBubble() }
            MeetingCopyVoice.speakCopy = { [weak self] in self?.voice.sayMeetingCopy() }
            SessionSendVoice.speakSend = { [weak self] in self?.voice.saySessionSend() }
            PolyglotButtonVoice.speakButtons = { [weak self] in self?.voice.sayPolyglotButtons() }
            HomeEditVoice.speakEdit = { [weak self] in self?.voice.sayHomeEdit() }
            PackButtonVoice.speakButtons = { [weak self] in self?.voice.sayPackButtons() }
            PrompterNoteVoice.speakNotes = { [weak self] in self?.voice.sayPrompterNotes() }
            RuleButtonVoice.speakRule = { [weak self] in self?.voice.sayRuleButtons() }
            LicenseButtonVoice.speakButtons = { [weak self] in self?.voice.sayLicenseButtons() }
            BandStopVoice.speakStop = { [weak self] in self?.voice.sayBandStop() }
            ChatFixVoice.speakFix = { [weak self] in self?.voice.sayChatFix() }
            VoiceDesignVoice.speakDesign = { [weak self] in self?.voice.sayVoiceDesign() }
            BrowserButtonVoice.speakButton = { [weak self] in self?.voice.sayBrowserButton() }
            AccountButtonVoice.speakAccount = { [weak self] in self?.voice.sayAccountButtons() }
            HotspotButtonVoice.speakButtons = { [weak self] in self?.voice.sayHotspotButtons() }
            VoiceTryVoice.speakTry = { [weak self] in self?.voice.sayVoiceTry() }
            BeamerPauseVoice.speakPause = { [weak self] in self?.voice.sayBeamerPause() }
            CloudKeyVoice.speakKeys = { [weak self] in self?.voice.sayCloudKeys() }
            SpeechKeyVoice.speakKey = { [weak self] in self?.voice.saySpeechKey() }
            ModeWriteVoice.speakWrite = { [weak self] in self?.voice.sayModeWrite() }
            PolyglotAppVoice.speakApp = { [weak self] in self?.voice.sayPolyglotApp() }
            LabsButtonVoice.speakLabs = { [weak self] in self?.voice.sayLabsButtons() }
            VocabButtonVoice.speakButtons = { [weak self] in self?.voice.sayVocabButtons() }
            MicTestVoice.speakTest = { [weak self] in self?.voice.sayMicTest() }
            NetButtonVoice.speakNet = { [weak self] in self?.voice.sayNetButtons() }
            PermButtonVoice.speakButtons = { [weak self] in self?.voice.sayPermButtons() }
            PermButtonVoice.read = { [weak self] in self?.permissionButtonWords() ?? ("Hidden", "Allow") }
            BeatButtonVoice.speakBeat = { [weak self] in self?.voice.sayBeatButtons() }
            BeatButtonVoice.read = { [weak self] in self?.beatButtonWords() ?? ("Away", "Away") }
            EnrollButtonVoice.speakEnroll = { [weak self] in self?.voice.sayEnrollButtons() }
            LaunchButtonVoice.speakLaunch = { [weak self] in self?.voice.sayLaunchButtons() }
            HintButtonVoice.speakHint = { [weak self] in self?.voice.sayHintButtons() }
            StickyButtonVoice.speakButtons = { [weak self] in self?.voice.sayStickyButtons() }
            CatalogButtonVoice.speakCatalog = { [weak self] in self?.voice.sayCatalogButtons() }
            RetryButtonVoice.speakRetry = { [weak self] in self?.voice.sayRetryButtons() }
            RunButtonVoice.speakRun = { [weak self] in self?.voice.sayRunButtons() }
            MeetButtonVoice.speakMeet = { [weak self] in self?.voice.sayMeetButtons() }
            FlatButtonVoice.speakFlat = { [weak self] in self?.voice.sayFlatButtons() }
            FolderButtonVoice.speakFolder = { [weak self] in self?.voice.sayFolderButtons() }
            HistButtonVoice.speakHist = { [weak self] in self?.voice.sayHistButtons() }
            WindowButtonVoice.speakWindow = { [weak self] in self?.voice.sayWindowButtons() }
            ClipButtonVoice.speakClip = { [weak self] in self?.voice.sayClipButtons() }
            DropButtonVoice.speakDrop = { [weak self] in self?.voice.sayDropButtons() }
            BeamButtonVoice.speakBeam = { [weak self] in self?.voice.sayBeamButtons() }
            BellButtonVoice.speakBell = { [weak self] in self?.voice.sayBellButtons() }
            BellButtonVoice.read = { [weak self] in self?.bellButtonWords() ?? ("Hidden", "Hidden") }
            AppsButtonVoice.speakApps = { [weak self] in self?.voice.sayAppsButtons() }
            UndoButtonVoice.speakUndo = { [weak self] in self?.voice.sayUndoButtons() }
            SeatButtonVoice.speakSeat = { [weak self] in self?.voice.saySeatButtons() }
            MarkButtonVoice.speakMark = { [weak self] in self?.voice.sayMarkButtons() }
            SceneButtonVoice.speakScene = { [weak self] in self?.voice.saySceneButtons() }
            NameButtonVoice.speakName = { [weak self] in self?.voice.sayNameButtons() }
            ExtButtonVoice.speakExt = { [weak self] in self?.voice.sayExtButtons() }
            JoinButtonVoice.speakJoin = { [weak self] in self?.voice.sayJoinButtons() }
            JoinButtonVoice.read = { [weak self] in self?.joinButtonWords() ?? ("Connect", "Connect") }
            HearButtonVoice.speakHear = { [weak self] in self?.voice.sayHearButtons() }
            PanelButtonVoice.speakPanel = { [weak self] in self?.voice.sayPanelButtons() }
            PanelButtonVoice.read = { [weak self] in self?.panelButtonWords() ?? ("Hidden", "Connect") }
            PopButtonVoice.speakPop = { [weak self] in self?.voice.sayPopButtons() }
            DoseButtonVoice.speakDose = { [weak self] in self?.voice.sayDoseButtons() }
            BinButtonVoice.speakBin = { [weak self] in self?.voice.sayBinButtons() }
            PopButtonVoice.read = { [weak self] in self?.popButtonWords() ?? ("Away", "Away") }
            AddButtonVoice.speakAdd = { [weak self] in self?.voice.sayAddButtons() }
            CardButtonVoice.speakCard = { [weak self] in self?.voice.sayCardButtons() }
            SideButtonVoice.speakSide = { [weak self] in self?.voice.saySideButtons() }
            ConfirmButtonVoice.speakConfirm = { [weak self] in self?.voice.sayConfirmButtons() }
            NotesButtonVoice.speakNotes = { [weak self] in self?.voice.sayNotesButtons() }
            PageButtonVoice.speakPage = { [weak self] in self?.voice.sayPageButtons() }
            ShotButtonVoice.speakShot = { [weak self] in self?.voice.sayShotButtons() }
            MemoryButtonVoice.speakMemory = { [weak self] in self?.voice.sayMemoryButtons() }
            BlockButtonVoice.speakBlock = { [weak self] in self?.voice.sayBlockButtons() }
            CamButtonVoice.speakCam = { [weak self] in self?.voice.sayCamButtons() }
            EventButtonVoice.speakEvent = { [weak self] in self?.voice.sayEventButtons() }
            AssignButtonVoice.speakAssign = { [weak self] in self?.voice.sayAssignButtons() }
            TabButtonVoice.speakMove = { [weak self] in self?.voice.sayTabButtons() }
            LoopButtonVoice.speakLoop = { [weak self] in self?.voice.sayLoopButtons() }
            TeachButtonVoice.speakTeach = { [weak self] in self?.voice.sayTeachButtons() }
            KeepButtonVoice.speakKeep = { [weak self] in self?.voice.sayKeepButtons() }
            LogButtonVoice.speakLog = { [weak self] in self?.voice.sayLogButtons() }
            DayButtonVoice.speakDay = { [weak self] in self?.voice.sayDayButtons() }
            DrawButtonVoice.speakDraw = { [weak self] in self?.voice.sayDrawButtons() }
            JevButtonVoice.speakButtons = { [weak self] in self?.voice.sayJevButtons() }
            YouButtonVoice.speakYou = { [weak self] in self?.voice.sayYouButtons() }
            ModelButtonVoice.speakModel = { [weak self] in self?.voice.sayModelButtons() }
            WakeButtonVoice.speakWake = { [weak self] in self?.voice.sayWakeButtons() }
            WipeButtonVoice.speakWipe = { [weak self] in self?.voice.sayWipeButtons() }
            JevKeyVoice.speakKey = { [weak self] in self?.voice.sayJevKeyButtons() }
            VaultButtonVoice.speakVault = { [weak self] in self?.voice.sayVaultButtons() }
            LimitButtonVoice.speakLimit = { [weak self] in self?.voice.sayLimitButtons() }
            ChimeButtonVoice.speakChime = { [weak self] in self?.voice.sayChimeButtons() }
            AddRoutineVoice.speakAdd = { [weak self] in self?.voice.sayAddRoutineButtons() }
            UseButtonVoice.speakUse = { [weak self] in self?.voice.sayUseButtons() }
            SizeButtonVoice.speakSize = { [weak self] in self?.voice.saySizeButtons() }
            NoteButtonVoice.speakNote = { [weak self] in self?.voice.sayNoteButtons() }
            AboutButtonVoice.speakAbout = { [weak self] in self?.voice.sayAboutButtons() }
            EngineButtonVoice.speakEngine = { [weak self] in self?.voice.sayEngineButtons() }
            WikiButtonVoice.speakPage = { [weak self] in self?.voice.sayWikiButtons() }
            ModeRowVoice.speakRows = { [weak self] in self?.voice.sayModeRows() }
            NoticeButtonVoice.speakNotice = { [weak self] in self?.voice.sayNoticeButtons() }
            MemoryBarVoice.speakBar = { [weak self] in self?.voice.sayMemoryBar() }
            TalkButtonVoice.speakTalk = { [weak self] in self?.voice.sayTalkButtons() }
            ConnButtonVoice.speakConn = { [weak self] in self?.voice.sayConnButtons() }
            VaultSendVoice.speakSend = { [weak self] in self?.voice.sayVaultSend() }
            AllowRowVoice.speakAllow = { [weak self] in self?.voice.sayAllowRows() }
            LookButtonVoice.speakLook = { [weak self] in self?.voice.sayLookButtons() }
            DateAllowVoice.speakDates = { [weak self] in self?.voice.sayDateButtons() }
            CuePlayVoice.speakCue = { [weak self] in self?.voice.sayCuePlay() }
            DiskAllowVoice.speakDisk = { [weak self] in self?.voice.sayDiskButtons() }
            AgentPickVoice.speakPick = { [weak self] in self?.voice.sayAgentButtons() }
            VerdictButtonVoice.speakVerdict = { [weak self] in self?.voice.sayVerdictButtons() }
            HomeCardVoice.speakCards = { [weak self] in self?.voice.sayHomeCardButtons() }
            AgentRowVoice.speakRow = { [weak self] in self?.voice.sayAgentRows() }
            PaceButtonVoice.speakPace = { [weak self] in self?.voice.sayPaceButtons() }
            GraphButtonVoice.speakGraph = { [weak self] in self?.voice.sayGraphButtons() }
            LlmButtonVoice.speakLlm = { [weak self] in self?.voice.sayLlmButtons() }
            InstallButtonVoice.speakInstall = { [weak self] in self?.voice.sayInstallButtons() }
            ForgetButtonVoice.speakForget = { [weak self] in self?.voice.sayForgetButtons() }
            HookButtonVoice.speakHook = { [weak self] in self?.voice.sayHookButtons() }
            ExportChipVoice.speakChips = { [weak self] in self?.voice.sayExportChips() }
            DeskButtonVoice.speakDesk = { [weak self] in self?.voice.sayDeskButtons() }
            LangButtonVoice.speakLang = { [weak self] in self?.voice.sayLangButtons() }
            MacButtonVoice.speakMac = { [weak self] in self?.voice.sayMacButtons() }
            TwinButtonVoice.speakTwin = { [weak self] in self?.voice.sayTwinButtons() }
            DirectButtonVoice.speakDirect = { [weak self] in self?.voice.sayDirectButtons() }
            ScriptButtonVoice.speakScript = { [weak self] in self?.voice.sayScriptButtons() }
            RelateButtonVoice.speakRelate = { [weak self] in self?.voice.sayRelateButtons() }
            OrbitButtonVoice.speakOrbit = { [weak self] in self?.voice.sayOrbitButtons() }
            ResetButtonVoice.speakReset = { [weak self] in self?.voice.sayResetButtons() }
            SourceButtonVoice.speakSource = { [weak self] in self?.voice.saySourceButtons() }
            WarnButtonVoice.speakWarn = { [weak self] in self?.voice.sayWarnButtons() }
            ProbeButtonVoice.speakProbe = { [weak self] in self?.voice.sayProbeButtons() }
            KokoroButtonVoice.speakButton = { [weak self] in self?.voice.sayKokoroButtons() }
            GearButtonVoice.speakGear = { [weak self] in self?.voice.sayGearButtons() }
            WordButtonVoice.speakWords = { [weak self] in self?.voice.sayWordButtons() }
            LearnUndoVoice.speakUndo = { [weak self] in self?.voice.sayLearnUndo() }
            HoldButtonVoice.speakHold = { [weak self] in self?.voice.sayHoldButtons() }
            PastButtonVoice.speakPast = { [weak self] in self?.voice.sayPastButtons() }
            MurmurButtonVoice.speakMurmur = { [weak self] in self?.voice.sayMurmurButtons() }
            PitchButtonVoice.speakPitch = { [weak self] in self?.voice.sayPitchButtons() }
            RestartButtonVoice.speakRestart = { [weak self] in self?.voice.sayRestartButtons() }
            SealButtonVoice.speakSeal = { [weak self] in self?.voice.saySealButtons() }
            TeachButtonVoice.read = { DictationHistoryWindow.shared.teachFaces() }
            CamButtonVoice.read = { [weak self] in
                guard let model = self?.permissions else { return ("Hidden", "Hidden") }
                func face(_ state: PermissionState) -> String {
                    switch state {
                    case .authorized: "Hidden"
                    case .notDetermined: "Allow"
                    case .denied: "Settings"
                    }
                }
                return (face(model.cameraPermissionState), face(model.screenPermissionState))
            }
            RetryButtonVoice.read = { [weak self] in self?.retryButtonWords() ?? ("Hidden", "Hidden") }
            ExtraPreferences.speakEvents = { [weak self] in self?.voice.saySoundEvents() }
            OtherAppsVoice.speakApps = { [weak self] in self?.voice.sayOtherApps() }
            HomeSlots.speakStyles = { [weak self] in self?.voice.sayHomeStyles() }
            WeatherPlaceVoice.speakPlace = { [weak self] in self?.voice.sayWeatherPlace() }
            InsomniaSetupVoice.speakSetup = { [weak self] in self?.voice.sayInsomniaSetup() }
            DictationModeVoice.speakMode = { [weak self] in self?.voice.sayDictationMode() }
            VoiceGlowSettings.speakGlow = { [weak self] in self?.voice.sayVoiceGlow() }
            DictationRecordVoice.speakRecord = { [weak self] in self?.voice.sayDictationRecord() }
            InsomniaSetupVoice.speakNudge = { [weak self] in self?.voice.sayAgentNudge() }
            HomeFrameVoice.speakFrame = { [weak self] in self?.voice.sayHomeFrame() }
            ScreenCornerVoice.speakCorners = { [weak self] in self?.voice.sayScreenCorners() }
            NotchCloseVoice.speakClose = { [weak self] in self?.voice.sayNotchClose() }
            EverydayLightsVoice.speakLights = { [weak self] in self?.voice.sayEverydayLights() }
            HaloArmVoice.speakArm = { [weak self] in self?.voice.sayHaloArm() }
            MusicLightsVoice.speakLights = { [weak self] in self?.voice.sayMusicLights() }
            RunningCardVoice.speakCard = { [weak self] in self?.voice.sayRunningCard() }
            VoiceStyleVoice.speakStyle = { [weak self] in self?.voice.sayVoiceStyle() }
            LockChimeVoice.speakChimes = { [weak self] in self?.voice.sayLockChimes() }
            FacePresenceSetVoice.speakSet = { [weak self] in self?.voice.sayFacePresenceSet() }
            FaceAuthVoice.speakAuth = { [weak self] in self?.voice.sayFaceAuth() }
            ResearchSetupVoice.speakSetup = { [weak self] in self?.voice.sayResearchSetup() }
            ScribeSetupVoice.speakSetup = { [weak self] in self?.voice.sayScribeSetup() }
            LanguagePackVoice.speakPacks = { [weak self] in self?.voice.sayLanguagePacks() }
            SpeakerSetupVoice.speakSetup = { [weak self] in self?.voice.saySpeakerSetup() }
            AccessVoice.speakAccess = { [weak self] in self?.voice.sayAccessSet() }
            ExtraSoundVoice.speakExtra = { [weak self] in self?.voice.sayExtraSounds() }
            HudExtraVoice.speakExtras = { [weak self] in self?.voice.sayHudExtras() }
            WavesSetupVoice.speakWaves = { [weak self] in self?.voice.sayWavesSetup() }
            NotchlessVoice.speakShape = { [weak self] in self?.voice.sayNotchless() }
            HomeBackdropVoice.speakBackdrop = { [weak self] in self?.voice.sayHomeBackdrop() }
            DictationSoundVoice.speakSound = { [weak self] in self?.voice.sayDictationSound() }
            DictationKeepVoice.speakKeep = { [weak self] in self?.voice.sayDictationKeep() }
            GrantVoice.speakGrants = { [weak self] in self?.voice.sayGrantSet() }
            JevSetupVoice.speakJev = { [weak self] in self?.voice.sayJevSetup() }
            PickerSetupVoice.speakPicker = { [weak self] in self?.voice.sayPickerSetup() }
            DefaultAgentVoice.speakAgent = { [weak self] in self?.voice.sayDefaultAgent() }
            LocalAccessVoice.speakLocal = { [weak self] in self?.voice.sayLocalAccess() }
            FastPathVoice.speakPath = { [weak self] in self?.voice.sayFastPath() }
            FlickSetupVoice.speakFlick = { [weak self] in self?.voice.sayFlickSetup() }
            HaloEntranceVoice.speakEntrance = { [weak self] in self?.voice.sayHaloEntrance() }
            TalkMicVoice.speakMic = { [weak self] in self?.voice.sayTalkMic() }
            ExplainSetupVoice.speakSetup = { [weak self] in self?.voice.sayExplainSetup() }
            ProactiveSetupVoice.speakSetup = { [weak self] in self?.voice.sayProactiveSetup() }
            ScriptSetupVoice.speakScript = { [weak self] in self?.voice.sayScriptSetup() }
            OfferSetupVoice.speakOffer = { [weak self] in self?.voice.sayOfferSetup() }
            ShareSetupVoice.speakShare = { [weak self] in self?.voice.sayShareSetup() }
            KeywordSetupVoice.speakWords = { [weak self] in self?.voice.sayKeywordSetup() }
            BannerSetupVoice.speakBanners = { [weak self] in self?.voice.sayBannerSetup() }
            FeedbackSetupVoice.speakFeedback = { [weak self] in self?.voice.sayFeedbackSetup() }
            DictateSwitchVoice.speakSwitch = { [weak self] in self?.voice.sayDictateSwitch() }
            ArrivalLightsVoice.speakLights = { [weak self] in self?.voice.sayArrivalLights() }
            HaloWashVoice.speakWash = { [weak self] in self?.voice.sayHaloWash() }
            BandSetupVoice.speakBands = { [weak self] in self?.voice.sayBandSetup() }
            HaloMeasureVoice.speakMeasure = { [weak self] in self?.voice.sayHaloMeasure() }
            TilingGapVoice.speakGaps = { [weak self] in self?.voice.sayTilingGaps() }
            HotspotSetupVoice.speakHotspot = { [weak self] in self?.voice.sayHotspotSetup() }
            HomeLaterVoice.speakLater = { [weak self] in self?.voice.sayHomeLater() }
            VoiceKeyVoice.speakKeys = { [weak self] in self?.voice.sayVoiceKeys() }
            UpdateSetupVoice.speakUpdates = { [weak self] in self?.voice.sayUpdateSetup() }
            VoiceTuneVoice.speakTune = { [weak self] in self?.voice.sayVoiceTune() }
            DictateHearVoice.speakHear = { [weak self] in self?.voice.sayDictateHear() }
            CommandSetupVoice.speakCommand = { [weak self] in self?.voice.sayCommandSetup() }
            NotchFitVoice.speakFit = { [weak self] in self?.voice.sayNotchFit() }
            QuietSetupVoice.speakQuiet = { [weak self] in self?.voice.sayQuietSetup() }
            FreezeSetupVoice.speakFreeze = { [weak self] in self?.voice.sayFreezeSetup() }
            AskWordsVoice.speakAsk = { [weak self] in self?.voice.sayAskWords() }
            LeftOutVoice.speakLeft = { [weak self] in self?.voice.sayLeftOut() }
            SeparateBrowserVoice.speakBrowser = { [weak self] in self?.voice.saySeparateBrowser() }
            VocabSetupVoice.speakVocab = { [weak self] in self?.voice.sayVocabSetup() }
            ExplainHearVoice.speakHear = { [weak self] in self?.voice.sayExplainHear() }
            ExplainHearVoice.captionOn = { [weak self] in self?.explanation?.muted == true }
            ExplainHearVoice.microphoneUID = { [weak self] in self?.explanation?.deviceUID }
            ExplainHearVoice.whisperOn = { [weak self] in self?.explanation?.useInstalledWhisper == true }
            OfferSetupVoice.claudeConnected = { [weak self] in self?.guideServices.isConnected(.claude) ?? false }
            OfferSetupVoice.codexConnected = { [weak self] in self?.guideServices.isConnected(.codex) ?? false }
            MusicLightsVoice.wingsOn = { [weak self] in
                self?.topBar.liveMusicWings ?? (UserDefaults.standard.object(forKey: "topBar.musicWings") as? Bool ?? true)
            }
            BeamerSetupVoice.continuityOn = { [weak self] in self?.topBar.layout.contains(.continuity) ?? false }
            PointingSettings.speakKeys = { [weak self] in self?.voice.sayPointingKeys() }
            PointingSettings.speakTrail = { [weak self] in self?.voice.sayPointTrail() }
            TalkSightVoice.speakSight = { [weak self] in self?.voice.sayTalkSight() }
            DrawnSizeVoice.speakSize = { [weak self] in self?.voice.sayDrawnSize() }
            PointingSettings.speakRoute = { [weak self] in self?.voice.sayPointRoute() }
            CompanionVoice.speakCompanion = { [weak self] in self?.voice.sayCompanion() }
            GatewayVoice.speakGateway = { [weak self] in self?.voice.sayGateway() }
            AssistantSettings.speakModel = { [weak self] in self?.voice.sayChatModel() }
            KokoroSetupVoice.speakKokoro = { [weak self] in self?.voice.sayKokoroSetup() }
            CloudVoiceVoice.speakCloud = { [weak self] in self?.voice.sayCloudVoice() }
            FlingPeerVoice.speakPeers = { [weak self] in self?.voice.sayFlingPeers() }
            VisualReadyVoice.speakReady = { [weak self] in self?.voice.sayVisualReady() }
            ShowMeVoice.speakShow = { [weak self] in self?.voice.sayShowMe() }
            LivesVoice.speakLives = { [weak self] in self?.voice.sayLives() }
            TalkHoldVoice.speakHold = { [weak self] in self?.voice.sayTalkHold() }
            ExtraKeyVoice.speakExtra = { [weak self] in self?.voice.sayExtraKey() }
            TodoSetupVoice.speakTodos = { [weak self] in self?.voice.sayTodoSetup() }
            BrainSetupVoice.speakBrain = { [weak self] in self?.voice.sayBrainSetup() }
            AgentFinishVoice.speakFinish = { [weak self] in self?.voice.sayAgentFinish() }
            ExtraOfferVoice.speakOffers = { [weak self] in self?.voice.sayExtraOffer() }
            HookShowVoice.speakHooks = { [weak self] in self?.voice.sayHookShow() }
            RecordlyExportVoice.speakExport = { [weak self] in self?.voice.sayRecordlyExport() }
            PasteSetupVoice.speakPaste = { [weak self] in self?.voice.sayPasteSetup() }
            ChatHotkeyMonitor.speakChat = { [weak self] in self?.voice.sayChatShortcut() }
            AssistantSettings.speakProvider = { [weak self] in self?.voice.sayProvider() }
            NowPlayingHub.speakSource = { [weak self] in self?.voice.sayMusicSource() }
            CardFinish.speakLook = { [weak self] in self?.voice.sayCardStyle() }
            BuddyPreference.speakShow = { [weak self] in self?.voice.sayPointerBuddy() }
            topBar.speakFocus = { [weak self] speech in self?.voice.sayFocus(speech) }
            topBar.speakQuickAdd = { [weak self] speech in
                switch speech {
                case .added(let event): self?.voice.sayAddedEvent(event)
                case .problem(let line): self?.voice.sayCalendarProblem(line)
                }
            }
            WelcomeBackCoordinator.shared.speak = { [weak self] text in self?.voice.say(text) }
        }
        if on(.shortcuts) {
            ExtraPreferences.shared.onShortcutsChange = { [weak self] in
                // The chord first, so it lets go of Control-Option-Space for a preset that moved onto it; then the shortcuts;
                // then the chord again, in case a preset moved off it and the chord can take it back.
                self?.syncTalkChord()
                self?.registerShortcuts()
                self?.syncTalkChord()
            }
        }
        if on(.settingsCatalog) {
            wireSettingsCatalog()
            // The meeting-start detector starts here, at launch, unless "When a meeting starts" is Off. It reads
            // which app holds the microphone, never audio, and then only waits until a meeting is near.
            ScribeCallWatcher.shared.follow()
        }
        if on(.settingsCatalog) { makeEqualiser() }
        if on(.updates) {
            UpdateCoordinator.shared.onBadgeDidChange = { [weak self] in self?.syncMenuBarUpdateBadge() }
            UpdateCoordinator.shared.startPolling()
            UpdateCoordinator.shared.refreshBadge()
        }
        if on(.windowSharing) { ZeusWindowSharing.refreshFromAppState(teleprompterSessionHidden: false) }
        if on(.updates) { syncMenuBarUpdateBadge() }
        if on(.voiceTurn) { wireDebugCommands() }
        if on(.agentServer) {
            CLIAccess.migrateLegacyDefault()
            agentServer.commandHandler = { [weak self] line, peer in
                guard let self, let commands = self.commands else { return nil }
                return await commands.handle(line, peer: peer)
            }
            agentServer.start()
        }
        if on(.cliInstall) { CLIInstaller.install() }
        if on(.assistantKeyImport) { AssistantKeyImporter.importDefaultIfNeeded() }
        if on(.talkHotkey) {
            // The monitor plays the installed talk cues. This path does not also play listenStart.
            hotkey.onPress = { [weak self] in self?.talkKeyPressed(builtinCue: false) ?? false }
            // Right Option shows the bar at the key-down. The microphone still opens in talkKeyPressed, when the hold
            // has stayed alone through the typing window.
            hotkey.onHoldAppear = { [weak self] in self?.buddy.call() }
            hotkey.onHoldHide = { [weak self] in self?.buddy.releaseUnansweredCall() }
            hotkey.onRelease = { [weak self] in
                WakeWordController.shared.talkKeyHeld = false
                self?.voice?.release(builtinCue: false)
            }
            // Right Command is Murmur, owned by the dictation monitor. This talk monitor must not start a second session.
            hotkey.onListenAccessMissing = { [weak self] in
                if let cue = KeyAccessNotice.cue(granted: false) { self?.topBar.show(.permission(cue.text, pane: cue.pane)) }
            }
            hotkey.onBlocked = { [weak self] message in self?.voice?.keysBlocked(message) }
            // Space may join the bare Control-Option hold (the talk chord); the dictation key never has one. Every event reads
            // the value the sync points stored (start, access granted, a Chat or shortcut change, VoiceOver, any setting), so the
            // key path asks neither the system for access nor Carbon for the hot key again.
            hotkey.chordProvider = { [weak self] in self?.cachedTalkChord?.keyCode }
            // Right Option, the second talk key, is read the same way.
            hotkey.secondKeyProvider = { [weak self] in self?.cachedSecondTalkKey }
            // A turn that stops listening for its own reason (a failed start, the owner ending it) is told to the key
            // machine, so the next press starts a turn instead of being spent on one that is gone.
            voice?.onListeningEnded = { [weak self] in
                WakeWordController.shared.talkKeyHeld = false
                self?.hotkey.turnEnded()
            }
            // A chord or a key that joins the talk keys cancels the hold instead of sending it.
            hotkey.onCancel = { [weak self] in
                WakeWordController.shared.talkKeyHeld = false
                self?.voice?.cancelListening()
            }
            hotkey.start()
            syncTalkChord()
            // The chord only takes Space once the monitors can hear keys; when access comes later, it takes it then.
            KeyListenAccess.whenGranted { [weak self] in self?.syncTalkChord() }
            ChatHotkeyMonitor.shared.onChange = { [weak self] in self?.syncTalkChord() }
            // A recorder in Settings listens for any chord, so the Carbon hot keys let go while it does.
            ShortcutRecorderModel.pauseGlobalHotkeys = { paused in
                ChatHotkeyMonitor.shared.setPaused(paused)
                TalkChordHotkey.shared.setPaused(paused)
            }
            talkChordDefaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                // syncTalkChord returns the chord; Xcode 26.1 cannot infer the closure type from a discarded result.
                MainActor.assumeIsolated { _ = self?.syncTalkChord() }
            }
            cancelTalkChordVoiceOverWatch = TilingKeyClash.watchVoiceOver { [weak self] in self?.syncTalkChord() }
        }
        if on(.pointingHotkey) {
            syncPointing()
            // The setting can change while Zeus runs; the hold monitor starts or stops with it.
            pointingSettingsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncPointing() }
            }
        }
        if on(.tiling) {
            syncTiling()
            // The switch can change while Zeus runs; tiling starts or stops with it.
            tilingSettingsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncTiling() }
            }
        }
        if on(.polyglotHotkey) {
            PolyglotController.shared.onHint = { [weak self] text in self?.topBar.show(.hint(text)) }
            PolyglotController.shared.installHotkey()
        }
        VoicePermissions.showDenied = { [weak self] text, pane in self?.topBar.show(.permission(text, pane: pane)) }
        if on(.permissionStatusRead) { permissions.refresh() }
        if on(.permissionStatusRead), let notice = KeyAccessNotice.cue(granted: KeyListenAccess.granted) {
            VoiceLog.log("keys", "neither Accessibility nor Input Monitoring is on: the talk shortcut can't be seen outside Zeus windows")
            topBar.show(.permission(notice.text, pane: notice.pane))
        }
        // "Hey Zeus": off until the user turns it on (WakeWordController reads `wake.enabled`, default false),
        // on-device wake detection, and launch never prompts for a permission.
        if on(.wakeWord) { WakeWordController.shared.start(voice: voice, topBar: topBar) }
        // Face presence: off until the owner turns it on; with it on, launch reads the vault and opens no camera.
        if on(.facePresence) {
            FacePresenceController.shared.speakFace = { [weak self] in self?.voice.sayFace() }
            FacePresenceController.shared.onStateChange = { [weak self] previous, current in
                self?.handleFacePresenceStateChange(from: previous, to: current)
            }
            FacePresenceController.shared.start(permissions: .live(permissions))
        }

        if on(.panelUI), let preferences {
            panel = MenuBarPanel(
                rootView: PanelView(
                    connections: connections,
                    permissions: permissions,
                    preferences: preferences,
                    playDemo: { [weak self] in self?.playDemo() },
                    openSetup: { [weak self] in self?.showOnboarding() },
                    openSettings: { [weak self] in self?.showSettings() },
                    quit: { NSApp.terminate(nil) }
                )
            )
        }
        if on(.connectionsRefresh) { Task { await connections.refresh() } }

        // First launch: a short setup that asks for each permission with an explanation.
        // The demo never plays by itself; it's in the panel, the menu and the last setup step.
        if on(.autoOnboarding), OnboardingProgress.opensAtLaunch(OnboardingFlow.launchProgress, explicitStepRequested: OnboardingParity.requestedStep != nil) {
            showOnboarding(restart: false)
        }
        if on(.demoArg), CommandLine.arguments.contains("--demo") { demo.play() }
        if on(.motionOpenArg) { motionOpenIfRequested() }
        // An "Allow all" sweep that macOS interrupted (Screen Recording's Quit and Reopen) picks up where it
        // stopped. Only a sweep the person started minutes ago resumes; nothing is asked twice.
        if on(.settingsWindow) { permissionSweep.resumeIfSaved { [weak self] in self?.showPermissions() } }
    }

    /// Drives Canopy notch lights and closed-wing cues as Face presence scans, enrolls, recognizes, or steps away.
    private func handleFacePresenceStateChange(from previous: FacePresenceMachine.State, to current: FacePresenceMachine.State) {
        guard !TopBarStyle.isSnapshot, topBar.cuesEnabled else { return }
        switch current {
        case .watching:
            switch previous {
            case .off, .paused, .needsCameraConsent, .enrolling, .unavailable:
                topBar.flash(.faceScan)
                topBar.show(.facePresence(title: "Checking face", symbol: "faceid", recognized: false))
            default:
                break
            }
        case .enrolling:
            topBar.flash(.faceScan)
            topBar.show(.facePresence(title: "Enrolling face", symbol: "person.crop.circle.badge.plus", recognized: false))
        case .present:
            switch previous {
            case .watching, .away, .enrolling:
                topBar.flash(.faceConfirmed)
                topBar.show(.facePresence(title: "Face recognized", symbol: "faceid", recognized: true))
            default:
                break
            }
        case .away:
            if case .present = previous {
                topBar.show(.facePresence(title: "Stepping away", symbol: "person.crop.circle.badge.clock", recognized: false))
            }
        case .paused(.lockedByZeus):
            topBar.show(.facePresence(title: "Locked", symbol: "lock.fill", recognized: false))
        default:
            break
        }
    }

    private var sensitiveCueTask: Task<Void, Never>?

    /// Keeps the capture cue visible for the whole capture: re-shown until cleared with nil.
    private func setSensitiveCue(_ text: String?) {
        sensitiveCueTask?.cancel()
        sensitiveCueTask = nil
        guard let text else { return }
        topBar.show(.hint(text))
        sensitiveCueTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.topBar.show(.hint(text))
            }
        }
    }

    /// The `zeus debug` handlers behind the command center (not wired in a QA startup).
    private func wireDebugCommands() {
        commands.onDebugOpenSettings = { [weak self] sectionName -> Bool in
            guard let self else { return false }
            self.panel?.close()
            if self.notch.model.presentation == .panel { self.notch.show(.closed) }
            if let sectionName, !sectionName.isEmpty {
                guard let section = GSSection.matching(sectionName) else {
                    return false
                }
                self.glanceSettings.show(section)
            } else {
                self.glanceSettings.show()
            }
            return true
        }
        commands.onSensitiveCue = { [weak self] text in
            self?.setSensitiveCue(text)
        }
        commands.onOfferKeyRemoval = { source in
            AssistantKeyImporter.offerRemoval(of: source)
        }
        commands.onDebugOnboarding = { [weak self] isPreview in
            guard let self else { return }
            self.showOnboarding(restart: !isPreview)
        }
        commands.onDebugScreenshot = { [weak self] base, filter in
            guard let self else { return [] }
            var named: [(name: String, window: NSWindow)] = []
            if let w = self.notch.debugWindow { named.append(("notch", w)) }
            if let w = self.glanceSettings.debugWindow { named.append(("settings", w)) }
            if let w = self.guide.debugWindow { named.append(("onboarding", w)) }
            return DebugScreenshot.capture(windows: named, base: base, filter: filter)
        }
        commands.onDebugTab = { [weak self] tabName in
            guard let self else { return false }
            let lower = tabName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard let tab = TopBarTab.allCases.first(where: { $0.rawValue.lowercased() == lower || $0.title.lowercased() == lower }) else { return false }
            self.topBar.selectedTab = tab
            self.notch.show(.panel)
            return true
        }
        commands.onTopBar = { [weak self] in
            self?.topBar
        }
        commands.onNotchVisibility = { [weak self] open in
            self?.notch.show(open ? .panel : .closed)
        }
        commands.onDebugHUDState = { [weak self] in
            self?.topBar.hudStateJSON() ?? "{}"
        }
        commands.onDebugPermissions = { [weak self] in
            guard let self else { return "ERROR permissions model unavailable" }
            self.permissions.refresh()
            return self.permissions.capturePermissionsReport
        }
        commands.onDebugPresence = { arg in
            switch arg.lowercased() {
            case "on": CursorPresenceController.isEnabled = true
            case "off":
                CursorPresenceController.isEnabled = false
                CursorPresenceController.shared.stop()
            default: break
            }
            let on = CursorPresenceController.isEnabled
            let tracking = CursorPresenceController.shared.isTracking
            // `currentFrame()` is AppKit coordinates (bottom-left origin); `zeus debug` and the
            // E2E harness compare against Quartz-space pointer positions (top-left origin, same
            // as AXSnapshot and screenshots), so flip before reporting -- see `CursorAnchor.
            // flipToQuartz`.
            let mainHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
            let frame = CursorPresenceController.shared.currentFrame().map { CursorAnchor.flipToQuartz($0, mainScreenHeight: mainHeight) }
            let frameText = frame.map { "{\"x\":\($0.origin.x),\"y\":\($0.origin.y),\"w\":\($0.size.width),\"h\":\($0.size.height)}" } ?? "null"
            return "{\"presence.nearCursor\":\(on),\"tracking\":\(tracking),\"frame\":\(frameText)}"
        }
        commands.onDebugDictateFile = { [weak self] path in
            guard let self else { return "ERROR no app" }
            let resolved = DebugAudioPath.resolve(path)
            let url = URL(fileURLWithPath: resolved)
            guard FileManager.default.fileExists(atPath: url.path) else { return "ERROR file not found: \(resolved)" }
            // E2E dictation clips must run Murmur first. Wake-before-dictation let a false wake
            // or a stale history `ok` pass while TextEdit stayed empty (integrator FIX 02:16).
            let murmur = await self.dictation.injectDictationFile(url)
            if murmur == "ok" { return murmur }
            if let wake = await WakeWordController.shared.injectWakeFile(url) { return wake }
            return murmur
        }
        commands.onDebugWakeFile = { path in
            let resolved = DebugAudioPath.resolve(path)
            let url = URL(fileURLWithPath: resolved)
            guard FileManager.default.fileExists(atPath: url.path) else { return "ERROR file not found: \(resolved)" }
            return await WakeWordController.shared.injectWakeFile(url) ?? "ERROR wake not heard"
        }
        commands.onDebugHandsLive = { [weak self] in
            guard let self else { return "FAIL no app" }
            defer {
                self.buddy.idle()
                self.buddy.hideCaptionNow()
                AvatarStatus.shared.set(\.turn, .idle)
            }
            return HandsLive.run { cue in
                let screenHeight = NSScreen.screens.first?.frame.maxY ?? 0
                let point = CGPoint(x: CGFloat(cue.x), y: screenHeight > 0 ? screenHeight - CGFloat(cue.y) : CGFloat(cue.y))
                self.buddy.point(to: point, label: cue.label)
            } onPreview: { preview in
                self.notch.model.workBehind = preview
                if preview?.streaming == true { self.notch.show(.peek) }
                if preview == nil, self.notch.model.selectionEdit == nil { self.notch.show(.closed) }
            }
        }
        commands.onDebugSelection = { [weak self] edit in
            HandsHUD.shared.present(edit, notch: self?.notch)
        }
        commands.onDebugUpdate = { arg in
            let trimmed = arg.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "clear" {
                UpdateCoordinator.shared.setDebugFakeVersion(nil)
                return "update fake cleared"
            }
            if trimmed.hasPrefix("fake ") {
                let version = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                UpdateCoordinator.shared.setDebugFakeVersion(version)
                return "update fake \(version)"
            }
            if trimmed == "dismiss" {
                UpdateCoordinator.shared.dismissCurrent()
                return "update dismissed"
            }
            return "update usage: fake <version> | clear | dismiss"
        }
        commands.onDebugScreenShare = { arg in
            let store = SettingsStore.shared
            switch arg.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "on":
                store.set(ZeusScreenSharePolicy.showInSharingKey, "true")
                ZeusWindowSharing.refreshFromAppState(teleprompterSessionHidden: false)
                return "screen-share on"
            case "off":
                store.set(ZeusScreenSharePolicy.showInSharingKey, "false")
                ZeusWindowSharing.refreshFromAppState(teleprompterSessionHidden: false)
                return "screen-share off"
            case "state":
                let show = store.bool(ZeusScreenSharePolicy.showInSharingKey)
                let visible = ZeusScreenSharePolicy.zeusSurfacesVisible(
                    showInScreenSharing: show,
                    meetingActive: MeetingState.active,
                    teleprompterSessionHidden: false
                )
                return "showInScreenSharing=\(show) visibleInCapture=\(visible) statusItem=always"
            default:
                return "screen-share usage: on | off | state"
            }
        }
        commands.onDebugEngineLogos = { path async in
            let directory = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
            do {
                let paths = try EngineBrandSnapshotExport.writeRows(to: directory, scales: [2, 4])
                return paths.joined(separator: "\n")
            } catch {
                return "ERROR \(error)"
            }
        }
        commands.onDebugRecord = { arg async in
            await RecordlyController.shared.runDebug(plan: RecordlyDebugPlanParser.parse(arg))
        }
        commands.onDebugAnimate = { [weak self] effect in
            guard let self else { return false }
            let lower = effect.lowercased()
            let captureBoost: TimeInterval = 3.5
            NotchControllerBridge.controller?.boostCaptureVisibility(for: captureBoost)
            ScreenEdgeGlowController.shared.boostCaptureVisibility(for: captureBoost)
            EdgeWaveController.shared.boostCaptureVisibility(for: captureBoost)
            ScreenCornerOverlay.shared.boostCaptureVisibility(for: captureBoost)
            TilingFocusBorder.shared.boostCaptureVisibility(for: captureBoost)
            TilingKeySheet.shared.boostCaptureVisibility(for: captureBoost)
            return NotchDebugAnimator.run(lower, topBar: self.topBar)
        }
    }

    /// `Zeus --motion-open 3`: opens the notch 3 s after launch and again 4 s after that (each held
    /// 3 s, then closed), with no pointer involved, so a 60 fps recording of the open/close motion
    /// (or of tab clicks made below the hover zone) catches only Zeus, not Glance. The second open is
    /// the warm one, like a normal hover.
    private func motionOpenIfRequested() {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--motion-open"), flag + 1 < arguments.count,
              let delay = Double(arguments[flag + 1]) else { return }
        Task { @MainActor [notch] in
            try? await Task.sleep(for: .seconds(delay))
            for _ in 0..<2 {
                notch.show(.panel)
                try? await Task.sleep(for: .seconds(3))
                notch.show(.closed)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard on(.deepLinks) else { return }
        DeepLinks.isDictating = { [weak self] in self?.topBar.isDictating ?? false }
        DeepLinks.requestDictationStart = { [weak self] in
            guard let self else { return }
            if let tab = TopBarTab.allCases.first(where: { $0.rawValue.lowercased() == "dictation" || $0.title.lowercased() == "dictation"
                || $0.rawValue.lowercased() == "murmure" || $0.title.lowercased() == "murmure" }) {
                self.topBar.selectedTab = tab
            }
            self.notch.show(.panel)
            self.topBar.show(.hint("A link asked Zeus to start dictation. Press the dictation key or mic here to begin."))
        }
        DeepLinks.openSettings = { [weak self] section in
            let key = section?.lowercased()
            self?.showSettings(GSSection.allCases.first { $0.rawValue.lowercased() == key && $0.isShown }
                ?? section.flatMap(GSSection.matching).flatMap { $0.isShown ? $0 : nil })
        }
        DeepLinks.handle(urls)
    }

    /// Opening ZEUS again (Finder, Spotlight) shows the panel, or Settings when the menu bar
    /// icon is hidden or crowded out, so ZEUS is always reachable.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard on(.panelUI) else { return false }
        if statusItem.isVisible, let buttonWindow = statusItem.button?.window, buttonWindow.frame.width > 0,
           buttonWindow.occlusionState.contains(.visible) {
            openPanel(below: buttonWindow.frame)
        } else if on(.settingsWindow) {
            showSettings()
        } else if let buttonWindow = statusItem.button?.window {
            openPanel(below: buttonWindow.frame)
        }
        return false
    }

    /// Floating chat leaves after three seconds. The post-task message uses that same clock.
    /// When the bolt is not always in the notch, "Playing" beside Zeus leaves with it,
    /// unless a new listen has started, Zeus is still speaking, or the guide is still flying.
    private func dismissAfterFinishedTask() {
        chatWindow?.armIdleDismiss()
        taskDismiss?.cancel()
        taskDismiss = Task { @MainActor [weak self] in
            // Wait for active speech or pointing explanation to finish before starting the 3 s clear.
            while let self, !Task.isCancelled,
                  self.voice?.isSpeaking == true || self.pointing?.explanation.isBusy == true {
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard let self, !Task.isCancelled else { return }
            self.buddy.hideCaption(after: PostTaskStatusClear.dismissSeconds)
            guard TaskSurfaceDismiss.shouldAutoDismiss(boltInNotch: AvatarStatus.shared.alwaysInNotch) else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(PostTaskStatusClear.dismissSeconds))
                guard !Task.isCancelled else { return }
                let stillActive = self.voice?.isListening == true
                    || self.voice?.turnRunning == true
                    || self.voice?.isSpeaking == true
                    || self.pointing?.explanation.isBusy == true
                if stillActive { return }
                let step = PostTaskStatusClear.stuckChromeStep(
                    alwaysOn: AvatarStatus.shared.alwaysInNotch,
                    listening: false,
                    activity: self.buddy.postTaskActivity(),
                    notchBusy: self.notchChromeIsBusy()
                )
                if step.waitAgain { continue }
                if step.hideCaption { self.buddy.hideCaptionNow() }
                if step.idleCompanion { self.buddy.idle() }
                if step.dismissNotch {
                    let presentation = self.notch.model.presentation
                    if presentation == .panel || presentation == .peek {
                        self.notch.dismissAutomatically()
                    }
                }
                return
            }
        }
    }

    /// The open notch is in the middle of something the person still needs.
    private func notchChromeIsBusy() -> Bool {
        if notch.model.approval != nil { return true }
        if topBar.menuOpen == true { return true }
        if topBar.tabEditing == true { return true }
        if topBar.homeCustomizing == true { return true }
        if topBar.prompterActive == true { return true }
        return false
    }

    /// Writes the pointing meter's yellow bars only when the drawn level changes.
    private func publishPointingMic(listening: Bool, level: Double?) {
        _ = pointingMicIndicator.sample(listening: listening, level: level)
        let shown = pointingMicIndicator.level
        let meter = pointingMicIndicator.meter
        if topBar.micLevel != meter { topBar.micLevel = meter }
        if buddy.model.audioLevel != shown { buddy.model.audioLevel = shown }
    }

    private var effectiveTalkVoiceAccess: VoiceAccess {
        dictation?.voiceEngine != nil ? VoicePermissions.microphoneOnlyAccess : VoicePermissions.access
    }

    /// Whether a turn opened: false tells the key machine nothing is listening, so no release or cancel is owed.
    /// A press that has to ask returns false. A second press while that prompt is up joins it instead of asking again.
    private func talkKeyPressed(builtinCue: Bool = true) -> Bool {
        guard on(.talkHotkey), voice != nil else { return false }
        let localEngineReady = dictation?.voiceEngine != nil
        let decision = localEngineReady
            ? hotkeyPermissions.press(voice: hotkeyVoice(VoicePermissions.microphoneOnlyAccess))
            : hotkeyPermissions.press(voice: hotkeyVoice(VoicePermissions.access))
        switch decision {
        case .start(let recovered):
            return beginPermissionHold(recovered: recovered, builtinCue: builtinCue)
        case .ask:
            hotkey.cancelRecoveredHold()
            ExplanationAudioArbitration.yieldToNewCapture()
            WakeWordController.shared.talkKeyHeld = true
            buddy.call()
            VoiceLog.log("key", "talk shortcut pressed (access \(effectiveTalkVoiceAccess))")
            NotificationCenter.default.post(name: Speaker.talkKeyPressed, object: nil)
            Task { @MainActor in
                let access = localEngineReady
                    ? await VoicePermissions.ensureMicrophoneOnly()
                    : await VoicePermissions.ensure(explicit: true)
                self.finishTalkPrompt(access, builtinCue: builtinCue)
            }
            return false
        case .joined:
            hotkey.cancelRecoveredHold()
            return false
        case .degrade:
            WakeWordController.shared.talkKeyHeld = false
            Task { @MainActor in
                _ = localEngineReady
                    ? await VoicePermissions.ensureMicrophoneOnly()
                    : await VoicePermissions.ensure(explicit: true)
            }
            return false
        case .wait:
            WakeWordController.shared.talkKeyHeld = false
            return false
        case .superseded:
            return false
        }
    }

    /// The microphone prompt returned. Only the latest press may start, and a second delivery of the same answer does not.
    private func finishTalkPrompt(_ access: VoiceAccess, builtinCue: Bool) {
        switch hotkeyPermissions.recover(voice: hotkeyVoice(access), keyStillDown: hotkey.shortcutIsDown()) {
        case .start:
            // The original press already told the key machine it does not own this turn.
            _ = beginPermissionHold(recovered: true, builtinCue: builtinCue)
        case .degrade:
            WakeWordController.shared.talkKeyHeld = false
        case .wait(let hint):
            WakeWordController.shared.talkKeyHeld = false
            if hint {
                topBar.show(.hint("Zeus can hear you now: hold Control + Option again"))
            }
        case .ask, .joined, .superseded:
            break
        }
    }

    /// A recovered start is outside the key machine, so the press reports false and the release
    /// belongs to the monitor. A ready press reports whether the microphone opened.
    private func beginPermissionHold(recovered: Bool, builtinCue: Bool) -> Bool {
        if recovered {
            hotkey.noteRecoveredHold()
            if !beginTalkHold(builtinCue: builtinCue) {
                hotkeyPermissions.cancelRecovered()
                hotkey.cancelRecoveredHold()
            }
            return false
        }
        hotkey.cancelRecoveredHold()
        return beginTalkHold(builtinCue: builtinCue)
    }

    private func hotkeyVoice(_ access: VoiceAccess) -> CommandHotkeyAccess.Voice {
        switch access {
        case .ready: .ready
        case .needsPrompt: .needsPrompt
        case .denied: .denied
        }
    }

    /// Opens the talk hold. False means the microphone did not start.
    private func beginTalkHold(builtinCue: Bool) -> Bool {
        guard on(.talkHotkey), voice != nil else { return false }
        ExplanationAudioArbitration.yieldToNewCapture()
        WakeWordController.shared.talkKeyHeld = true
        buddy.call()
        VoiceLog.log("key", "talk shortcut pressed (access \(VoicePermissions.access))")
        NotificationCenter.default.post(name: Speaker.talkKeyPressed, object: nil)
        let took = voice?.press(builtinCue: builtinCue) ?? false
        if !took { WakeWordController.shared.talkKeyHeld = false }
        return took
    }

    /// Desktop pointing: on by default (`docs/FIRST-RUN-DEFAULTS.md`). Starting it only installs the key
    /// listener (gated by the owner's own Accessibility/Input Monitoring grant); no capture and no
    /// prompt happens until the keys are held, and a screenshot needs Screen Recording already granted.
    private func syncPointing() {
        guard on(.pointingHotkey) else { return }
        syncDictationPreset()
        if PointingSettings.enabled { pointingController().start() }
        else if let pointing { pointing.stop(); self.pointing = nil; pointingProviders = nil }
    }

    /// Tiling: off until the owner turns it on (`tiling.enabled`). Starting it installs the key layer and waits for
    /// Accessibility without a prompt; turning it off removes everything. Cheap when nothing changed, because the
    /// settings notify on every preference write.
    private func syncTiling() {
        guard on(.tiling) else { return }
        if FeatureSettings.tilingEnabled() { TilingController.shared.start() } else { TilingController.shared.stop() }
    }

    /// The optional Fn+Control dictation key. Off by default; turning it off restores the previous key.
    private func syncDictationPreset() {
        // Writing the key notifies this observer again.
        guard !syncingDictationPreset else { return }
        syncingDictationPreset = true
        defer { syncingDictationPreset = false }
        let defaults = UserDefaults.standard
        let appliedKey = "dictation.fnControl.applied"
        let wanted = PointingSettings.dictationFnControl
        let current = Shortcut.stored(ShortcutStore.loadDictation(defaults))
        switch DictationFnControlPreset.step(wanted: wanted, applied: defaults.bool(forKey: appliedKey), current: current,
                                             saved: defaults.string(forKey: DictationFnControlPreset.savedKey)) {
        case .none:
            break
        case .switchOff:
            defaults.removeObject(forKey: DictationFnControlPreset.savedKey)
            defaults.set(false, forKey: "pointing.dictationFnControl")
            defaults.set(false, forKey: appliedKey)
            return
        case .write(let key, let saved):
            let next: Shortcut? = Shortcut.parse(key)
            guard next != nil || key == "off" else { return }
            if let saved { defaults.set(saved, forKey: DictationFnControlPreset.savedKey) }
            else { defaults.removeObject(forKey: DictationFnControlPreset.savedKey) }
            DictationSettings.shared.key = next
        }
        if defaults.bool(forKey: appliedKey) != wanted { defaults.set(wanted, forKey: appliedKey) }
    }

    private func pointingController() -> PointingController {
        if let pointing { return pointing }
        let acquireMic: () throws -> Void = { [weak self] in
            guard let self, !self.topBar.isDictating, self.voice?.isListening != true,
                  !ScribeController.shared.phase.isActive,
                  ![RecordlyController.Phase.starting, .recording, .stopping].contains(RecordlyController.shared.phase) else {
                throw ExplanationMicrophoneError.busy
            }
            self.voice?.stopSpeaking()
            WakeWordController.shared.talkKeyHeld = true
            ExplanationAudioArbitration.onTakeover = { [weak self] in self?.pointing?.interrupt() }
        }
        let releaseMic = {
            ExplanationAudioArbitration.onTakeover = nil
            WakeWordController.shared.talkKeyHeld = false
        }
        // TTS playback takes audio arbitration without lighting the push-to-talk hold indicator.
        let acquireAudio: () throws -> Void = { [weak self] in
            guard let self, !self.topBar.isDictating, self.voice?.isListening != true,
                  !ScribeController.shared.phase.isActive,
                  ![RecordlyController.Phase.starting, .recording, .stopping].contains(RecordlyController.shared.phase) else {
                throw ExplanationMicrophoneError.busy
            }
            self.voice?.stopSpeaking()
            ExplanationAudioArbitration.onTakeover = { [weak self] in self?.pointing?.interrupt() }
        }
        let releaseAudio = {
            ExplanationAudioArbitration.onTakeover = nil
        }
        let providers = PointingProviders(
            anyLLM: { (AIConnections.shared.anyLLM, AIConnections.shared.anyLLMCredential()) },
            localOnly: { FeatureSettings.bool("explanation.localOnly", default: false) },
            anyLLMComplete: { AIConnections.shared.anyLLM.isComplete })
        providers.speech.onFallback = { [weak self] path, _ in
            self?.topBar.show(.hint("Using Mac voice instead of \(path.title)."))
        }
        let pointingPlayer = ExplanationAudioPlayer()
        pointingPlayer.onOutputDeviceRecovery = { [weak self] message in
            self?.topBar.show(.hint(message))
        }
        // In memory only: a desktop session is never written to disk.
        let controller = ExplanationController(provider: providers.model, speechProvider: providers.speech,
            player: pointingPlayer,
            microphone: ExplanationMicrophone(acquire: acquireMic, release: releaseMic), acquireAudio: acquireAudio, releaseAudio: releaseAudio)
        controller.reduceMotion = Motion.reduced
        controller.localInput = dictation?.whisperKit
        let marker = PointingController.Marker(
            listen: { [weak self] in self?.buddy.listen() },
            think: { [weak self] in self?.buddy.think() },
            idle: { [weak self] in self?.buddy.idle() },
            flight: { [weak self] point, label in self?.buddy.flight(to: point, label: label) != nil })
        let pointing = PointingController(explanation: controller, marker: marker,
            prepare: { await providers.prepareTurn() },
            recordAudio: { providers.recordFirstAudio(secondsSinceRelease: $0) })
        pointing.setSessionMemoryEnabled(SettingsStore.shared.bool("pointing.memory.enabled"))
        pointing.say = { [weak self] text in self?.voice?.say(text) }
        controller.microphone.onLevelChanged = { [weak self] level in
            guard let self else { return }
            let pointingListening = self.pointing?.explanation.microphone.state == .listening
            guard pointingListening, self.voice?.isListening != true else { return }
            self.publishPointingMic(listening: true, level: level)
        }
        pointing.onPTTStateChanged = { [weak self] held, listening in
            guard let self else { return }
            if self.topBar.talkHeld != held { self.topBar.talkHeld = held }
            if self.topBar.micListening != listening { self.topBar.micListening = listening }
            if !held && !listening, self.voice?.isListening != true {
                self.publishPointingMic(listening: false, level: nil)
            }
        }
        pointing.onNotice = { [weak self] notice in
            switch notice {
            case .hint(let text): self?.topBar.show(.hint(text))
            case .permission(let text, let pane): self?.topBar.show(.permission(text, pane: pane))
            }
        }
        pointing.hotkey.onUnavailable = { [weak self] in
            self?.topBar.show(.permission("Pointing needs Input Monitoring or Accessibility to see the hold keys.", pane: "Privacy_ListenEvent"))
        }
        self.pointing = pointing; pointingProviders = providers
        PointingSurfaceBridge.shared = pointing
        ZeusWindowSharing.refreshFromAppState(teleprompterSessionHidden: teleprompterPrivate)
        PointingSessionMemoryBridge.setEnabled = { [weak pointing] enabled in
            pointing?.setSessionMemoryEnabled(enabled)
        }
        PointingSessionMemoryBridge.clear = { [weak pointing] in
            pointing?.clearSessionMemory()
        }
        PointingSessionMemoryBridge.summary = { [weak pointing] in
            guard let listing = pointing?.sessionMemoryListing() else { return "No in-memory pointing snapshots." }
            let count = listing.snapshots.count
            return count == 0 ? "No in-memory pointing snapshots." : "\(count) in-memory snapshot\(count == 1 ? "" : "s") (RAM only)."
        }
        PointingSessionMemoryBridge.canUndoClipboard = { [weak pointing] in
            pointing?.canUndoClipboard ?? false
        }
        PointingSessionMemoryBridge.undoClipboard = { [weak pointing] in
            pointing?.undoClipboardWrite() ?? false
        }
        buddy.onPointingClick = { [weak pointing] point in
            if WalkthroughController.shared.isRunning { return true }
            return pointing?.guideClick(at: point) ?? false
        }
        buddy.onPointingReturnedHome = { [weak pointing] in
            pointing?.guideReturnedHome()
        }
        return pointing
    }

    /// The same Retry opening and Retry save buttons the explanation pane draws. Nothing is opened.
    private func retryButtonWords() -> (open: String, save: String) {
        guard let controller = explanation else { return ("Hidden", "Hidden") }
        let open = (!controller.canInteract && controller.phase != .loading && !controller.isClosing) ? "Shown" : "Hidden"
        let save = controller.saveProblem == nil ? "Hidden" : "Shown"
        return (open, save)
    }

    /// The same playback buttons the explanation pane draws. Nothing is played or stopped.
    private func beatButtonWords() -> (lead: String, tail: String) {
        guard let controller = explanation else { return ("Away", "Away") }
        let shown = controller.isBusy || controller.canReplay || controller.isReplaying
        guard shown else { return ("Away", "Away") }
        let live = controller.canInteract
        let lead: String
        if controller.muted {
            lead = (live && controller.phase == .captions) ? "Next" : "Soft"
        } else if controller.isBusy {
            if controller.phase == .paused { lead = live ? "Resume" : "Rest" }
            else if controller.phase == .speaking { lead = live ? "Pause" : "Hold" }
            else { lead = "Hold" }
        } else {
            lead = "Away"
        }
        let tail: String
        if controller.isReplaying { tail = live ? "Return" : "Back" }
        else if controller.isBusy { tail = live ? "Stop" : "Halt" }
        else { tail = (live && controller.canReplay) ? "Replay" : "Dim" }
        return (lead, tail)
    }

    private func visualExplanation() -> ExplanationController? {
        guard on(.chatWindow), FeatureSettings.bool("explanation.enabled", default: false) else { return nil }
        if let explanation { return explanation }
        let acquire: () throws -> Void = { [weak self] in
            guard let self, !self.topBar.isDictating, self.voice?.isListening != true,
                  !ScribeController.shared.phase.isActive,
                  ![RecordlyController.Phase.starting, .recording, .stopping].contains(RecordlyController.shared.phase) else {
                throw ExplanationMicrophoneError.busy
            }
            self.voice?.stopSpeaking()
            WakeWordController.shared.talkKeyHeld = true
            ExplanationAudioArbitration.onTakeover = { [weak self] in self?.explanation?.stop() }
        }
        let release = {
            ExplanationAudioArbitration.onTakeover = nil
            WakeWordController.shared.talkKeyHeld = false
        }
        let provider = ExplanationHTTPProvider(configuration: {
            (AIConnections.shared.anyLLM, AIConnections.shared.anyLLMCredential())
        }, localOnly: { FeatureSettings.bool("explanation.localOnly", default: false) })
        let storeFactory: () throws -> ExplanationHistoryStore = {
            guard let root = ExplanationHistoryStore.productionRootURL() else { throw CocoaError(.fileNoSuchFile) }
            return try ExplanationHistoryStore(root: root)
        }
        let store = try? storeFactory()
        let microphone = ExplanationMicrophone(acquire: acquire, release: release)
        let player = ExplanationAudioPlayer()
        player.onOutputDeviceRecovery = { [weak self] message in
            self?.topBar.show(.hint(message))
        }
        let controller = ExplanationController(provider: provider, speechProvider: SystemExplanationSpeechOutput(),
            player: player,
            microphone: microphone, store: store, storeFactory: storeFactory, acquireAudio: acquire, releaseAudio: release)
        controller.localInput = dictation?.whisperKit
        controller.onSubmission = { [weak controller] text in
            guard let history = controller?.history else { return }
            ChatModel.shared.retainVisualConversation(title: text, explanationID: history.id,
                                                     conversationID: history.canonicalScene.sessionID)
        }
        explanation = controller
        ExplanationSurfaceBridge.shared = controller
        ZeusWindowSharing.refreshFromAppState(teleprompterSessionHidden: teleprompterPrivate)
        return controller
    }

    private func deleteExplanationHistory(_ id: UUID, historyID: UUID) {
        guard explanationDeletionTasks[historyID] == nil else { return }
        // Admission is synchronous: delete→quit in the same run loop cannot
        // outrun the asynchronous deletion task and silently retain the record.
        failedExplanationDeletions[historyID] = id
        explanationDeletionTasks[historyID] = Task { @MainActor [weak self] in
            guard let self else { return }
            let removed: Bool
            if let explanation = self.explanation { removed = await explanation.deleteConversation(id, expectedHistoryID: historyID) }
            else if let root = ExplanationHistoryStore.productionRootURL(), let store = try? ExplanationHistoryStore(root: root) {
                do {
                    do { try await store.delete(id: historyID) }
                    catch ExplanationHistoryStore.StoreError.notFound { /* Exact target is already absent. */ }
                    let list: ExplanationHistoryStore.Listing?
                    do { list = try await store.list() }
                    catch ExplanationHistoryStore.StoreError.notFound { list = nil }
                    for record in list?.records ?? [] where record.sessionID == id {
                        do { try await store.delete(id: record.id) }
                        catch ExplanationHistoryStore.StoreError.notFound { /* Already removed. */ }
                    }
                    removed = true
                } catch { removed = false }
            } else { removed = false }
            if removed { self.failedExplanationDeletions[historyID] = nil }
            else { self.topBar.show(.hint("Linked explanation history could not be deleted. Zeus will retry before quitting.")) }
            self.explanationDeletionTasks[historyID] = nil
        }
    }

    private func playDemo() {
        guard on(.demoPlayback) else { return }
        panel.close()
        demo.play()
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        // A QA startup keeps the status item but opens nothing from it: no panel, no context menu.
        guard on(.panelUI) else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
            return
        }
        if panel.isVisible {
            panel.close()
        } else if let buttonWindow = sender.window {
            openPanel(below: buttonWindow.frame)
        }
    }

    private func openPanel(below frame: NSRect) {
        guard on(.panelUI) else { return }
        if on(.connectionsRefresh) { Task { await connections.refresh() } }
        permissions.refresh()
        panel.show(below: frame)
    }

    private func showContextMenu() {
        let menu = NSMenu()
        if let menuBarClipboard {
            for item in menuBarClipboard.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Set Up ZEUS…", action: #selector(setupFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Play Demo", action: #selector(playDemoFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Chat with ZEUS…", action: #selector(openChatFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Whiteboard Overlay", action: #selector(toggleWhiteboardFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Teleprompter Window", action: #selector(openPrompterFromMenu), keyEquivalent: "").target = self
        // menuBarAppSwitcher: visible apps the user can bring forward. Left click stays the Zeus panel.
        if let menuBarAppSwitcher {
            menu.addItem(.separator())
            for item in menuBarAppSwitcher.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        // menuBarNightShift: the switch that hides the readout. Left click stays the Zeus panel.
        if let menuBarNightShift {
            for item in menuBarNightShift.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        let stop = menu.addItem(withTitle: "Stop Speaking", action: #selector(stopSpeakingFromMenu), keyEquivalent: "")
        stop.target = self
        stop.isEnabled = voice?.isSpeaking == true
            || explanation?.isBusy == true
            || pointing?.explanation.isBusy == true
            || (pointing != nil && pointing?.state != .idle)
            || pointing?.explanation.overlayVisible == true
        if PointingSessionMemoryBridge.canUndoClipboard() {
            let undoCopy = menu.addItem(withTitle: "Undo Last Pointing Copy", action: #selector(undoPointingCopyFromMenu), keyEquivalent: "")
            undoCopy.target = self
            undoCopy.isEnabled = true
        }
        menu.autoenablesItems = false
        menu.addItem(.separator())
        menu.addItem(ScreenShareQuickToggle.menuItem(target: self, action: #selector(toggleScreenShareFromMenu)))
        ScreenShareQuickToggle.installCatcher(on: menu)
        menu.addItem(.separator())
        if let menuBarMeters {
            for item in menuBarMeters.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        if let menuBarSound {
            for item in menuBarSound.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        // menuBarSnap: left, right, top and the named preset. Left click stays the Zeus panel.
        if let menuBarSnap {
            for item in menuBarSnap.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        // menuBarFocus: the right-click switch that hides the Focus readout. Left click stays the Zeus panel.
        if let menuBarFocus {
            for item in menuBarFocus.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        // menuBarBrightness: the switch that hides the percent. Left click stays the Zeus panel.
        if let menuBarBrightness {
            for item in menuBarBrightness.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        // menuBarTrueTone: the switch that hides the readout. Left click stays the Zeus panel.
        if let menuBarTrueTone {
            for item in menuBarTrueTone.menuItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit ZEUS", action: #selector(quitFromMenu), keyEquivalent: "").target = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil // keep left click for the panel
    }

    @objc private func setupFromMenu() { showOnboarding() }
    @objc private func playDemoFromMenu() { playDemo() }
    @objc private func openChatFromMenu() {
        guard on(.chatWindow) else { return }
        chatWindow?.show()
    }
    @objc private func toggleWhiteboardFromMenu() {
        guard on(.panelUI) else { return }
        WhiteboardGlassOverlay.shared.toggle()
    }
    @objc private func openPrompterFromMenu() {
        guard on(.teleprompter) else { return }
        PrompterHub.shared.toggle()
    }
    @objc private func stopSpeakingFromMenu() {
        pointing?.interrupt()
        explanation?.stop()
        voice?.stopSpeaking()
        WhiteboardGlassOverlay.shared.clearTurnMarks()
        VisualizePresenter.shared.stop(hide: false)
    }
    @objc private func undoPointingCopyFromMenu() {
        _ = PointingSessionMemoryBridge.undoClipboard()
    }
    @objc private func openSettingsFromMenu() { showSettings() }
    @objc private func toggleScreenShareFromMenu() {
        guard ScreenShareQuickToggle.allowMenuAction() else { return }
        ScreenShareQuickToggle.toggle()
    }
    @objc private func quitFromMenu() { NSApp.terminate(nil) }

    /// The welcome guide (Sources/Zeus/Onboarding), Glance's seven steps.
    private lazy var guideServices: OnboardingServices = {
        let services = OnboardingServices(permissions: permissions)
        services.prepareDictationModel = { [weak self] in self?.dictation.prepareModel() }
        return services
    }()

    private lazy var guide: OnboardingWindowController = {
        let guide = OnboardingWindowController(services: guideServices)
        guide.onFinish = { [weak self] in self?.permissions.refresh() }
        return guide
    }()

    private func showOnboarding(restart: Bool = true) {
        guard on(.onboardingWindow) else { return }
        panel?.close()
        // Lane B Glance guide (960×760, films + living mascot). Parity hook for frame tests.
        if let step = OnboardingParity.requestedStep { guide.flow.step = step }
        guide.show(restart: restart && OnboardingParity.requestedStep == nil)
    }

    /// "Allow all" (Settings > Permissions). One per app so a sweep macOS interrupts can resume at launch.
    private lazy var permissionSweep = PermissionSweepRunner(services: guideServices)

    /// The same Turn On rows and Claude button the menu panel draws. Nothing is opened or connected.
    private func popButtonWords() -> (gate: String, code: String) {
        guard panel.isVisible else { return ("Away", "Away") }
        let gate = permissions.allGranted ? "Clear" : "Ask"
        let code = permissions.claudeHooksInstalled ? "Disconnect" : "Connect"
        return (gate, code)
    }

    /// The same Finish Setup and Chrome buttons the menu panel draws. Nothing is connected.
    private func panelButtonWords() -> (setup: String, chrome: String) {
        let setup = permissions.voiceReady ? "Hidden" : "Shown"
        let chrome: String
        if !permissions.chromeHostInstalled {
            chrome = "Connect"
        } else if permissions.chromeConnected {
            chrome = "Disconnect"
        } else {
            chrome = "Both"
        }
        return (setup, chrome)
    }

    /// The same Connect and Repair buttons the connections card draws. Nothing is connected.
    private func joinButtonWords() -> (claude: String, codex: String) {
        let claude = guideServices.isConnected(.claude) ? "Repair" : "Connect"
        let codex = guideServices.isConnected(.codex) ? "Repair" : "Connect"
        return (claude, codex)
    }

    private func bellButtonWords() -> (note: String, pane: String) {
        let note = guideServices.notificationsAllowed ? "Hidden" : "Allow"
        let pane = SystemNotificationService.shared.authorization == .denied ? "Settings" : "Hidden"
        return (note, pane)
    }

    private func permissionButtonWords() -> (sweep: String, auto: String) {
        let sweep: String
        if permissionSweep.needsRestart { sweep = "Restart" }
        else if permissionSweep.isRunning { sweep = "Stop" }
        else if !permissionSweep.allAllowed { sweep = "Allow" }
        else { sweep = "Hidden" }
        let model = guideServices.permissions
        let auto: String
        if model.automationAsking {
            auto = "Wait"
        } else if model.automationPending && !guideServices.granted(.automation) {
            auto = "Check"
        } else if guideServices.granted(.automation) {
            auto = Automation.allowedTargets.count < Automation.players.count ? "More" : "Hidden"
        } else {
            auto = "Allow"
        }
        return (sweep, auto)
    }

    /// Settings (Sources/Zeus/Settings), Glance's window and sections.
    private lazy var glanceSettings: GlanceSettingsWindowController = {
        let context = GSContext(services: guideServices)
        context.restartConnection = { [weak self] in
            self?.agentServer.stop()
            self?.agentServer.start()
        }
        context.connectionUp = { [weak self] in self?.agentServer.lastError == nil }
        context.copyLastDictation = { SettingsStore.shared.actions["dictation.copyLast"]?() }
        context.openGuide = { [weak self] in self?.showOnboarding() }
        context.showLicenses = { [weak self] in self?.showThirdPartyLicenses() }
        context.topBar = topBar
        context.drawnNotch = DrawnNotchModel.shared
        context.sweep = permissionSweep
        context.equaliser = { [weak self] in self?.equaliser }
        context.continuityTabShown = { [weak self] in self?.topBar.layout.contains(.continuity) ?? false }
        context.setContinuityTabShown = { [weak self] on in
            guard let layout = self?.topBar.layout, layout.contains(.continuity) != on else { return }
            self?.topBar.layout.toggle(.continuity)
        }
        return GlanceSettingsWindowController(context: context)
    }()

    private func showSettings(_ section: GSSection? = nil) {
        guard on(.settingsWindow) else { return }
        panel.close()
        if notch.model.presentation == .panel { notch.show(.closed) }
        glanceSettings.show(section)
    }

    /// What ships with Zeus that other people made, and where each project's license text lives.
    private func showThirdPartyLicenses() {
        let alert = NSAlert()
        alert.messageText = "Third-party licenses"
        alert.informativeText = """
        Apple's on-device speech recognition is part of macOS: no third-party model.

        Murmure's optional engines download only when you ask. Parakeet runs through the FluidAudio package (github.com/FluidInference/FluidAudio) and Whisper through WhisperKit (github.com/argmaxinc/argmax-oss-swift, MIT). Each project's license text is in its repository.

        Type: Plus Jakarta Sans, SIL Open Font License.
        """
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    /// Every in-app "Allow" lands here: Settings > Permissions explains, then asks.
    private func showPermissions() {
        guard on(.settingsWindow) else { return }
        panel.close()
        if notch.model.presentation == .panel { notch.show(.closed) }
        permissions.refresh()
        glanceSettings.show(.permissions)
    }

    private var teleprompterPrivate = false
    private var lastHidden: Bool?
    private var chimePolicy = AgentChimePolicy()
    private var lastApprovalSeen = false
    private var approvalBoltShown = false
    private var lastFailed = 0
    private var feedTicks = 0
    private var lastMeetingCheck = Date.distantPast
    private let agentsAwake = KeepAwake(kind: .system)
    private let notificationPeeker = NotificationPeeker()
    private var menuBarBadgeHost: NSHostingView<MenuBarUpdateBadge>?
    private var avatarFeedTimer: Timer?

    /// Builds the equaliser with its live ports and runs the launch housekeeping. Only the owner's own stored switch
    /// starts it, so a switch left on carries over and one left off leaves no listener, no tap and no prompt.
    private func makeEqualiser() {
        let controller = EqualiserController(
            defaults: .standard,
            factory: LiveShapingTapFactory(),
            monitor: AudioProcessMonitor(),
            claim: EqualiserFileClaim(),
            scheduler: MainEqualiserScheduler(),
            ownBundleID: Bundle.main.bundleIdentifier ?? "",
            ownPID: ProcessInfo.processInfo.processIdentifier,
            zeusCaptures: {
                let polyglot = PolyglotController.shared
                let recordly = RecordlyController.shared
                return EqualiserPolicy.zeusCaptures(
                    scribe: ScribeController.shared.phase,
                    polyglotActive: polyglot.isListening || polyglot.isStarting,
                    recordlySystemAudio: recordly.isRecording && recordly.audio.systemAudio)
            },
            onProvenAllowed: { AudioSpectrumService.shared.recordProvenAllowed() },
            capturePermission: { AudioSpectrumService.shared.permission },
            observesSystem: true)
        controller.launch(switchOn: SettingsStore.shared.bool("audio.equaliser"))
        equaliser = controller
        SoundDeskModel.shared.bindEqualiser(controller)
    }

    /// Actions and live facts behind catalog rows (Settings, generated from the Glance inventory).
    private func wireSettingsCatalog() {
        let store = SettingsStore.shared
        store.onChange = { [weak self] id in
            switch id {
            case "general.launchAtLogin": LaunchAtLogin.set(store.bool(id))
            case "shortcut.answerKeys": self?.registerShortcuts()
            case "notch.displays": self?.notch.refreshDisplays(force: true)
            case MusicAwakeHold.settingID: MusicAwakeHold.shared.setEnabled(store.bool(id))
            case ScribeAutoStartMode.settingID: ScribeCallWatcher.shared.follow()
            case ZeusScreenSharePolicy.showInSharingKey:
                ZeusWindowSharing.refreshFromAppState(teleprompterSessionHidden: self?.teleprompterPrivate ?? false)
            case FacePresenceController.switchID, FacePresenceController.lockAfterID:
                FacePresenceController.shared.settingChanged(id)
            case "about.autoUpdate", "about.updateFeedURL":
                UpdateCoordinator.shared.refreshBadge()
            case AudioSpectrumService.liveKey: AudioSpectrumService.shared.liveSpectrumChanged(on: store.bool(id))
            case "audio.equaliser": self?.equaliser?.setSwitch(store.bool(id))
            case ChimeSettingsKey.enabled, ChimeSettingsKey.volume, ChimeSettingsKey.closePath, ChimeSettingsKey.openPath:
                LockChimeController.shared.reload()
            case AudioSpectrumService.sensitivityKey: AudioSpectrumService.shared.sensitivityChanged()
            case "screen.roundBottomCorners", "screen.cornerRadius": ScreenCornerOverlay.shared.settingsChanged()
            case MusicLaunchBlockerPolicy.settingID: MusicLaunchBlockerController.shared.sync()
            case SleepBluetoothPolicy.settingID: SleepBluetoothController.shared.sync()
            case DockUtilityPolicy.previewSettingID,
                 DockUtilityPolicy.clickActionsSettingID,
                 DockUtilityPolicy.clickModeSettingID:
                DockUtilityController.shared.sync()
            case MouseUtilityTransform.reverseWheelSettingID,
                 MouseUtilityTransform.reverseHorizontalSettingID,
                 MouseUtilityTransform.smoothScrollSettingID,
                 MouseUtilityTransform.smoothSpeedSettingID,
                 MouseUtilityTransform.smoothResponseSettingID,
                 MouseUtilityTransform.scrollSpeedSettingID,
                 MouseUtilityTransform.scrollZoomSettingID,
                 MouseUtilityTransform.scrollZoomModifierSettingID,
                 MouseUtilityTransform.linearScrollSettingID,
                 MouseUtilityTransform.linearScrollLinesSettingID,
                 MouseUtilityTransform.sidewaysModifierSettingID,
                 MouseUtilityTransform.linearAccelSettingID,
                 MouseUtilityTransform.sideButtonsSettingID,
                 MouseUtilityTransform.buttonShortcutsSettingID,
                 MouseUtilityTransform.button3ActionSettingID,
                 MouseUtilityTransform.button4ActionSettingID,
                 MouseUtilityTransform.button5ActionSettingID,
                 MouseUtilityTransform.button3ShortcutSettingID,
                 MouseUtilityTransform.button4ShortcutSettingID,
                 MouseUtilityTransform.button5ShortcutSettingID,
                 MouseUtilityTransform.sideWheelLeftActionSettingID,
                 MouseUtilityTransform.sideWheelRightActionSettingID,
                 MouseUtilityTransform.buttonDragGesturesSettingID,
                 MouseUtilityTransform.threeFingerMiddleClickSettingID,
                 MouseUtilityTransform.debounceSettingID,
                 MouseUtilityTransform.debounceWindowSettingID,
                 MouseUtilityTransform.excludedAppsSettingID:
                MouseUtilityController.shared.sync()
            case KeyDebouncePolicy.enabledSettingID,
                 KeyDebouncePolicy.windowSettingID,
                 SuperKeyPolicy.enabledSettingID,
                 SuperKeyPolicy.triggerSettingID,
                 SuperKeyPolicy.tapActionSettingID,
                 SuperKeyPolicy.tapCustomShortcutSettingID,
                 SuperKeyPolicy.excludedAppsSettingID,
                 SnippetAutoExpandPolicy.enabledSettingID,
                 WindowUtilitiesPolicy.quitProtectionSettingID,
                 WindowUtilitiesPolicy.quitProtectionScopeSettingID,
                 WindowUtilitiesPolicy.quitProtectionModeSettingID,
                 WindowUtilitiesPolicy.quitProtectionAppsSettingID,
                 UtilityShortcutRegistry.takeoverMacOSSettingID:
                KeyboardUtilityController.shared.sync()
                self?.registerShortcuts()
            case WindowUtilitiesPolicy.appSwitcherSettingID,
                 WindowUtilitiesPolicy.appSwitcherCompactSettingID:
                WindowUtilitiesController.shared.sync()
                AppWindowSwitcherController.shared.sync()
            case WindowUtilitiesPolicy.edgeSnapSettingID,
                 WindowUtilitiesPolicy.modifierDragSettingID,
                 WindowUtilitiesPolicy.modifierDragKeySettingID,
                 WindowUtilitiesPolicy.greenButtonMaximizeSettingID,
                 WindowUtilitiesPolicy.fixedSpaceOrderSettingID,
                 WindowUtilitiesPolicy.focusFollowsMouseSettingID,
                 WindowUtilitiesPolicy.focusDelaySettingID,
                 WindowUtilitiesPolicy.quitOnCloseSettingID,
                 WindowUtilitiesPolicy.quitOnCloseAppsSettingID:
                WindowUtilitiesController.shared.sync()
            case FinderCutPastePolicy.settingID,
                 FinderCutPastePolicy.f2RenameSettingID,
                 FinderCutPastePolicy.pasteImageAsPNGSettingID,
                 FinderNewFilePolicy.settingID,
                 FinderNewFilePolicy.defaultTemplateSettingID,
                 DMGInstallPolicy.autoWatchSettingID:
                FinderUtilityController.shared.sync()
            case MusicLaunchBlockerPolicy.mediaKeyOnlySettingID:
                MusicLaunchBlockerController.shared.sync()
            case AudioPriorityPolicy.enabledSettingID,
                 AudioPriorityPolicy.outputPrioritySettingID,
                 AudioPriorityPolicy.inputPrioritySettingID:
                AudioPriorityController.shared.sync()
            case DisplayDeskHardwarePolicy.xdrHeadroomSettingID,
                 DisplayDeskHardwarePolicy.xdrBoostLevelSettingID:
                DisplayDeskController.shared.syncXDR()
            case FanControlPolicy.enabledSettingID,
                 FanControlPolicy.modeSettingID,
                 FanControlPolicy.presetSettingID,
                 FanControlPolicy.manualRPMSettingID,
                 FanControlPolicy.customCurvePointsSettingID,
                 FanControlPolicy.perFanManualRPMSettingID,
                 FanControlPolicy.safetyCutoffSettingID:
                FanControlController.shared.sync()
            case KeepAwakeTriggersPolicy.onSelectedAppsSettingID,
                 KeepAwakeTriggersPolicy.triggerAppsSettingID,
                 KeepAwakeTriggersPolicy.onACPowerSettingID,
                 KeepAwakeTriggersPolicy.onExternalDisplaySettingID:
                KeepAwakeSession.shared.syncAutoTriggers()
            case SystemTelemetryAlerts.alertsSettingID,
                 SystemTelemetryAlerts.cpuThresholdSettingID,
                 SystemTelemetryAlerts.gpuThresholdSettingID,
                 SystemTelemetryAlerts.memoryThresholdSettingID,
                 SystemTelemetryAlerts.tempThresholdSettingID,
                 SystemTelemetryAlerts.batteryTempThresholdSettingID,
                 SystemTelemetryAlerts.diskLowGBSettingID,
                 SystemTelemetryAlerts.excludedDiskVolumesSettingID:
                MachineGlanceModel.shared.syncBackgroundAlerts(topBar: self?.topBar)
            case "browserAgent.watchesEnabled":
                BrowserPageWatchController.shared.syncFromSettings()
            case ClipboardAutoClearPolicy.enabledSettingID,
                 ClipboardAutoClearPolicy.durationSettingID,
                 ClipboardAutoClearPolicy.persistHistorySettingID,
                 ClipboardAutoClearPolicy.ignoredAppsSettingID:
                self?.topBarServices?.syncClipboardAutoClear()
            case NotchDownloadsPolicy.settingID,
                 NotchDownloadsProgressPolicy.customFolderSettingID:
                FloatingShelfController.shared.syncDownloadsWatcher()
            case WallpaperPolicy.enabledSettingID,
                 WallpaperPolicy.folderPathSettingID,
                 WallpaperPolicy.scalingSettingID,
                 WallpaperPolicy.rotationSettingID,
                 WallpaperPolicy.lightImagePathSettingID,
                 WallpaperPolicy.darkImagePathSettingID:
                WallpaperController.shared.sync()
            case NotchWatchPolicy.enabledSettingID:
                NotchWatchController.shared.sync()
            case ConnectedDevicesPolicy.lowBatteryThresholdSettingID:
                ConnectedDevicesSampler.shared.sync(topBar: self?.topBar)
            case QuickPanelPolicy.enabledSettingID:
                QuickPanelController.shared.sync()
            case FloatingShelfPolicy.nearCursorTraySettingID:
                FloatingShelfController.shared.sync()
            case MultiAgentUsageParser.extraCodexHomesSettingID:
                UsageModel.shared.refresh()
            case CameraPreviewController.settingID:
                CameraPreviewController.shared.sync()
            case MaintenanceModels.cleanerReminderEnabledSettingID,
                 MaintenanceModels.cleanerReminderIntervalSettingID:
                MaintenanceController.shared.syncCleanerReminder(topBar: self?.topBar)
            case "lights.airDrop", "lights.screenshot":
                self?.topBarServices?.updateIntakeWatcher()
            case EarbudsSwitchForwarder.presenceID:
                if store.bool(id) {
                    self?.earbudsWatch.poll()
                } else {
                    self?.earbudsNotch.updateStatus(nil)
                }
            case EarbudsSwitchForwarder.modeID:
                EarbudsSwitchForwarder.forward(
                    id: id,
                    value: store.bool(id),
                    presence: nil,
                    mode: ListeningModeController.shared
                )
            case SystemFocusNotchController.settingID:
                SystemFocusNotchController.shared.settingChanged(store.bool(id))
            case "lights.musicWingsHold":
                self?.topBar.musicWingsHoldPolicyChanged()
            case LockScreenCoordinator.enabledID,
                 LockScreenCoordinator.showTrackDetailsID,
                 LockScreenCoordinator.lyricsID,
                 "privacy.lyrics",
                 "privacy.details":
                LockScreenCoordinator.shared.settingsChanged()
            case "pointing.memory.enabled":
                PointingSessionMemoryBridge.setEnabled(store.bool(id))
            default:
                if id.hasPrefix("shortcut.util.") {
                    KeyboardUtilityController.shared.sync()
                    self?.registerShortcuts()
                }
            }
        }
        store.actions = [
            "general.runSetup": { [weak self] in self?.showOnboarding() },
            "about.checkNow": { Task { await UpdateCoordinator.shared.checkNow() } },
            "voice.resetWords": {
                for id in ["voice.approveWords", "voice.denyWords", "voice.openWords"] {
                    store.set(id, SettingsCatalog.option(id)?.defaultValue ?? "")
                }
            },
            "dictation.copyLast": { [weak self] in
                guard let last = self?.topBar.dictationHistory.first?.result, !last.isEmpty else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(last, forType: .string)
            },
            "privacy.openAccessibility": {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
            },
            "music.openExtensions": { ChromeInstaller.showExtensionsPage() },
            "diag.restart": { [weak self] in
                self?.agentServer.stop()
                self?.agentServer.start()
            },
            "dictation.licenses": { [weak self] in self?.showThirdPartyLicenses() },
        ]
    }

    private func syncMenuBarUpdateBadge() {
        guard let button = statusItem.button else { return }
        if case .available = UpdateCoordinator.shared.badgeState {
            if menuBarBadgeHost == nil {
                let host = NSHostingView(rootView: MenuBarUpdateBadge())
                host.translatesAutoresizingMaskIntoConstraints = false
                button.addSubview(host)
                NSLayoutConstraint.activate([
                    host.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: -4),
                    host.centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: 4),
                ])
                menuBarBadgeHost = host
            }
            menuBarBadgeHost?.isHidden = false
            MarkButtonVoice.menuShown = true
        } else {
            menuBarBadgeHost?.isHidden = true
            MarkButtonVoice.menuShown = false
        }
    }

    /// Points at Approve and says the same line as Play Demo. A missing button shows "Not found".
    private func showLiveApproval() {
        let found = notch.approveButtonPoint != nil
        let step = PlayDemoScript.liveApproval(approveButtonFound: found)
        if let point = notch.approveButtonPoint {
            buddy.point(to: point, label: step.bolt)
        } else {
            buddy.showCaption(step.bolt)
        }
        voice?.say(step.spoken)
    }

    private func playAgentChime(_ cue: AgentChimePolicy.Cue?) {
        switch cue {
        case .start: ZeusSound.play(.start)
        case .done: ZeusSound.play(.done)
        case .approval: ZeusSound.play(.approval)
        case .answer: ZeusSound.play(.answer)
        case nil: break
        }
    }

    /// Sounds on new approvals and finished agents, and keeps windows out of screen shares when asked.
    private func feedExtras() {
        let extras = ExtraPreferences.shared
        let approval = notch.model.approval != nil
        let now = Date()
        playAgentChime(chimePolicy.approval(visible: approval, at: now))
        if approval != lastApprovalSeen {
            if approval, demo?.isPlaying != true {
                showLiveApproval()
                approvalBoltShown = true
            } else if !approval, approvalBoltShown {
                approvalBoltShown = false
                buddy.idle()
            }
            lastApprovalSeen = approval
            registerShortcuts()
        }
        let startEnabled = SettingsStore.shared.bool("sound.agentStart")
        for session in notch.model.sessions {
            playAgentChime(chimePolicy.session(session.id, status: session.status, at: now, startEnabled: startEnabled))
        }
        chimePolicy.forget(keeping: Set(notch.model.sessions.map(\.id)))
        let working = notch.model.sessions.filter { $0.status == .working }.count
        let failed = notch.model.sessions.filter { $0.status == .failed }.count
        if failed > lastFailed, SettingsStore.shared.bool("sound.failure") { ZeusSound.play(.failure) }
        lastFailed = failed
        // The loop also ends when Sound feedback is turned off or Meeting mode begins, not only when the agents stop.
        let loopWanted = working > 0 && SettingsStore.shared.bool("sound.runningLoop") && extras.soundsOn && !MeetingState.active
        if loopWanted { ZeusSound.startRunningLoop() } else { ZeusSound.stopRunningLoop() }
        WelcomeBackCoordinator.shared.poll(notch: notch)
        let options = SettingsStore.shared
        agentsAwake.set(options.bool("general.keepAwake") && working > 0)
        feedTicks += 1
        if now.timeIntervalSince(lastMeetingCheck) >= 2 {
            lastMeetingCheck = now
            let ownMic = topBar.isDictating
                || AvatarStatus.shared.current == .listening
                || WakeWordController.shared.listening
                || ScribeController.shared.isRecording
                || OpenAILiveController.shared.isRunning
                || GeminiLiveController.shared.isRunning
                || ((PolyglotController.shared.isListening || PolyglotController.shared.isStarting)
                    && PolyglotController.shared.activeSource != .system)
            MeetingState.refresh(ownMicInUse: ownMic)
            SystemFocusNotchController.shared.refreshDetailsHidden()
            if options.bool(EarbudsSwitchForwarder.presenceID) {
                earbudsWatch.poll()
            } else if topBar.earbudsStatus != nil {
                earbudsNotch.updateStatus(nil)
            }
            let agents = Dictionary(grouping: notch.model.sessions, by: \.agent).map { "\($0.key) · \($0.value.count)" }.sorted()
            let nextAgents: (Bool, String) = agents.isEmpty ? (false, "None yet") : (true, agents.joined(separator: ", "))
            let currentAgents = options.statusOverrides["diag.agents"]
            if currentAgents?.0 != nextAgents.0 || currentAgents?.1 != nextAgents.1 {
                options.statusOverrides["diag.agents"] = nextAgents
            }
        }
        let show = SettingsStore.shared.bool(ZeusScreenSharePolicy.showInSharingKey)
        let policyHidden = !ZeusScreenSharePolicy.zeusSurfacesVisible(
            showInScreenSharing: show,
            meetingActive: MeetingState.active,
            teleprompterSessionHidden: teleprompterPrivate
        )
        if policyHidden != lastHidden {
            lastHidden = policyHidden
            ZeusWindowSharing.refreshFromAppState(teleprompterSessionHidden: teleprompterPrivate)
        }
    }

    /// Puts the Carbon registration that takes Control-Option-Space in step with the chord the clash rule allows right now, and
    /// stores that chord and the second talk key for the key path. A refused registration is asked again here, at the sync
    /// points, and not on every key.
    @discardableResult
    private func syncTalkChord() -> Shortcut? {
        let chord = TalkChordRouting.current(heard: hotkey.keyProvider(), shared: hotkey.sharedProvider()).chord
        TalkChordHotkey.shared.sync(chord, listening: KeyListenAccess.granted)
        let second = SecondTalkRouting.current().key
        let changed = cachedTalkChord != chord || cachedSecondTalkKey != second
        cachedTalkChord = chord
        cachedSecondTalkKey = second
        SecondTalkRouting.lastSynced = second
        // The monitor reads the stored values on events and ticks only, so one tick tells it of a change at once: the second key
        // turned off in the middle of a hands-free turn ends that turn now, not at the next key.
        if changed { hotkey.configChanged() }
        return chord
    }

    private func registerShortcuts() {
        let extras = ExtraPreferences.shared
        HotKeyCenter.shared.set(raw: [
            (extras.openNotch, { [weak self] in
                // The agent picker: the agent list with a highlighted row (arrows, Return, Esc).
                self?.notch.togglePicker()
            }),
            (extras.quickTodo, { [weak self] in self?.openQuickTodo() }),
        ].compactMap { preset, action in preset.keyCode.map { ($0, preset.modifiers, action) } }
            + answerKeys()
            + utilityHotkeys()
            + PrompterHub.shared.hotkeys())
    }

    private func utilityHotkeys() -> [(UInt32, UInt32, () -> Void)] {
        let store = SettingsStore.shared
        var out: [(UInt32, UInt32, () -> Void)] = []
        for action in UtilityShortcutRegistry.ActionID.allCases {
            guard let binding = UtilityShortcutRegistry.parseBinding(store.string(action.settingID)),
                  !binding.requiresTakeover else { continue }
            var carbonMods: UInt32 = 0
            if (binding.modMask & UtilityShortcutRegistry.modShift) != 0 { carbonMods |= UInt32(shiftKey) }
            if (binding.modMask & UtilityShortcutRegistry.modControl) != 0 { carbonMods |= UInt32(controlKey) }
            if (binding.modMask & UtilityShortcutRegistry.modOption) != 0 { carbonMods |= UInt32(optionKey) }
            if (binding.modMask & UtilityShortcutRegistry.modCommand) != 0 { carbonMods |= UInt32(cmdKey) }
            out.append((binding.keyCode, carbonMods, { [weak self] in
                self?.runUtilityShortcutAction(action)
            }))
        }
        return out
    }

    private func runUtilityShortcutAction(_ action: UtilityShortcutRegistry.ActionID) {
        switch action {
        case .commandBar:
            CommandBarController.shared.toggle(topBar: topBar)
        case .quickPanel:
            if SettingsStore.shared.bool(QuickPanelPolicy.enabledSettingID) {
                QuickPanelController.shared.toggle(topBar: topBar)
            }
        case .appSwitcher:
            if SettingsStore.shared.bool(WindowUtilitiesPolicy.appSwitcherSettingID) {
                AppWindowSwitcherController.shared.toggle()
            }
        case .outputSwitch:
            let devices = OutputDevices.all()
            if devices.count > 1, let cur = devices.firstIndex(where: \.isDefault) {
                let next = devices[(cur + 1) % devices.count]
                OutputDevices.setDefault(next.id)
                topBar.show(.hint("Output: \(next.name)"))
            }
        case .micMute:
            SoundDeskModel.shared.toggleMicrophoneMute()
        case .pastePlain:
            ScreenUtilitiesController.pasteWithoutFormatting(topBar: topBar)
        case .clipboardHistory:
            topBar.selectedTab = .clipboard
            notch.show(.panel)
        case .floatingShelf:
            FloatingShelfController.shared.toggle(topBar: topBar)
        case .finderNewFile:
            if SettingsStore.shared.bool(FinderNewFilePolicy.settingID) {
                FinderUtilityController.shared.openNewFilePicker(topBar: topBar)
            }
        case .cleaningMode:
            QuickUtilitiesController.shared.startCleaningLock()
        case .fillWindow:
            _ = MenuBarSnapWindow.fillWithoutSpace()
        case .snapLeftHalf:
            _ = MenuBarSnapWindow.snap(zone: .leftHalf)
        case .snapRightHalf:
            _ = MenuBarSnapWindow.snap(zone: .rightHalf)
        case .snapTopHalf:
            _ = MenuBarSnapWindow.snap(zone: .topHalf)
        case .snapBottomHalf:
            _ = MenuBarSnapWindow.snap(zone: .bottomHalf)
        case .snapCenter:
            _ = MenuBarSnapWindow.snap(zone: .center)
        case .snapTopLeft:
            _ = MenuBarSnapWindow.snap(zone: .topLeft)
        case .snapTopRight:
            _ = MenuBarSnapWindow.snap(zone: .topRight)
        case .snapBottomLeft:
            _ = MenuBarSnapWindow.snap(zone: .bottomLeft)
        case .snapBottomRight:
            _ = MenuBarSnapWindow.snap(zone: .bottomRight)
        case .snapLeftThird:
            _ = MenuBarSnapWindow.snap(zone: .leftThird)
        case .snapCenterThird:
            _ = MenuBarSnapWindow.snap(zone: .centerThird)
        case .snapRightThird:
            _ = MenuBarSnapWindow.snap(zone: .rightThird)
        case .moveNextDisplay:
            _ = MenuBarSnapWindow.moveToDisplay(delta: 1)
        case .movePrevDisplay:
            _ = MenuBarSnapWindow.moveToDisplay(delta: -1)
        case .restoreWindow:
            _ = MenuBarSnapWindow.restorePreviousFrame()
        case .scratchpad:
            QuickUtilitiesController.shared.toggleScratchpad(topBar: topBar)
        case .radialMenu:
            QuickUtilitiesController.shared.toggleRadialMenu(topBar: topBar)
        case .snippetPicker:
            CommandBarController.shared.openSnippets(topBar: topBar)
        case .captureSelector:
            CaptureEditorController.shared.toggleSelector(topBar: topBar)
        case .screenOCR:
            ScreenUtilitiesController.shared.startRegionOCR(topBar: topBar)
        case .qrScan:
            ScreenUtilitiesController.shared.startQRScan(topBar: topBar)
        case .colorPicker:
            ScreenUtilitiesController.shared.pickColor(topBar: topBar)
        case .cameraPreview:
            CameraPreviewController.shared.toggle()
        }
    }

    /// Control Option Y, N, O answer a waiting request; registered only while one waits.
    private func answerKeys() -> [(UInt32, UInt32, () -> Void)] {
        guard SettingsStore.shared.bool("shortcut.answerKeys"), notch.model.approval != nil else { return [] }
        let mods = UInt32(controlKey | optionKey)
        func answer(_ verdict: HookDecision.Verdict) -> () -> Void {
            { [weak self] in self?.notch.model.approval?.resolve(verdict) }
        }
        return [(UInt32(kVK_ANSI_Y), mods, answer(.allow)), (UInt32(kVK_ANSI_N), mods, answer(.deny)), (UInt32(kVK_ANSI_O), mods, answer(.ask))]
    }

    private func openQuickTodo() {
        notch.topBar?.selectedTab = .todo
        notch.show(.panel)
        TodoController.shared.requestFocus()
    }

    /// Show-me drawing, drive mode and walkthroughs share the notch, the spark and the voice.
    private func startMacControl() {
        DriveController.shared.notch = notch
        DriveController.shared.say = { [weak self] text in self?.voice.say(text) }
        DriveController.shared.showSpark = { [weak self] text in self?.buddy.showCaption(text) }
        DriveController.shared.hideSpark = { [weak self] in self?.buddy.hideCaption() }
        BrowserAgentRunner.shared.notch = notch
        BrowserAgentRunner.shared.chrome = voice?.chrome
        BrowserAgentRunner.shared.say = { [weak self] text in self?.voice.browserSaid(text) }
        BrowserAgentRunner.shared.showSpark = { [weak self] text in self?.buddy.showCaption(text) }
        BrowserAgentRunner.shared.hideSpark = { [weak self] in self?.buddy.hideCaption() }
        BrowserPageWatchController.shared.notch = notch
        BrowserPageWatchController.shared.syncFromSettings()
        CodeActions.shared.notch = notch
        CodeActions.shared.say = { [weak self] text in self?.voice.say(text) }
        ResearchRunner.shared.notch = notch
        ResearchRunner.shared.say = { [weak self] text in self?.voice.say(text) }
        ResearchRunner.shared.showSources = { [weak self] plan, speak in self?.voice.showResearch(plan, speak: speak) }
        ResearchRunner.shared.showReportSaved = { [weak self] plan, line, speak in self?.voice.showReportSaved(plan, line: line, speak: speak) }
        ResearchRunner.shared.showReportMiss = { [weak self] plan, line, speak in self?.voice.showReportMiss(plan, line: line, speak: speak) }
        ResearchRunner.shared.showResearchAsk = { [weak self] plan, line, speak in self?.voice.showResearchAsk(plan, line: line, speak: speak) }
        ResearchRunner.shared.showAnswerFail = { [weak self] plan, line, speak in self?.voice.showResearchFailure(plan, line: line, speak: speak) }
        ResearchRunner.shared.showClaudeTool = { [weak self] plan, line, speak in self?.voice.showResearchClaudeTool(plan, line: line, speak: speak) }
        earbudsNotch.topBar = topBar
        earbudsNotch.say = { [weak self] text in self?.voice.say(text) }
        earbudsNotch.hideDetails = { MeetingState.hideDetails }
        earbudsWatch.present = { [weak self] facts, id, speak in
            self?.earbudsNotch.present(facts, id: id, speak: speak)
        }
        earbudsWatch.presentLevels = { [weak self] facts, id in
            self?.earbudsNotch.present(facts, id: id, speak: false, kind: .levels)
        }
        earbudsWatch.onStatus = { [weak self] facts in
            self?.earbudsNotch.updateStatus(facts)
        }
        WalkthroughController.shared.buddy = buddy
        WalkthroughController.shared.say = { [weak self] text in self?.voice.walkthroughSaid(text) }
        AnnotationController.shared.onMark = { [weak self] prompt, shots in
            guard let self else { return }
            Task { @MainActor in _ = await self.voice?.annotationTurn(prompt, screenshots: shots) }
        }
        AnnotationController.shared.start()
    }

    /// Feeds the avatar the ambient states it can't hear about directly.
    private func startAvatarFeed() {
        scheduleAvatarFeed(after: 0.25)
    }

    /// One feed tick, then the next one: 4 Hz while something is live (voice, approval,
    /// prompter), 1 Hz when ZEUS is idle, so an idle Mac wakes it a quarter as often.
    private func scheduleAvatarFeed(after interval: TimeInterval) {
        avatarFeedTimer?.invalidate()
        let feed = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                defer { self.scheduleAvatarFeed(after: self.feedIsLive ? 0.25 : 1) }
                let avatar = AvatarStatus.shared
                avatar.set(\.speaking, self.voice?.isSpeaking ?? false)
                avatar.set(\.needsApproval, self.notch.model.approval != nil)
                avatar.set(\.agentWorking, self.notch.model.sessions.contains { $0.status == .working })
                let phase = self.topBar.roll.phase
                avatar.set(\.prompting, phase == .countdown || phase == .rolling || phase == .paused)
                self.feedExtras()
                // Assign only on change: an equal write still wakes every observing view.
                let pointingHeld = self.pointing?.state == .listening || self.pointing?.state == .drawing
                let pointingListening = self.pointing?.explanation.microphone.state == .listening
                if let pointingController = self.pointing?.explanation {
                    let reduced = Motion.reduced
                    if pointingController.reduceMotion != reduced { pointingController.reduceMotion = reduced }
                }
                let listening = (self.voice?.isListening ?? false) || pointingListening
                if self.topBar.micListening != listening { self.topBar.micListening = listening }
                let level = Double(self.buddy.model.audioLevel ?? 0)
                if self.topBar.micLevel != level { self.topBar.micLevel = level }
                let held = WakeWordController.shared.talkKeyHeld || pointingHeld
                if self.topBar.talkHeld != held { self.topBar.talkHeld = held }
            }
        }
        feed.tolerance = interval * 0.4
        avatarFeedTimer = feed
    }

    private var feedIsLive: Bool {
        (voice?.isSpeaking ?? false) || (voice?.isListening ?? false) || WakeWordController.shared.talkKeyHeld
            || pointing?.state == .listening || pointing?.state == .drawing
            || (pointing?.explanation.isBusy ?? false)
            || topBar.isDictating || notch.model.approval != nil
            || [.countdown, .rolling, .paused].contains(topBar.roll.phase)
    }
}
