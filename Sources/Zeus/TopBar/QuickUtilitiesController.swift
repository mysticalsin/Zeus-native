import AppKit
import CoreAudio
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
    private(set) var radialVisible = false
    private(set) var radialHoveredIndex: Int?
    private(set) var scratchpadVisible = false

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

    // MARK: Quick Toggles

    func toggleDarkMode() {
        Task.detached(priority: .userInitiated) {
            await Self.runProcess("/usr/bin/osascript", [
                "-e",
                "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode",
            ])
        }
    }

    func toggleHiddenFiles() {
        let current = UserDefaults(suiteName: "com.apple.finder")?.bool(forKey: "AppleShowAllFiles") ?? false
        runDefaultsAndRestartFinder(key: "AppleShowAllFiles", value: !current)
    }

    func toggleDesktopIcons() {
        let current = UserDefaults(suiteName: "com.apple.finder")?.object(forKey: "CreateDesktop") as? Bool ?? true
        runDefaultsAndRestartFinder(key: "CreateDesktop", value: !current)
    }

    func toggleSystemOutputMute() {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != AudioObjectID(kAudioObjectUnknown) else { return }
        SystemVolumeControl.toggleMute(device: device)
    }

    private func runDefaultsAndRestartFinder(key: String, value: Bool) {
        Task.detached(priority: .utility) {
            await Self.runProcess("/usr/bin/defaults", ["write", "com.apple.finder", key, "-bool", value ? "true" : "false"])
            await Self.runProcess("/usr/bin/killall", ["Finder"])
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

    // MARK: Quit All

    @discardableResult
    func quitAllApps(excluded: Set<String> = []) -> Int {
        let own = Bundle.main.bundleIdentifier ?? ""
        let running = NSWorkspace.shared.runningApplications
        let infos = running.compactMap { app -> QuitAllPolicy.AppInfo? in
            guard let id = app.bundleIdentifier else { return nil }
            return QuitAllPolicy.AppInfo(
                bundleID: id,
                name: app.localizedName ?? id,
                isRegular: app.activationPolicy == .regular
            )
        }
        let targets = Set(QuitAllPolicy.targets(running: infos, ownBundleID: own, userExcluded: excluded).map(\.bundleID))
        var count = 0
        for app in running {
            guard let id = app.bundleIdentifier, targets.contains(id) else { continue }
            if app.terminate() { count += 1 }
        }
        return count
    }

    // MARK: Scratchpad

    func toggleScratchpad(topBar: TopBarModel) {
        if scratchpadVisible {
            closeScratchpad()
        } else {
            openScratchpad(topBar: topBar)
        }
    }

    func openScratchpad(topBar: TopBarModel) {
        let size = NSSize(width: 340, height: 240)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin = screen.map { NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.maxY - size.height - 90) }
            ?? NSPoint(x: 300, y: 400)
        let panel = scratchpadPanel ?? makeFloatingPanel(frame: NSRect(origin: origin, size: size))
        panel.onCancel = { [weak self] in self?.closeScratchpad() }
        scratchpadPanel = panel
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
        panel.contentView = FirstMouseHostingView(rootView: ScratchpadView(topBar: topBar) { [weak self] in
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
    }

    func closeScratchpad() {
        scratchpadVisible = false
        scratchpadPanel?.orderOut(nil)
    }

    // MARK: Radial Menu (static list under Reduce Motion)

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

    func toggleRadialMenu(topBar: TopBarModel) {
        if radialVisible {
            closeRadialMenu()
        } else {
            openRadialMenu(topBar: topBar)
        }
    }

    func openRadialMenu(topBar: TopBarModel) {
        radialTopBar = topBar
        radialHoveredIndex = nil
        let currentPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        if currentPID != ProcessInfo.processInfo.processIdentifier {
            radialPriorPID = currentPID
        }
        let mouse = NSEvent.mouseLocation
        let size: NSSize = Motion.reduced ? NSSize(width: 216, height: 282) : NSSize(width: 240, height: 240)
        var x = mouse.x - size.width / 2
        var y = mouse.y - size.height / 2
        if let visible = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
            y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        let rect = NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
        radialCenter = NSPoint(x: rect.midX, y: rect.midY)
        let panel = radialPanel ?? makeFloatingPanel(frame: rect)
        panel.onCancel = { [weak self] in self?.closeRadialMenu() }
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
            onEscape: { [weak self] in self?.closeRadialMenu() },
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

    func closeRadialMenu() {
        radialVisible = false
        radialHoveredIndex = nil
        for monitor in radialMonitors { NSEvent.removeMonitor(monitor) }
        radialMonitors.removeAll()
        if let radialResignObserver { NotificationCenter.default.removeObserver(radialResignObserver) }
        radialResignObserver = nil
        radialPanel?.orderOut(nil)
    }

    func triggerRadialAction(_ action: RadialAction) {
        let topBar = radialTopBar
        let priorPID = radialPriorPID
        closeRadialMenu()
        guard let topBar else { return }
        switch action.id {
        case "search": CommandBarController.shared.open(topBar: topBar)
        case "ocr": ScreenUtilitiesController.shared.startRegionOCR(topBar: topBar)
        case "color": ScreenUtilitiesController.shared.pickColor(topBar: topBar)
        case "pastePlain": ScreenUtilitiesController.pasteWithoutFormatting(topBar: topBar, targetPID: priorPID)
        case "fill":
            if priorPID > 0, priorPID != ProcessInfo.processInfo.processIdentifier {
                NSRunningApplication(processIdentifier: priorPID)?.activate()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    _ = TilingController.shared.fillFocusedWindow()
                }
            } else {
                _ = TilingController.shared.fillFocusedWindow()
            }
        case "scratchpad": openScratchpad(topBar: topBar)
        default: break
        }
    }

    private func updateRadialHover(at screenPoint: NSPoint) {
        let dx = Double(screenPoint.x - radialCenter.x)
        let dy = Double(screenPoint.y - radialCenter.y)
        radialHoveredIndex = RadialMenuGeometry.sectorIndex(dx: dx, dy: dy, count: Self.radialActions.count)
    }

    // MARK: Cleaning Lock

    func startCleaningLock(duration: TimeInterval = CleaningLockMachine.defaultMaxDuration) {
        stopCleaningLock()
        lockMachine = CleaningLockMachine(maxDuration: duration)
        lockMachine.lock(at: Date())
        cleaningLocked = true
        cleaningTapActive = false
        cleaningSecondsLeft = lockMachine.remainingSeconds(at: Date())
        cleaningEscapeProgress = 0

        for screen in NSScreen.screens {
            let panel = CleaningLockPanel(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.animationBehavior = .none
            panel.isOpaque = false
            panel.backgroundColor = NSColor.black.withAlphaComponent(0.32)
            panel.hasShadow = false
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
        onEscape: @escaping @MainActor @Sendable () -> Void,
        onClickOutside: @escaping @MainActor @Sendable () -> Void
    ) -> [Any] {
        var monitors: [Any] = []
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown, .leftMouseDown], handler: { event in
            if event.type == .keyDown, event.keyCode == 53 {
                Task { @MainActor in onEscape() }
                return nil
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
            if event.type == .keyDown, event.keyCode == 53 {
                Task { @MainActor in onEscape() }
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
    let topBar: TopBarModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Scratchpad")
                    .font(TopBarStyle.label(12, .bold))
                    .foregroundStyle(Theme.cloudPrimary)
                Spacer()
                Button("Copy") {
                    ScreenUtilitiesController.copyPlainString(topBar.note, topBar: topBar)
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10.5, .semibold))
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
            TextEditor(text: Binding(get: { topBar.note }, set: { topBar.note = $0 }))
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.cloudPrimary)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }
}

private struct RadialMenuView: View {
    let controller: QuickUtilitiesController

    var body: some View {
        if Motion.reduced {
            reducedList
        } else {
            radialRing
        }
    }

    private var reducedList: some View {
        VStack(spacing: 4) {
            HStack {
                Text("Quick actions")
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(Theme.cloudQuiet)
                Spacer()
                Button {
                    controller.closeRadialMenu()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.cloudSecondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel radial menu")
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
            ForEach(QuickUtilitiesController.radialActions) { action in
                Button {
                    controller.triggerRadialAction(action)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: action.symbol).frame(width: 18)
                        Text(action.title).font(TopBarStyle.label(12, .semibold))
                        Spacer()
                    }
                    .foregroundStyle(Theme.cloudPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.94)))
    }

    private var radialRing: some View {
        let actions = QuickUtilitiesController.radialActions
        return ZStack {
            Circle()
                .fill(Color.black.opacity(0.88))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                .frame(width: 224, height: 224)
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                radialButton(index: index, total: actions.count, action: action)
            }
            Button {
                controller.closeRadialMenu()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.cloudSecondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.1)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel radial menu")
        }
    }

    private func radialButton(index: Int, total: Int, action: QuickUtilitiesController.RadialAction) -> some View {
        let angle = (Double(index) / Double(max(1, total))) * 2 * .pi - .pi / 2
        let radius = 74.0
        let active = controller.radialHoveredIndex == index
        let xOffset = CGFloat(cos(angle) * radius)
        let yOffset = CGFloat(sin(angle) * radius)
        return Button {
            controller.triggerRadialAction(action)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: action.symbol)
                    .font(.system(size: 14, weight: .semibold))
                Text(action.title)
                    .font(TopBarStyle.label(9.5, .semibold))
            }
            .foregroundStyle(active ? Color.black : Theme.cloudPrimary)
            .frame(width: 58, height: 50)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(active ? Theme.accent : Color.white.opacity(0.08))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .offset(x: xOffset, y: yOffset)
    }
}

private struct CleaningLockOverlayView: View {
    let controller: QuickUtilitiesController

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.rectangle.fill")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text("Keyboard cleaning lock active")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
            Text("Hold Escape for 2 seconds to unlock, or wait \(controller.cleaningSecondsLeft)s.")
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
            if controller.cleaningEscapeProgress > 0 {
                ProgressView(value: controller.cleaningEscapeProgress)
                    .frame(width: 180)
                    .tint(Theme.accent)
            }
            if !controller.cleaningTapActive {
                Button("Unlock now") {
                    controller.stopCleaningLock()
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.88))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private final class CleaningLockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
