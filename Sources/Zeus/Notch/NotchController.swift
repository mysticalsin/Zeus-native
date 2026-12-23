import AppKit
import SwiftUI
import ZeusCore

/// Owns the notch window. It sits over the menu bar at the top centre of the notched screen
/// (or the main screen as a pill on Macs without a notch) and is click-through while closed.
@MainActor
final class NotchController {
    /// The General menu speaks where the notch shows. It does not move the notch.
    static var speakNotch: () -> Void = {}
    /// The notch behavior row speaks how it opens. It does not open the notch.
    static var speakOpen: () -> Void = {}
    let model = NotchModel()
    /// Set before `start()` to get the full top bar (pages, wings, shelf drop).
    var topBar: TopBarModel?
    /// One borderless window per display that shows the notch (Settings > General).
    private var panels: [(display: DisplayDescriptor, screen: NSScreen, panel: NotchPanel)] = []
    private var window: NSPanel? { panels.first { $0.screen == screen }?.panel ?? panels.first?.panel }
    /// For `zeus debug screenshot --window notch`.
    var debugWindow: NSWindow? { window }
    /// The display the pointer and the open panel work on.
    private(set) var screen: NSScreen?
    /// The drawn notch: what a display without a hardware notch draws, and whether it is being calibrated.
    var drawnNotch = DrawnNotchModel.shared
    /// The closed shape on the active display, worked out on use so a Settings change reaches every zone at once.
    var footprint: NotchFootprint {
        screen.map { drawnNotch.footprint(for: Self.facts(of: $0)) } ?? .pill
    }
    /// The frame every zone centres on: the screen's, moved sideways when a drawn shape is placed off centre. The
    /// real frame stays for picking a display and placing the window.
    private func anchorFrame(_ screen: NSScreen) -> CGRect {
        NotchAnchor.frame(screenFrame: screen.frame, footprint: footprint)
    }
    /// How far the closed bar and the peek card sit below the screen top on the active display
    /// (Settings > Appearance > Top bar position); 0 while the panel is open.
    private var topOffset: CGFloat {
        CGFloat(TopBarPosition.applied(resolved: TopBarPositionModel.shared.offset, panelOpen: model.presentation == .panel))
    }
    private(set) var displays: [DisplayDescriptor] = []
    private var stallTimer: Timer?
    /// Tests and previews replace the clock.
    var now: () -> Date = { Date() }
    /// Sessions a stop-all has halted. Later hook events do not bring them back.
    private(set) var halted: Set<String> = []
    /// Writes one interrupt byte to a hooked run's terminal. Tests replace it.
    var interruptHookedRun: (String) -> Void = { _ = AgentTerminals.shared.interrupt($0) }
    /// The choice card that is up, so a select in the peer app can clear that card and no other.
    private var openChoice: OpenChoice?

    private struct OpenChoice {
        var id: String
        var session: String
        var tool: String
    }
    /// Where the pointer is; tests replace it.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    /// Tests give the frame the zones centre on, so no window or display is needed. Release builds have no override.
    #if DEBUG
    var frameOverride: CGRect?
    #else
    private let frameOverride: CGRect? = nil
    #endif
    private var activeFrame: CGRect? { frameOverride ?? screen.map(anchorFrame) }
    /// What the window was last told: true is click-through. Read by tests.
    private(set) var clickThrough = true
    /// One sleep to the next alert deadline; nil whenever nothing will expire on its own.
    private var alertWake: Task<Void, Never>?
    /// Alerts waiting out their ten minute snooze, by alert id.
    private var snoozeTasks: [String: Task<Void, Never>] = [:]
    /// Accept or dismiss already recorded for a notification id. A later action cannot reopen it.
    private var notificationSettled: [String: NotificationDecision.Kind] = [:]
    private var notificationSettledOrder: [String] = []
    private static let maxSettledNotifications = 500
    /// What happens when the notification line is clicked.
    var openNotificationLine: (NotchModel.NotificationLine) -> Void = { _ in }
    /// The Live strip's text field was clicked: the panel may take the keyboard until the pointer leaves the strip.
    private var liveFieldWantsKeyboard = false

    func makeKeyForLiveField() {
        liveFieldWantsKeyboard = true
        window?.makeKey()
    }

    /// How far down from the top of the screen the open notch panel reaches, for surfaces that must sit below it. Zero while
    /// the notch is closed.
    var openPanelDepth: CGFloat {
        // The window is a 470 pt canvas that spans past the panel; what hangs under the notch is the open shape alone.
        guard let height = (screen ?? NSScreen.main)?.frame.height else { return 0 }
        return openPanelDepth(screenHeight: height)
    }

    /// The depth for a display of the given height (the real display, or a test's).
    func openPanelDepth(screenHeight: CGFloat) -> CGFloat {
        // The window is a 470 pt canvas that spans past the panel; what hangs under the notch is the open shape alone.
        guard model.presentation != .closed else { return 0 }
        if model.presentation == .peek { return NotchView.peekSize(model: model, footprint: footprint).height }
        return openPanelSize(screenHeight: screenHeight).height
    }

    /// The size of the open panel on a display. One place, so the hover zone and the surfaces
    /// that sit under it agree.
    private func openPanelSize(screenHeight: CGFloat) -> CGSize {
        let barHeight = max(footprint.layoutSize.height, 30)
        if topBar != nil {
            return NotchView.topBarPanelSize(barHeight: barHeight, hasApproval: model.approval != nil,
                                             extra: model.approval?.extraHeight(barHeight: barHeight) ?? 0,
                                             home: topBar?.selectedTab == .home,
                                             homeStrip: topBar?.homeExtraHeight ?? 0,
                                             footprint: footprint, screenHeight: screenHeight)
        }
        let rows = CGFloat(max(model.sessions.count, 1))
        return CGSize(width: 560, height: barHeight + 34 + rows * 62 + (model.approval != nil ? 110 : 0))
    }

    func liveStripHoverChanged(_ hovering: Bool) {
        if !hovering { liveFieldWantsKeyboard = false }
    }

    /// A click on a wing of the closed notch: starts Zeus Live. Nil leaves the click to the other handlers.
    /// Returns whether it took the click (false while the setting is off, so the click opens the notch as before).
    var onLiveWingClick: (@MainActor () -> Bool)?

    private var hoverMonitor: Any?
    private var localHoverMonitor: Any?
    private var dragMonitors: [Any] = []
    private var systemObservers: [(NotificationCenter, NSObjectProtocol)] = []
    private var trackingAnyMenu = false
    private var menuDismissGraceUntil: Date = .distantPast
    private var lastUnlockCueAt: Date = .distantPast
    private var lidMonitor: LidMonitor?
    private var started = false
    private var dragChangeCount = 0
    private var hoverTask: Task<Void, Never>?
    private var stallPeekTask: Task<Void, Never>?
    /// An agent card asked to peek while a dwell was running or the panel was open.
    private var deferredAgentPeek = false
    /// A peek fold asked to close the island while a dwell was running.
    private var deferredFold = false
    private var deferredFoldClearsCompletion = false
    /// Alerts kept off the stack so `isEmpty` does not flip during the expand.
    private var heldAlerts: [AlertItem] = []
    private var hoverArmed: Bool { hoverTask != nil || model.hoverExpandArmed }
    private var hasAttachedPopover: Bool {
        panels.contains { $0.panel.childWindows?.contains(where: \.isVisible) == true }
    }
    /// Injectable for non-capturing app tests. Pinning applies only to the Polyglot page.
    var isPolyglotPinned: () -> Bool = { PolyglotController.shared.isPinned }
    /// The pin rules live in ZeusCore; this only reports the current facts.
    private func pinContext() -> PolyglotPinContext {
        PolyglotPinContext(isPolyglotTabSelected: topBar?.selectedTab == .polyglot, isPinned: isPolyglotPinned(),
                           autoHideEnabled: SettingsStore.shared.bool("notch.autoHide"))
    }

    init() {
        // Every card mutation (completion, failure, recap, edit, answered approval) refreshes the window at once.
        model.onCardChange = { [weak self] in self?.refreshClickThrough() }
    }

    func start() {
        guard !started else { return }
        started = true
        NotchControllerBridge.controller = self
        build()
        observeMenus()
        hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }
        // Over our own window the global monitor goes quiet, so the open panel (and a peek)
        // would never see the pointer leave or arrive. A local monitor covers that half.
        localHoverMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated { self?.mouseMoved() }
            return event
        }
        // Dragging files up to the notch opens the Shelf, like dropping onto a tray.
        dragMonitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dragChangeCount = NSPasteboard(name: .drag).changeCount
                // A click that opens the notch is not also a click outside it.
                if self?.openOnClick() == true { return }
                self?.clickedOutside()
            }
        } as Any)
        // Click mode: the global monitor misses clicks while a Zeus window is frontmost.
        dragMonitors.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                if self?.openOnClick() == true { return }
                self?.localClickedOutside(event)
            }
            return event
        } as Any)
        dragMonitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDragged() }
        } as Any)
        systemObservers.append((NotificationCenter.default, NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDisplays(force: true) }
        }))
        // Lock, unlock, wake and Space changes can leave the windows behind or on the wrong display.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            let triggersWelcome = (name == NSWorkspace.didWakeNotification || name == NSWorkspace.screensDidWakeNotification)
            systemObservers.append((workspace, workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshDisplays(force: false)
                    if triggersWelcome, FacePresenceController.systemSessionState() == .unlocked {
                        self?.presentCanopyUnlockAnimation(title: "Welcome back")
                    }
                }
            }))
        }
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsUnlocked", "com.apple.screenIsLocked"] {
            let isUnlock = (name == "com.apple.screenIsUnlocked")
            systemObservers.append((distributed, distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshDisplays(force: false)
                    if isUnlock { self?.presentCanopyUnlockAnimation(title: "Unlocked") }
                }
            }))
        }
        if !TopBarStyle.isSnapshot, LidMonitor.readClamshell() != nil {
            let lid = LidMonitor()
            lid.onChange = { [weak self] closed in
                guard !closed else { return }
                MainActor.assumeIsolated {
                    self?.refreshDisplays(force: false)
                    if FacePresenceController.systemSessionState() == .unlocked {
                        self?.presentCanopyUnlockAnimation(title: "Welcome back")
                    }
                }
            }
            lid.start(pollTimer: false)
            lidMonitor = lid
        }
        // Stalled agents: a quiet check every 20 seconds, nothing while no session works.
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkStalls() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        stallTimer = timer
    }

    /// Plays the Canopy unlock/wake confirmation animation in the closed notch after verified macOS unlock.
    /// Debounced so lid open, wake, and screenIsUnlocked only trigger once; yields to Face presence when scanning.
    func presentCanopyUnlockAnimation(title: String) {
        guard !TopBarStyle.isSnapshot, let topBar, topBar.cuesEnabled else { return }
        let current = now()
        guard current.timeIntervalSince(lastUnlockCueAt) >= 4.0 else { return }
        lastUnlockCueAt = current
        // If Face presence is on and actively checking/watching, its own faceScan -> faceConfirmed flow drives the notch.
        let face = FacePresenceController.shared
        if face.machine.switchOn && face.machine.wantsCamera {
            return
        }
        topBar.flash(.faceConfirmed)
        topBar.show(.macUnlocked(title: title))
    }

    private func observeMenus() {
        let center = NotificationCenter.default
        systemObservers.append((center, center.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.trackingAnyMenu = true
                self.closeTask?.cancel()
                self.closeTask = nil
            }
        }))
        systemObservers.append((center, center.addObserver(
            forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.trackingAnyMenu = false
                self.menuDismissGraceUntil = Date().addingTimeInterval(0.6)
            }
        }))
    }

    func stop() {
        started = false
        hoverTask?.cancel(); hoverTask = nil
        closeTask?.cancel(); closeTask = nil
        alertWake?.cancel(); alertWake = nil
        for task in snoozeTasks.values { task.cancel() }
        snoozeTasks.removeAll()
        stallTimer?.invalidate(); stallTimer = nil
        panelWatch?.invalidate(); panelWatch = nil
        if let hoverMonitor { NSEvent.removeMonitor(hoverMonitor) }
        if let localHoverMonitor { NSEvent.removeMonitor(localHoverMonitor) }
        hoverMonitor = nil; localHoverMonitor = nil
        dragEnded()
        for monitor in dragMonitors { NSEvent.removeMonitor(monitor) }
        dragMonitors.removeAll()
        for (center, token) in systemObservers { center.removeObserver(token) }
        systemObservers.removeAll()
        lidMonitor?.stop()
        lidMonitor = nil
        for entry in panels { entry.panel.orderOut(nil); entry.panel.close() }
        panels.removeAll()
    }

    /// QA screencapture: `.none` excludes the notch from local capture; briefly use `.readOnly` instead.
    func boostCaptureVisibility(for seconds: TimeInterval) {
        for entry in panels {
            entry.panel.sharingType = .readOnly
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self else { return }
            let visible = ZeusWindowSharing.policy(
                showInScreenSharing: SettingsStore.shared.bool(ZeusScreenSharePolicy.showInSharingKey),
                meetingActive: MeetingState.active,
                teleprompterSessionHidden: false
            )
            self.applyScreenSharePolicy(visibleInShare: visible)
        }
    }

    /// N1: applies the shared screen-share policy to every notch panel.
    func applyScreenSharePolicy(visibleInShare: Bool) {
        hiddenFromCapture = !visibleInShare
        for entry in panels {
            ZeusWindowSharing.apply(to: entry.panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }

    /// Keeps the notch out of screen shares during meetings (via `applyScreenSharePolicy`).
    func setHiddenFromCapture(_ hidden: Bool) {
        applyScreenSharePolicy(visibleInShare: !hidden)
    }
    private var hiddenFromCapture = false

    // MARK: Presentation

    func show(_ presentation: NotchModel.Presentation) {
        // A Claude card must not turn a dwell, or an open panel, into a peek. The card is still on the model.
        if presentation == .peek, NotchHoverNotify.deferAgentPeek(surface: .init(model.presentation), hoverArmed: hoverArmed) {
            deferredAgentPeek = true
            deferredFold = false
            deferredFoldClearsCompletion = false
            return
        }
        let opening = presentation == .panel && model.presentation != .panel
        if opening { model.openedAt = Date() }
        if presentation == .panel {
            if deferredFoldClearsCompletion { model.completion = nil }
            deferredFold = false
            deferredFoldClearsCompletion = false
            deferredAgentPeek = false
            hoverTask?.cancel()
            hoverTask = nil
            model.hoverExpandArmed = false
        }
        // NotchView animates width and height on their own springs (Glance's height leads on open).
        model.heightPresentation = presentation
        model.presentation = presentation
        if presentation != .panel {
            model.picker = nil
            if topBar?.tabEditing == true { topBar?.endTabEditing() }
            if topBar?.homeCustomizing == true { topBar?.endHomeCustomize() }
            for entry in panels where entry.panel.isKeyWindow {
                entry.panel.orderOut(nil)
                entry.panel.orderFrontRegardless()
            }
        }
        if presentation != .peek {
            stallPeekTask?.cancel()
            stallPeekTask = nil
            model.recap = nil
            if model.selectionEdit != nil { HandsHUD.shared.dismiss() }
        }
        setIgnoresMouse(ignoresMouse(for: presentation))
        // The capsule shows only on the closed notch: while a peek or the panel covers it, alert timers pause.
        model.alerts.setSuspended(presentation != .closed, now: now())
        alertsChanged()
        if opening { NotchHaptics.open() }
        updatePanelWatch()
        onPresentationChange(presentation)
        // Next turn, after this surface change has its own spring. Same-turn insert restarted the size animation.
        if presentation == .closed {
            Task { @MainActor [weak self] in self?.flushHeldAlertsIfResting() }
        }
    }

    /// The peek's timer. While a dwell is running this waits, so the island is not closed and then opened.
    /// Explicit `show(.closed)` is unchanged.
    @discardableResult
    func foldPeek(clearCompletion: Bool = false) -> Bool {
        guard model.presentation == .peek else { return false }
        if NotchHoverNotify.deferPeekFold(surface: .peek, hoverArmed: hoverArmed) {
            deferredFold = true
            if clearCompletion { deferredFoldClearsCompletion = true }
            return false
        }
        let clear = clearCompletion || deferredFoldClearsCompletion
        deferredFold = false
        deferredFoldClearsCompletion = false
        if clear { model.completion = nil }
        show(.closed)
        return true
    }

    /// The dwell ended or was cancelled. A panel open clears the same flags itself and does not replay a card.
    private func disarmHover() {
        guard hoverArmed || deferredFold || deferredAgentPeek || !heldAlerts.isEmpty else { return }
        hoverTask?.cancel()
        hoverTask = nil
        if model.hoverExpandArmed { model.hoverExpandArmed = false }
        let fold = deferredFold
        let clear = deferredFoldClearsCompletion
        let peek = deferredAgentPeek
        deferredFold = false
        deferredFoldClearsCompletion = false
        deferredAgentPeek = false
        if peek, model.presentation == .closed {
            show(.peek)
            return
        }
        if fold, model.presentation == .peek {
            if clear { model.completion = nil }
            show(.closed)
            return
        }
        flushHeldAlertsIfResting()
    }

    /// While the panel is open the pointer is also checked five times a second; a peek re-reads its click-through. Global mouse monitors go quiet
    /// when macOS withholds input access from Zeus, and the panel then never saw the pointer leave. The check is
    /// the same `mouseMoved()` the monitors call, so it closes with the owner's delay and respects a pin.
    private var panelWatch: Timer?
    private func updatePanelWatch() {
        let needsWatch = model.presentation == .panel
            || model.presentation == .peek
            || !clickThrough
            || topBar?.isDraggingFiles == true
        guard needsWatch else {
            panelWatch?.invalidate()
            panelWatch = nil
            return
        }
        guard panelWatch == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.topBar?.isDraggingFiles == true, (NSEvent.pressedMouseButtons & 1) == 0 {
                    self.dragEnded()
                }
                switch self.model.presentation {
                case .peek:
                    self.refreshClickThrough()
                case .closed:
                    self.setIgnoresMouse(self.ignoresMouseWhileClosed())
                case .panel:
                    self.mouseMoved()
                }
            }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        panelWatch = timer
    }

    /// Told every time the notch changes shape (the buddy hides over the open panel).
    var onPresentationChange: (NotchModel.Presentation) -> Void = { _ in }

    func startSession(id: String, agent: String, project: String, task: String) {
        halted.remove(id)
        var session = NotchModel.Session(id: id, agent: agent, project: project, task: task, status: .working, startedAt: Date())
        session.origin = .started
        if let index = model.sessions.firstIndex(where: { $0.id == id }) {
            model.sessions[index] = session
        } else {
            model.sessions.append(session)
        }
        model.peekSessionID = id
        if model.presentation == .closed { show(.peek) }
    }

    /// Creates or updates a session from a hook event without changing what is shown.
    func upsertSession(id: String, agent: String, project: String, task: String, status: NotchModel.Status,
                       restartClock: Bool = false) {
        guard !halted.contains(id) else { return }
        let moment = now()
        if let index = model.sessions.firstIndex(where: { $0.id == id }) {
            model.sessions[index].task = task
            // Any event from a failed or stalled session means it is moving again.
            model.sessions[index].status = status
            model.sessions[index].lastEventAt = moment
            if status != .failed, status != .stalled { model.sessions[index].reason = nil }
            if restartClock { model.sessions[index].startedAt = moment }
        } else {
            model.sessions.append(.init(id: id, agent: agent, project: project, task: task, status: status, startedAt: moment, lastEventAt: moment))
        }
        if model.failure?.sessionID == id, status != .failed { model.failure = nil }
        model.peekSessionID = id
        model.picker?.resize(model.sessions.count)
    }

    /// Any hook event counts as a sign of life, even one that changes nothing visible.
    func touch(sessionID: String) {
        guard !halted.contains(sessionID) else { return }
        guard let index = model.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        model.sessions[index].lastEventAt = now()
        if model.sessions[index].status == .stalled {
            model.sessions[index].status = .working
            model.sessions[index].reason = nil
        }
    }

    /// The agent's turn ended in an error: red halo, a card with the reason, and a macOS notification
    /// when Settings > Notifications > Errors is on.
    func failSession(id: String, agent: String, project: String, reason: String) {
        guard !halted.contains(id) else { return }
        upsertSession(id: id, agent: agent, project: project, task: reason, status: .failed)
        if let index = model.sessions.firstIndex(where: { $0.id == id }) { model.sessions[index].reason = reason }
        guard SettingsStore.shared.bool("notify.errors") else { return }
        model.failure = NotchModel.Failure(sessionID: id, agent: agent, project: project, reason: reason)
        model.completion = nil
        if model.presentation == .closed { show(.peek) }
        Task { await SystemNotificationService.shared.deliverAgentAlert(.failed(agent: agent, project: project, reason: reason, session: id)) }
    }

    /// Clears the red card and returns the session to idle.
    func dismissFailure() {
        guard let failure = model.failure else { return }
        model.failure = nil
        if let index = model.sessions.firstIndex(where: { $0.id == failure.sessionID }), model.sessions[index].status == .failed {
            model.sessions[index].status = .idle
            model.sessions[index].reason = nil
        }
        if model.presentation == .peek, model.approval == nil, model.completion == nil { show(.closed) }
    }

    /// Marks silent working sessions as stalled (amber) and cues once per stall.
    func checkStalls() {
        let minutes = AgentStall.minutes(fromLabel: SettingsStore.shared.string("notify.stallMinutes"))
        let newly = model.checkStalls(now: now(), threshold: TimeInterval(minutes * 60))
        guard !newly.isEmpty, SettingsStore.shared.bool("notify.errors") else { return }
        for session in newly {
            Task { await SystemNotificationService.shared.deliverAgentAlert(.stalled(agent: session.agent, project: session.project, minutes: minutes, session: session.id)) }
        }
        if model.presentation == .closed, model.approval == nil, let first = newly.first {
            model.peekSessionID = first.id
            show(.peek)
            stallPeekTask?.cancel()
            stallPeekTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                guard let self, self.model.presentation == .peek, self.model.approval == nil, self.model.completion == nil, self.model.failure == nil else { return }
                self.stallPeekTask = nil
                self.foldPeek()
            }
        }
    }

    func removeSession(id: String) {
        halted.remove(id)
        model.sessions.removeAll { $0.id == id }
        model.picker?.resize(model.sessions.count)
        if model.failure?.sessionID == id { model.failure = nil }
        if model.peekSessionID == id { model.peekSessionID = model.sessions.last?.id }
        // With the top bar the panel is useful without agents, so don't snap it shut under the pointer.
        if model.sessions.isEmpty, model.approval == nil, !(topBar != nil && model.presentation == .panel) { show(.closed) }
    }

    func update(sessionID: String, status: NotchModel.Status, task: String? = nil) {
        guard !halted.contains(sessionID) else { return }
        guard let index = model.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        model.sessions[index].status = status
        model.sessions[index].lastEventAt = now()
        if status != .failed, status != .stalled { model.sessions[index].reason = nil }
        if let task { model.sessions[index].task = task }
        model.peekSessionID = sessionID
    }

    func isHalted(_ id: String) -> Bool { halted.contains(id) }

    func clearHalt(_ id: String) { halted.remove(id) }

    /// Halts every active run Zeus started or hooked. Does not answer or hide a pending approval.
    @discardableResult
    func stopAllSupervised() -> [String] {
        let runs = model.sessions.map { SupervisedRun(id: $0.id, origin: $0.origin, status: $0.status) }
        let plan = NotchStopAll.plan(runs, handlers: Set(model.stopHandlers.keys))
        for id in plan.halted {
            halted.insert(id)
            if plan.callHandlers.contains(id) { model.stopHandlers[id]?() }
            if plan.interrupt.contains(id) { interruptHookedRun(id) }
            if let index = model.sessions.firstIndex(where: { $0.id == id }) {
                model.sessions[index].status = .idle
                model.sessions[index].task = NotchStopAll.stoppedTask
                model.sessions[index].reason = nil
            }
        }
        return plan.halted
    }

    /// Shows an approval card and waits for Approve / Deny (click or voice). One card at a time:
    /// a second request waits for the first. On timeout it returns `onTimeout`.
    func requestApproval(agent: String, project: String, tool: String, command: String, risk: HookEvent.Risk,
                         timeout: Duration = .seconds(120),
                         onTimeout: HookDecision.Verdict = .deny,
                         detail: ApprovalDetail? = nil,
                         trust: (session: String, onTrust: @MainActor () -> Void)? = nil,
                         choiceSession: String? = nil,
                         sourceTool: String? = nil,
                         peer: PeerContext? = nil) async -> HookDecision.Verdict {
        // A cancelled caller (`zeus cancel`, Esc) must not spin here: sleep throws at once when cancelled.
        while model.approval != nil, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
        if Task.isCancelled { return .deny }
        @MainActor final class ApprovalCancelHook {
            var cancelled = false
            var onCancel: (@MainActor () -> Void)?
        }
        let cancelHook = ApprovalCancelHook()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let id = UUID().uuidString
                var finished = false
                var pendingTrust: (@MainActor () -> Void)?
                var timeoutTask: Task<Void, Never>?
                var biometricTask: Task<Void, Never>?
                let biometricOn = SettingsStore.shared.bool(BiometricApproval.settingID)
                let commit: @MainActor (HookDecision.Verdict) -> Void = { [weak self] verdict in
                    guard !finished else { return }
                    finished = true
                    cancelHook.onCancel = nil
                    timeoutTask?.cancel()
                    timeoutTask = nil
                    biometricTask?.cancel()
                    biometricTask = nil
                    LocalAuthenticationApproval.cancel()
                    let trustAction = verdict == .allow ? pendingTrust : nil
                    pendingTrust = nil
                    trustAction?()
                    if self?.model.approval?.id == id { self?.model.approval = nil }
                    if self?.openChoice?.id == id { self?.openChoice = nil }
                    continuation.resume(returning: verdict)
                }
                let showLine: @MainActor (String) -> Void = { [weak self] line in
                    guard var card = self?.model.approval, card.id == id, card.biometricLine != line else { return }
                    card.biometricLine = line
                    self?.model.approval = card
                }
                let apply: @MainActor (BiometricApprovalGate.Step) -> Void = { [weak self] step in
                    switch step {
                    case .clearBoth(let verdict):
                        commit(BiometricApprovalBridge.hook(verdict))
                    case .hold(let line):
                        showLine(line)
                    case .prompt(let line):
                        showLine(line)
                        biometricTask?.cancel()
                        biometricTask = Task { @MainActor in
                            let reading = await LocalAuthenticationApproval.evaluate(reason: "Confirm this Zeus approval")
                            guard !Task.isCancelled, !finished, self?.model.approval?.id == id else { return }
                            guard SettingsStore.shared.bool(BiometricApproval.settingID) else { return }
                            let next = BiometricApprovalSession.shared.receive(reading, approvalID: id)
                            switch next {
                            case .clearBoth(let verdict):
                                commit(BiometricApprovalBridge.hook(verdict))
                            case .hold(let line):
                                showLine(line)
                            case .prompt(let line):
                                showLine(line)
                            }
                        }
                    }
                }
                let finish: @MainActor (HookDecision.Verdict) -> Void = { verdict in
                    guard !finished else { return }
                    if verdict != .allow { pendingTrust = nil }
                    let enabled = SettingsStore.shared.bool(BiometricApproval.settingID)
                    let step = BiometricApprovalSession.shared.userChose(
                        BiometricApprovalBridge.core(verdict), approvalID: id, enabled: enabled)
                    apply(step)
                }
                let resolveCard: @MainActor (HookDecision.Verdict) -> Void = { verdict in
                    pendingTrust = nil
                    finish(verdict)
                }
                cancelHook.onCancel = {
                    pendingTrust = nil
                    finish(.deny)
                }
                if cancelHook.cancelled || Task.isCancelled {
                    commit(.deny)
                    return
                }
                let seconds = Double(timeout.components.seconds)
                let note = switch onTimeout {
                case .ask: "then your terminal asks"
                case .allow: biometricOn ? "then it stays denied without Touch ID" : "then it's approved"
                case .deny: "then it's denied"
                }
                var trustChat: (@MainActor () -> Void)?
                if let onTrust = trust?.onTrust {
                    trustChat = { pendingTrust = onTrust; finish(.allow) }
                }
                model.approval = NotchModel.Approval(
                    id: id, agent: agent, project: project, tool: tool, command: command, risk: risk,
                    deadline: Date().addingTimeInterval(seconds), timeoutNote: note, detail: detail,
                    sessionID: trust?.session,
                    trustChat: trustChat,
                    resolve: resolveCard
                )
                openChoice = OpenChoice(id: id, session: choiceSession ?? "", tool: sourceTool ?? tool)
                // The peer app closed its side of this decision (it took the choice there). Clear this card.
                // Hop off the watch thread before resolving, so the reply is not written from that thread.
                peer?.whenPeerCloses { [weak self] in
                    Task { @MainActor in self?.dismissBecausePeerClosed(id) }
                }
                model.completion = nil
                model.recap = nil
                // VoiceOver users hear the request even though the notch never takes focus.
                NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                    .announcement: detail.map { "\(agent) \($0.announcement)" } ?? "\(agent) needs approval: \(command)",
                    .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
                if model.presentation == .closed { show(.peek) }
                setIgnoresMouse(ignoresMouse(for: model.presentation))
                timeoutTask = Task { @MainActor in
                    try? await Task.sleep(for: timeout)
                    guard !Task.isCancelled, !finished else { return }
                    pendingTrust = nil
                    let enabled = SettingsStore.shared.bool(BiometricApproval.settingID)
                    let step = BiometricApprovalSession.shared.deadline(
                        BiometricApprovalBridge.core(onTimeout), approvalID: id, enabled: enabled)
                    apply(step)
                }
            }
        } onCancel: {
            Task { @MainActor in
                cancelHook.cancelled = true
                cancelHook.onCancel?()
            }
        }
    }

    /// A select in the peer app, for this session and tool, clears the open choice. Another session does not.
    func dismissPeerSelection(session: String, tool: String) {
        guard let approval = model.approval, let open = openChoice, open.id == approval.id else { return }
        var card = AgentChoiceDismiss.shown(session: open.session, tool: open.tool)
        guard card.select(on: .peer, session: session, tool: tool) else { return }
        approval.resolve(.ask)
    }

    /// The decision hook went away because the peer app finished the choice on its own.
    private func dismissBecausePeerClosed(_ id: String) {
        guard model.approval?.id == id else { return }
        var card = AgentChoiceDismiss.shown(session: openChoice?.session ?? "", tool: openChoice?.tool ?? "")
        _ = card.select(on: .peer)
        model.approval?.resolve(.ask)
    }

    /// Hover the notch to open the panel; move away to close it. With the top bar the panel
    /// always has something to show, so it opens after a short dwell (no accidental flashes).
    private func mouseMoved() {
        followPointer()
        // A peek takes the mouse over its card only; the rest of the window lets clicks through.
        if model.presentation == .peek { setIgnoresMouse(ignoresMouse(for: .peek)) }
        guard let screen, topBar != nil || !model.sessions.isEmpty || model.approval != nil else { return }
        switch model.presentation {
        case .closed, .peek:
            if PointerZone.shared.overNotchPanel { PointerZone.shared.overNotchPanel = false }
            // Closed, the window takes the mouse over a drawn notch's body, and over a hardware notch
            // or the pill only while the music bar is asking for the pointer.
            if model.presentation == .closed { setIgnoresMouse(ignoresMouseWhileClosed()) }
            // The slim notification line takes the mouse only while the pointer is on it.
            if model.notificationLine != nil, model.presentation == .closed {
                let over = notificationLineRect(screen).contains(NSEvent.mouseLocation)
                setIgnoresMouse(!over && ignoresMouseWhileClosed())
                if !over, model.alerts.isHovered { setAlertHovered(false) }
                // Leaving the capsule used to keep a dwell that then opened the island under the pointer.
                if NotchHoverNotify.cancelArmedHover(pointerOnNotification: over, hoverArmed: hoverArmed) {
                    disarmHover()
                }
                if over { return }
            }
            // On the Live strip the pointer belongs to the strip: no hover dwell opens the panel under it.
            if model.presentation == .closed, let strip = liveStripRect(screen), strip.contains(NSEvent.mouseLocation) {
                setIgnoresMouse(false)
                disarmHover()
                return
            }
            // Click mode: hovering never opens it (openOnClick does).
            guard NotchOpenRules.opensOnHover(Self.openTrigger) else { disarmHover(); return }
            // Calibrating the drawn notch: the pointer never opens it, so the shape can be judged in place.
            guard !drawnNotch.isCalibrating else { disarmHover(); return }
            guard inHotZone(screen) else { disarmHover(); return }
            guard topBar != nil else { show(.panel); return }
            guard hoverTask == nil else { return }
            model.hoverExpandArmed = true
            hoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(Self.openDelayMilliseconds))
                guard let self, !Task.isCancelled else { return }
                self.hoverTask = nil
                guard let screen = self.screen else { self.disarmHover(); return }
                let onNote = self.model.notificationLine != nil && self.model.presentation == .closed
                    && self.notificationLineRect(screen).contains(NSEvent.mouseLocation)
                let surface = NotchHoverNotify.Surface(self.model.presentation)
                if NotchHoverNotify.commitHover(inHotZone: self.inHotZone(screen), pointerOnNotification: onNote, surface: surface) {
                    self.show(.panel)
                } else {
                    self.disarmHover()
                }
            }
        case .panel:
            let mouse = NSEvent.mouseLocation
            let top = screen.frame.maxY
            let centre = anchorFrame(screen)
            let size = openPanelSize(screenHeight: screen.frame.height)
            // Glance-like slack: a little room past the sides and bottom before it closes.
            let outside = abs(mouse.x - centre.midX) > size.width / 2 + 36 || mouse.y < top - size.height - 48
            let over = topBar != nil
                ? GlanceTopBar.openShapeContains(mouse, screen: centre, size: size)
                : abs(mouse.x - centre.midX) <= size.width / 2 && mouse.y >= top - size.height
            if PointerZone.shared.overNotchPanel != over { PointerZone.shared.overNotchPanel = over }
            // The window spans the screen: it takes the mouse only over the notch's shape, so clicks
            // beside or below it reach the app underneath, even while kept open by prompter/menu/editing.
            setIgnoresMouse(!over)
            // Keep the panel up while reading the teleprompter, using the picker, counting down, editing, or tracking a menu/popover.
            if topBar?.prompterActive == true || model.picker != nil
                || RecordlyController.shared.isCountingDown || RecordlyController.shared.phase == .starting
                || topBar?.menuOpen == true || trackingAnyMenu || Date() < menuDismissGraceUntil
                || hasAttachedPopover || topBar?.tabEditing == true || topBar?.homeCustomizing == true {
                closeTask?.cancel(); closeTask = nil
                return
            }
            guard outside else { closeTask?.cancel(); closeTask = nil; return }
            // VoiceOver moves its own cursor, not the pointer: a pointer outside the panel says nothing about where
            // the person is, so the panel stays until a click outside or the notch closes it.
            if Self.pointerExitKeepsPanelOpen(voiceOverOn: voiceOverProvider()) { closeTask?.cancel(); closeTask = nil; return }
            switch PolyglotPinPolicy.decide(.pointerExited, pinContext()) {
            case .keepOpen:
                closeTask?.cancel(); closeTask = nil
                return
            case .close, .scheduleClose:
                guard closeTask == nil else { return }
            }
            let delay = Self.closeDelayMilliseconds
            guard delay > 0 else { dismissAutomatically(); return }
            closeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, !Task.isCancelled else { return }
                self.closeTask = nil
                if self.model.presentation == .panel { self.dismissAutomatically() }
            }
        }
    }

    private var closeTask: Task<Void, Never>?

    /// Whether VoiceOver is running; tests replace it.
    var voiceOverProvider: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }

    /// The pointer leaving the open panel closes it, except while VoiceOver drives: its cursor is not the pointer.
    static func pointerExitKeepsPanelOpen(voiceOverOn: Bool) -> Bool { voiceOverOn }

    /// Re-evaluate a pending close immediately when the pin is changed, including unpinning.
    func polyglotPinChanged() {
        closeTask?.cancel()
        closeTask = nil
        mouseMoved()
    }

    /// Automatic dismissal respects a pin; explicit `show(.closed)` still always works.
    func dismissAutomatically() {
        guard PolyglotPinPolicy.decide(.clickedOutside, pinContext()) == .close else { return }
        show(model.approval != nil ? .peek : .closed)
    }

    /// The Dismiss button: closes even a pinned bar (it always showed `.closed`, approval or not).
    func dismissExplicitly() {
        guard PolyglotPinPolicy.decide(.explicitDismiss, pinContext()) == .close else { return }
        show(.closed)
    }

    /// Click mode: a left click on the click zone opens the panel from the closed notch or a peek, like a
    /// completed hover. The click is only observed; the closed window stays click-through. Returns true when
    /// it opened the panel.
    private func openOnClick() -> Bool {
        if startLiveFromWingClick() { return true }
        guard let screen, topBar != nil || !model.sessions.isEmpty || model.approval != nil else { return false }
        guard !drawnNotch.isCalibrating else { return false }
        let zone = NotchFootprintRules.clickZone(footprint, screenFrame: anchorFrame(screen), topOffset: topOffset)
        guard NotchOpenRules.opensOnClick(trigger: Self.openTrigger, panelIsOpen: model.presentation == .panel,
                                          point: NSEvent.mouseLocation, zone: zone) else { return false }
        if model.presentation == .peek, model.canStopAll, !clickThrough,
           NSEvent.mouseLocation.x > anchorFrame(screen).midX {
            return false
        }
        if model.presentation == .closed, let topBar, ClosedWings.kind(of: topBar) == .music,
           NSEvent.mouseLocation.x > anchorFrame(screen).midX + footprint.wingBase / 2 {
            return false
        }
        show(.panel)
        return true
    }

    /// The accessibility "Open Zeus panel" action on the notch: the same result as a completed hover or click.
    /// Same guards as `openOnClick`: something to show, and never while the drawn notch is being calibrated.
    func openFromAccessibility() {
        guard model.presentation != .panel else { return }
        guard screen != nil, topBar != nil || !model.sessions.isEmpty || model.approval != nil else { return }
        guard !drawnNotch.isCalibrating else { return }
        show(.panel)
    }

    /// With auto-hide off the panel stays open until a click elsewhere (global monitors only see other apps).
    private func clickedOutside() {
        guard model.presentation == .panel, !SettingsStore.shared.bool("notch.autoHide"),
              topBar?.prompterActive != true, model.picker == nil,
              topBar?.menuOpen != true, !trackingAnyMenu, Date() >= menuDismissGraceUntil,
              !hasAttachedPopover, topBar?.tabEditing != true, topBar?.homeCustomizing != true else { return }
        dismissAutomatically()
    }

    private func localClickedOutside(_ event: NSEvent) {
        guard model.presentation == .panel else { return }
        let clickedOwnPanel = panels.contains {
            $0.panel === event.window || ($0.panel.childWindows?.contains(where: { $0 === event.window }) ?? false)
        }
        guard !clickedOwnPanel else { return }
        clickedOutside()
    }

    /// Settings > Appearance > Notch behavior.
    static var openDelayMilliseconds: Int {
        switch SettingsStore.shared.string("notch.openDelay") { case "Fast": 100; case "Relaxed": 600; default: 250 }
    }
    /// Settings > Appearance > Notch behavior > Open the notch on.
    static var openTrigger: NotchOpenTrigger {
        NotchOpenTrigger(label: SettingsStore.shared.string("notch.openTrigger"))
    }
    static var closeDelayMilliseconds: Int {
        switch SettingsStore.shared.string("notch.closeDelay") { case "0.5 s": 500; case "1 s": 1000; case "2 s": 2000; default: 0 }
    }

    /// Glance's trigger (TOPBAR-SPEC §6): the closed island plus the 27.5 pt ears either side, as
    /// tall as the bar. With wings showing, the island is the notch and both wings.
    private func inHotZone(_ screen: NSScreen) -> Bool {
        let zone = NotchFootprintRules.hoverZone(footprint, screenFrame: anchorFrame(screen), topOffset: topOffset,
                                                 wings: topBar.map(ClosedWingsFacts.init(of:)))
        let mouse = NSEvent.mouseLocation
        // The top edge counts (the pointer can rest on the screen's top row) and the bottom edge does not.
        return mouse.x >= zone.minX && mouse.x <= zone.maxX && mouse.y > zone.minY && mouse.y <= zone.maxY
    }

    private func mouseDragged() {
        guard let topBar, let screen else { return }
        let board = NSPasteboard(name: .drag)
        guard board.changeCount != dragChangeCount,
              board.types?.contains(.fileURL) == true else { return }
        if !topBar.isDraggingFiles {
            topBar.isDraggingFiles = true
            dragEndMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
                MainActor.assumeIsolated { self?.dragEnded() }
            }
            localDragEndMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.dragEnded() }
                return event
            }
            updatePanelWatch()
        }
        let mouse = NSEvent.mouseLocation
        let near = abs(mouse.x - anchorFrame(screen).midX) < 330 && mouse.y > screen.frame.maxY - 110
        if near, !(model.presentation == .panel && topBar.selectedTab == .shelf) {
            topBar.selectedTab = .shelf
            show(.panel)
        }
    }

    private var dragEndMonitor: Any?
    private var localDragEndMonitor: Any?

    private func dragEnded() {
        topBar?.isDraggingFiles = false
        if let dragEndMonitor { NSEvent.removeMonitor(dragEndMonitor) }
        dragEndMonitor = nil
        if let localDragEndMonitor { NSEvent.removeMonitor(localDragEndMonitor) }
        localDragEndMonitor = nil
        updatePanelWatch()
    }

    /// Where the Approve or Accept button sits on screen while an approval peek is open.
    var approveButtonPoint: CGPoint? {
        guard let screen, let approval = model.approval else { return nil }
        let bar = max(footprint.layoutSize.height, 30)
        let hidden = MeetingState.hideDetails
        let own = approval.detail?.hasOwnActions == true
        let accept = ApprovalHiddenDetailCard.showsAcceptWithDeny(detailsHidden: hidden, hasOwnActions: own)
        let wide = (approval.detail?.height ?? 0) > 0
        let floor: CGFloat = wide ? 520 : 440
        let width = AgentPeekCardLayout.islandWidth(notchWidth: footprint.layoutSize.width, floor: floor)
        let body = AgentPeekCardLayout.approvalBody(
            command: CommandDisplay.plain(approval.command), detailsHidden: hidden,
            inMeeting: MeetingState.active, offersAccept: accept)
        let below: CGFloat
        if own && !hidden && !accept {
            // Plan and question buttons sit at the bottom of their own detail.
            below = 10 + AgentPeekCardLayout.titleHeight + AgentPeekCardLayout.blockSpacing + (approval.detail?.height ?? 0) - 20
        } else {
            let lines = accept
                ? AgentPeekCardLayout.bodyLines(body)
                : AgentPeekCardLayout.visibleCommandLines(text: body, barHeight: bar)
            let shownDetail: CGFloat = (accept || hidden) ? 0 : (approval.detail?.height ?? 0)
            below = AgentPeekCardLayout.approveCenterBelowBar(visibleLines: lines, detailHeight: shownDetail)
        }
        let x = anchorFrame(screen).midX + width / 2 - AgentPeekCardLayout.approveTrailingInset
        let y = screen.frame.maxY - topOffset - bar - below
        return CGPoint(x: x, y: y)
    }

    private var lastGestureAt: TimeInterval = 0

    // MARK: Window

    func allowKeyboard(_ check: @escaping @MainActor () -> Bool) {
        NotchPanel.acceptsKeyboard = { [weak self] in
            check() || self?.model.picker != nil || (self?.liveFieldWantsKeyboard == true && self?.model.live?.isVisible == true)
        }
        NotchPanel.pickerKey = { [weak self] code in self?.pickerKey(code) ?? false }
        NotchPanel.onScrollWheel = { [weak self] dx, dy, locationY, windowHeight in
            self?.handleNotchScrollGesture(deltaX: dx, deltaY: dy, locationY: locationY, windowHeight: windowHeight) ?? false
        }
    }

    /// Whether the closed window passes the mouse through right now. It takes it only over a drawn notch's body,
    /// so what the shape hides is not pressed; the hardware notch and the pill stay click-through.
    private func ignoresMouseWhileClosed() -> Bool {
        // The Live strip takes the mouse while the pointer is on it, so Stop, Resume and its text field work.
        if let screen, let rect = liveStripRect(screen), rect.contains(NSEvent.mouseLocation) { return false }
        guard let frame = activeFrame else { return true }
        return !NotchFootprintRules.takesMouse(footprint, closed: true, point: pointer(), screenFrame: frame,
                                               topOffset: topOffset, wings: topBar.map(ClosedWingsFacts.init(of:)))
    }

    /// Whether a peek card takes the mouse at `pointer`: only over the card and a little slack around it.
    static func peekTakesMouse(model: NotchModel, footprint: NotchFootprint, pointer: CGPoint, screenFrame: CGRect,
                               topOffset: CGFloat) -> Bool {
        NotchPeekHitRules.takesMouse(pointer, size: NotchView.peekSize(model: model, footprint: footprint),
                                     screenFrame: screenFrame, topOffset: topOffset)
    }

    /// Closed and peek take the mouse only over their own shape; the open panel is handled as the pointer moves.
    private func ignoresMouse(for presentation: NotchModel.Presentation) -> Bool {
        switch presentation {
        case .closed: return ignoresMouseWhileClosed()
        case .peek:
            // No card under the bar: the closed rule, so menu-bar items beside the notch stay clickable.
            if !NotchView.peekHasCard(model: model) { return ignoresMouseWhileClosed() }
            guard let frame = activeFrame else { return true }
            return !Self.peekTakesMouse(model: model, footprint: footprint, pointer: pointer(),
                                        screenFrame: frame, topOffset: topOffset)
        case .panel: return false
        }
    }

    /// Re-reads what the window should take for the cards now up. Closed is kept by its own events and the open
    /// panel by the pointer, so only a peek is refreshed here.
    func refreshClickThrough() {
        guard model.presentation == .peek else { return }
        setIgnoresMouse(ignoresMouse(for: model.presentation))
    }

    private func setIgnoresMouse(_ ignore: Bool) {
        let changed = clickThrough != ignore
        clickThrough = ignore
        for entry in panels {
            // Only the window on the active display ever takes the mouse.
            let want = ignore || entry.screen != screen
            if entry.panel.ignoresMouseEvents != want { entry.panel.ignoresMouseEvents = want }
        }
        if changed { updatePanelWatch() }
    }

    // MARK: Displays

    static func describe(_ screen: NSScreen) -> DisplayDescriptor {
        let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
        return DisplayDescriptor(id: number, frame: screen.frame, hasNotch: NotchFootprintRules.hardwareSize(Self.facts(of: screen)) != nil,
                                 isBuiltIn: number != 0 && CGDisplayIsBuiltin(CGDirectDisplayID(number)) != 0)
    }

    private var displayMode: NotchDisplayMode { NotchDisplayMode(label: SettingsStore.shared.string("notch.displays")) }

    private func targetDisplays() -> [DisplayDescriptor] {
        DisplaySelection.targets(mode: displayMode, screens: NSScreen.screens.map(Self.describe), pointer: NSEvent.mouseLocation)
    }

    /// Settings changed the display choice, a display came or went, or the Mac woke or unlocked.
    /// Rebuilds only when the target displays changed; otherwise raises the windows again.
    func refreshDisplays(force: Bool) {
        let next = targetDisplays()
        if force || panels.isEmpty || DisplaySelection.needsRebuild(current: displays, next: next) {
            build()
        } else {
            for entry in panels { entry.panel.orderFrontRegardless() }
        }
    }

    /// "Display with the pointer": while the notch is closed and quiet it moves to the pointer's display.
    private func followPointer() {
        if panels.count > 1 {
            // All displays: the pointer's display is the active one until the panel is open.
            if model.presentation != .panel, let under = panels.first(where: { $0.screen.frame.contains(NSEvent.mouseLocation) }) {
                activate(under.screen)
            }
            return
        }
        guard displayMode == .pointer, model.presentation == .closed, model.approval == nil, model.notificationLine == nil else { return }
        let next = targetDisplays()
        if let id = next.first?.id, displays.first?.id != id { build() }
    }

    private func build() {
        // Closed, not only ordered out: a dropped panel must never linger on screen as a second island.
        for entry in panels { entry.panel.orderOut(nil); entry.panel.close() }
        panels = []
        let targets = targetDisplays()
        displays = targets
        let byID = Dictionary(NSScreen.screens.map { (Self.describe($0).id, $0) }, uniquingKeysWith: { first, _ in first })
        for display in targets {
            guard let target = byID[display.id] else { continue }
            // Glance's window: as wide as the screen (room for the halo arms and the edge wave), 470 tall,
            // at the status-bar layer; transparent areas pass clicks through.
            let frame = GlanceTopBar.windowFrame(screen: target.frame)
            let panel = NotchPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            // No system window animation: a stuck zoom left a ghost island 4 pt below the screen edge.
            panel.animationBehavior = .none
            panel.isFloatingPanel = true
            // After isFloatingPanel, which resets the level to floating (3).
            panel.level = NSWindow.Level(rawValue: GlanceTopBar.windowLayer)
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            panel.ignoresMouseEvents = true
            panel.acceptsMouseMovedEvents = true
            ZeusWindowSharing.apply(to: panel, visibleInShare: !hiddenFromCapture, surface: .zeusStandard)
            let hosting = NotchHostingView(rootView: NotchView(model: model, topBar: topBar, facts: Self.facts(of: target),
                                                                   openPanel: { [weak self] in self?.openFromAccessibility() }))
            // The panel's frame is set here, never from the content: without this the hosting view
            // re-measures the whole notch tree on every animation frame (≈30% of the main thread in QA).
            hosting.sizingOptions = []
            panel.contentView = hosting
            panel.setFrame(frame, display: false)
            panel.orderFrontRegardless()
            panels.append((display, target, panel))
        }
        let primary = panels.first
        screen = primary?.screen ?? NSScreen.main ?? NSScreen.screens.first
        setIgnoresMouse(ignoresMouse(for: model.presentation))
        let describes = NSScreen.screens.map(Self.describe)
        drawnNotch.displaysChanged(targetsWithoutNotch: targets.filter { !$0.hasNotch }.count,
                                   connectedWithoutNotch: describes.filter { !$0.hasNotch }.count)
    }

    /// With several displays the one under the pointer is the one that opens.
    private func activate(_ target: NSScreen) {
        guard screen != target else { return }
        screen = target
    }

    // MARK: Notification line

    /// A mirrored notification from another app becomes a glass alert under the notch (see `AlertStack`).
    func showNotificationLine(_ line: NotchModel.NotificationLine) {
        postAlert(AlertItem(id: "\(line.id)", appID: line.app, appName: NotificationsController.shared.appName(line.app),
                            title: line.title, body: line.detail, priority: .normal, postedAt: now()))
    }

    /// `whileOpen` queues the alert even when the notch is open (a snoozed alert coming back must not be lost); it then
    /// shows, with its full time, when the notch closes.
    func postAlert(_ item: AlertItem, whileOpen: Bool = false) {
        if notificationSettled[item.id] != nil { return }
        switch NotchHoverNotify.alertAdmission(surface: .init(model.presentation), hoverArmed: hoverArmed, whileOpen: whileOpen) {
        case .hold:
            heldAlerts.append(item)
        case .drop:
            break
        case .post:
            insertAlert(item)
        }
    }

    private func insertAlert(_ item: AlertItem) {
        let result = model.alerts.post(item, now: now())
        if case .added = result {
            // Each alert is announced once, politely; a coalesced duplicate does not repeat it.
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: item.spokenText,
                .priority: NSAccessibilityPriorityLevel.low.rawValue,
            ])
        }
        alertsChanged()
    }

    /// Posts alerts that waited out a dwell or an open panel. Only once the island is closed and idle,
    /// so the insert is not in the expand or close transaction.
    private func flushHeldAlertsIfResting() {
        guard model.presentation == .closed, !hoverArmed, !heldAlerts.isEmpty else { return }
        let pending = heldAlerts
        heldAlerts = []
        for item in pending { insertAlert(item) }
    }

    func dismissNotificationLine() {
        for id in model.alerts.items.map(\.id) {
            settleNotification(.dismiss, id: id, performOpen: false)
        }
    }

    func dismissAlert(_ id: String) {
        settleNotification(.dismiss, id: id, performOpen: false)
    }

    func openAlert(_ id: String) {
        settleNotification(.accept, id: id)
    }

    /// Accept opens the source and removes the id from the capsule and the Alerts page.
    /// Dismiss removes it from both and does not open the source. A settled id is left as it is.
    func settleNotification(_ kind: NotificationDecision.Kind, id: String, performOpen: Bool = true) {
        let notchIDs = Set(model.alerts.items.map(\.id))
        let pageItems = NotificationsController.shared.visibleItems
        let pageIDs = Set(pageItems.map { String($0.id) })
        let result = NotificationDecision.apply(kind, id: id, settled: notificationSettled, surfaces: .init(notch: notchIDs, page: pageIDs))
        notificationSettled = result.settled
        guard let effect = result.effect else { return }
        notificationSettledOrder.append(effect.id)
        while notificationSettledOrder.count > Self.maxSettledNotifications {
            let oldest = notificationSettledOrder.removeFirst()
            notificationSettled.removeValue(forKey: oldest)
        }
        snoozeTasks[effect.id]?.cancel()
        snoozeTasks[effect.id] = nil
        heldAlerts.removeAll { $0.id == effect.id }
        if performOpen, effect.openSource {
            openSettledNotification(effect.id, pageItems: pageItems)
        }
        if model.alerts.items.contains(where: { $0.id == effect.id }) {
            model.alerts.dismiss(id: effect.id, now: now())
            alertsChanged()
        }
        if pageIDs.contains(effect.id), let numeric = Int64(effect.id) {
            NotificationsController.shared.noteDismissed(numeric)
        }
    }

    private func openSettledNotification(_ id: String, pageItems: [MirroredNotification]) {
        if let item = model.alerts.items.first(where: { $0.id == id }) {
            openNotificationLine(.init(id: Int64(item.id) ?? 0, app: item.appID, title: item.title, detail: item.body))
            return
        }
        guard let numeric = Int64(id), let item = pageItems.first(where: { $0.id == numeric }) else { return }
        let name = NotificationsController.shared.appName(item.app)
        let title = item.title.isEmpty ? name : item.title
        openNotificationLine(.init(id: item.id, app: item.app, title: title, detail: item.body))
    }

    /// Opens the source app on a reply to the alert (a draft the owner sends). Without a reply URL, or when the
    /// app is not installed, it falls back to Open; the button is only shown when a URL exists.
    func replyAlert(_ id: String) {
        guard let item = model.alerts.items.first(where: { $0.id == id }) else { return }
        guard let url = AlertReply.url(for: item), AlertReplyLauncher.open(url, bundleID: item.appID) else {
            return openAlert(id)
        }
        settleNotification(.accept, id: id, performOpen: false)
    }

    /// Hides the alert and brings it back in ten minutes.
    func snoozeAlert(_ id: String) {
        guard let item = model.alerts.items.first(where: { $0.id == id }) else { return }
        // Snooze is not a settlement: the page keeps the row, and the capsule comes back.
        model.alerts.dismiss(id: id, now: now())
        alertsChanged()
        // One snooze per alert: snoozing it again replaces the pending return instead of doubling it.
        snoozeTasks[id]?.cancel()
        snoozeTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(600))
            guard !Task.isCancelled, let self else { return }
            self.snoozeTasks[id] = nil
            var again = item
            again.postedAt = self.now()
            self.postAlert(again, whileOpen: true)
        }
    }

    func clickNotificationLine() {
        guard let front = model.alerts.visible.first else { return }
        openAlert(front.id)
    }

    func setAlertHovered(_ hovered: Bool) {
        model.alerts.setHovered(hovered, now: now())
        alertsChanged()
    }

    /// Re-arms the single wake-up for the next deadline. With nothing to expire there is no task at all.
    private func alertsChanged() {
        alertWake?.cancel()
        alertWake = nil
        if model.alerts.isEmpty {
            if model.presentation == .closed { setIgnoresMouse(ignoresMouseWhileClosed()) }
            return
        }
        guard let deadline = model.alerts.nextDeadline() else { return }
        alertWake = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSince(self.now()))))
            guard !Task.isCancelled else { return }
            self.model.alerts.expire(now: self.now())
            self.alertsChanged()
        }
    }

    /// Where the capsule sits, in screen coordinates. The top matches the view, including an idle pill
    /// whose body is shorter than the 30 pt bar.
    /// The Live strip's clickable area, while it is showing under the closed notch.
    private func liveStripRect(_ screen: NSScreen) -> CGRect? {
        guard model.presentation == .closed, model.live?.isVisible == true else { return nil }
        let wings = topBar.map(ClosedWingsFacts.init(of:)) ?? .noWings
        return LiveStripLayout.hitRect(
            screenMaxY: screen.frame.maxY,
            anchorMidX: anchorFrame(screen).midX,
            closedBodyHeight: NotchFootprintRules.closedHeight(footprint, wings: wings),
            topOffset: topOffset)
    }

    /// A click on a wing of the closed notch starts Zeus Live (the music wing keeps its own click).
    private func startLiveFromWingClick() -> Bool {
        guard let onLiveWingClick, model.presentation == .closed, let screen, let topBar,
              ClosedWings.kind(of: topBar) != .music, !drawnNotch.isCalibrating else { return false }
        let wings: ClosedWingsFacts? = ClosedWingsFacts(of: topBar)
        let anchor = anchorFrame(screen)
        let body = NotchFootprintRules.bodyRect(footprint, screenFrame: anchor, topOffset: topOffset, wings: wings)
        let point = NSEvent.mouseLocation
        guard body.contains(point), abs(point.x - anchor.midX) > footprint.wingBase / 2 else { return false }
        return onLiveWingClick()
    }

    private func notificationLineRect(_ screen: NSScreen) -> CGRect {
        let wings = topBar.map(ClosedWingsFacts.init(of:)) ?? .noWings
        let body = NotchFootprintRules.closedHeight(footprint, wings: wings)
        return AlertSurfaceFit.hitRect(
            screenMaxY: screen.frame.maxY,
            anchorMidX: anchorFrame(screen).midX,
            closedBodyHeight: body,
            topOffset: topOffset)
    }

    // MARK: Keyboard agent picker

    /// The open-notch shortcut: the agent list with a highlighted row. Pressed again, it closes.
    func togglePicker() {
        if model.picker != nil { return closePicker() }
        model.completion = nil
        let index = model.sessions.firstIndex { $0.id == model.peekSessionID } ?? 0
        model.picker = AgentPicker(count: model.sessions.count, index: index)
        topBar?.selectedTab = .agents
        show(.panel)
        window?.makeKey()
    }

    func closePicker() {
        model.picker = nil
        show(model.approval != nil ? .peek : .closed)
        // Give the keyboard back: the panel must not stay key once it no longer takes keys.
        if let panel = window { panel.orderOut(nil); panel.orderFrontRegardless() }
    }

    /// Up, down, Return and Escape while the picker is open. Returns true when the key was used.
    func pickerKey(_ code: UInt16) -> Bool {
        guard var picker = model.picker, let action = AgentPicker.action(forKeyCode: code) else { return false }
        let result = picker.apply(action)
        model.picker = picker
        switch result {
        case .open?:
            if let session = model.pickedSession { AgentTerminals.shared.jump(to: session.id) }
            closePicker()
        case .close?:
            closePicker()
        default:
            break
        }
        return true
    }

    /// What a display reports about its top edge; a missing side area counts as width 0.
    static func facts(of screen: NSScreen) -> NotchDisplayFacts {
        NotchDisplayFacts(frame: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
                          leftAreaWidth: screen.auxiliaryTopLeftArea?.width ?? 0,
                          rightAreaWidth: screen.auxiliaryTopRightArea?.width ?? 0)
    }

    /// Handles opt-in trackpad/mouse scroll gestures over the Notch surface (`notch.gestures`, default false).
    /// When the Notch panel is open, vertical close gestures are scoped to the top 48pt header strip so
    /// scrollable lists inside Clipboard, Machine, Shelf, and Up Next Queue keep native vertical scrolling.
    func handleNotchScrollGesture(
        deltaX: CGFloat,
        deltaY: CGFloat,
        locationY: CGFloat,
        windowHeight: CGFloat
    ) -> Bool {
        guard !TopBarStyle.isSnapshot, SettingsStore.shared.bool(NotchGesturesPolicy.enabledSettingID) else {
            return false
        }
        let nowUptime = ProcessInfo.processInfo.systemUptime
        guard nowUptime - lastGestureAt >= 0.35 else { return false }
        let isOpen = model.presentation == .panel
        let hasMedia = topBar?.nowPlaying != nil
        let action = NotchGesturesPolicy.classify(
            enabled: true,
            deltaX: Double(deltaX),
            deltaY: Double(deltaY),
            isOpen: isOpen,
            hasActiveMedia: hasMedia
        )
        guard action != .none else { return false }
        if isOpen, action == .close, windowHeight > 0, locationY < windowHeight - 48 {
            return false
        }
        lastGestureAt = nowUptime
        switch action {
        case .open:
            guard !drawnNotch.isCalibrating else { return false }
            show(.panel)
        case .close:
            guard model.approval == nil else { return false }
            show(.closed)
        case .nextTrack:
            topBar?.musicCommand(.next)
        case .previousTrack:
            topBar?.musicCommand(.previous)
        case .nextTab, .previousTab:
            guard let topBar else { return false }
            let tabs = topBar.layout.tabs
            guard tabs.count > 1, let idx = tabs.firstIndex(of: topBar.selectedTab) else { return false }
            let delta = action == .nextTab ? 1 : -1
            let nextIdx = (idx + delta + tabs.count) % tabs.count
            topBar.selectedTab = tabs[nextIdx]
        case .none:
            return false
        }
        return true
    }

}

/// The notch panel never becomes key (so it never takes the keyboard from your app); its first
/// click must still press the tab or button under it, not just wake the window.
private final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// AppKit normally keeps windows below the menu bar; the notch window has to sit on top of it.
private final class NotchPanel: NSPanel {
    /// Typing only while a page that takes text (the to-do input) is open, so clicking the notch
    /// never steals the keyboard from the app you were in.
    @MainActor static var acceptsKeyboard: () -> Bool = { false }
    /// Arrow, Return and Escape keys for the agent picker; true when it used the key.
    @MainActor static var pickerKey: (UInt16) -> Bool = { _ in false }
    /// Opt-in Notch scroll/swipe gestures (`notch.gestures`, default false).
    @MainActor static var onScrollWheel: (CGFloat, CGFloat, CGFloat, CGFloat) -> Bool = { _, _, _, _ in false }
    override var canBecomeKey: Bool { NotchPanel.acceptsKeyboard() }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, NotchPanel.pickerKey(event.keyCode) { return }
        if event.type == .scrollWheel,
           NotchPanel.onScrollWheel(
               event.scrollingDeltaX,
               event.scrollingDeltaY,
               event.locationInWindow.y,
               frame.height
           ) {
            return
        }
        super.sendEvent(event)
    }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
