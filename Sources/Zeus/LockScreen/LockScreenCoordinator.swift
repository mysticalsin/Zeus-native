import AppKit
import Foundation
import Observation
import SwiftUI
import ZeusCore

/// Coordinates opt-in lock-screen surface state using `LockSurface`, `LockContentPolicy`, and `LiveLockSpace`.
/// Off by default; fails closed on untested macOS releases (`LockSupport.checkedMajors`) or missing symbols.
@MainActor @Observable
final class LockScreenCoordinator: LockScreenControlling {
    static let shared = LockScreenCoordinator()

    static let enabledID = "lockScreen.enabled"
    static let showTrackDetailsID = "lockScreen.showTrackDetails"
    static let lyricsID = "lockScreen.lyrics"

    private(set) var status: LockStatus?
    @ObservationIgnored weak var topBar: TopBarModel?
    @ObservationIgnored private var state = LockSurface.State()
    @ObservationIgnored private var presence = SessionPresence(displaysAwake: true)
    @ObservationIgnored private var sessionReadTask: Task<Void, Never>?
    @ObservationIgnored private let space = LiveLockSpace.unloaded()
    @ObservationIgnored private let surfaceModel = LockScreenSurfaceModel()
    @ObservationIgnored private var panel: LockScreenPanel?
    @ObservationIgnored private var clockTimer: Timer?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var launched = false

    private init() {}

    func launch(topBar: TopBarModel) {
        self.topBar = topBar
        guard !launched else { return }
        launched = true
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let enabled = SettingsStore.shared.bool(Self.enabledID)
        let bootID = Self.currentBootID()
        let build = ProcessInfo.processInfo.operatingSystemVersionString
        send(.launched(
            enabled: enabled,
            marker: readMarker(),
            osMajor: os.majorVersion,
            bootID: bootID,
            osBuild: build
        ))
        installSessionObservers()
        refreshScene()
        handlePresence(.refreshRequested)
    }

    func settingsChanged() {
        let enabled = SettingsStore.shared.bool(Self.enabledID)
        send(.enabled(enabled))
        refreshScene()
        handlePresence(.refreshRequested)
    }

    func turnOnAgain() {
        send(.turnOnAgain)
        refreshScene()
        handlePresence(.refreshRequested)
    }

    func willQuit() {
        sessionReadTask?.cancel()
        sessionReadTask = nil
        stopClockTimer()
        closePanel()
        send(.willQuit)
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
    }

    func refreshScene() {
        guard SettingsStore.shared.bool(Self.enabledID) else {
            send(.scene(.empty))
            return
        }
        let now = Date()
        let contentScene = buildContentScene(now: now)
        let layoutCard: LockLayoutScene.Card?
        switch contentScene.card {
        case nil:
            layoutCard = nil
        case .quiet:
            layoutCard = .quiet
        case .full(_, _, _, _, _, let lyric, _):
            layoutCard = .full(lyric: lyric != nil)
        }
        let scene = LockLayoutScene(
            isEmpty: contentScene.isEmpty,
            showsClock: contentScene.showsClock,
            card: layoutCard
        )
        updateSurfaceModel(scene: contentScene, now: now)
        send(.scene(scene))
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let f = screen.frame
            let display = LockDisplay(
                id: screen.localizedName,
                frame: LockRect(x: Double(f.origin.x), y: Double(f.origin.y), width: Double(f.width), height: Double(f.height)),
                scale: Double(screen.backingScaleFactor)
            )
            send(.display(display))
        }
    }

    private func buildContentScene(now: Date) -> LockScene {
        let options = LockOptions(
            showTrackDetails: SettingsStore.shared.bool(Self.showTrackDetailsID),
            hideDetails: MeetingState.hideDetails,
            lyrics: SettingsStore.shared.bool(Self.lyricsID),
            lyricsPrivacy: SettingsStore.shared.bool("privacy.lyrics"),
            clock: true
        )
        let track: LockTrack?
        let lyrics: LockLyrics?
        if let current = topBar?.nowPlaying {
            let kind: LockTrackKind
            let running: Bool
            switch current.source {
            case .player(let player):
                kind = .player
                running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == player.bundleID }
            case .browser:
                kind = .other
                running = true
            }
            track = LockTrack(
                kind: kind,
                playerRunning: running,
                title: current.title,
                artist: current.artist,
                hue: current.hue,
                isPlaying: current.isPlaying,
                duration: current.duration,
                position: current.position,
                positionAt: current.positionAt,
                canControl: false
            )
            switch LyricsStore.shared.state(for: current) {
            case .ready(let lines):
                lyrics = .synced(lines.map { LockLyricLine(time: $0.time, text: $0.text) })
            case .plain(let text):
                lyrics = .plain(text)
            case .instrumental:
                lyrics = .instrumental
            case .off, .idle, .loading, .none, .unavailable:
                lyrics = LockLyrics.none
            }
        } else {
            track = nil
            lyrics = nil
        }
        return LockContentPolicy.scene(track: track, options: options, lyricLine: lyrics, at: now)
    }

    private func updateSurfaceModel(scene: LockScene, now: Date) {
        let calendar = Calendar.current
        let locale = Locale.current
        surfaceModel.scene = scene
        surfaceModel.timeText = LockClock.time(now, calendar: calendar, locale: locale)
        surfaceModel.dayText = LockClock.day(now, calendar: calendar, locale: locale)
        surfaceModel.spokenSummary = LockSpoken.card(scene)
    }

    private func installSessionObservers() {
        guard observers.isEmpty else { return }
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (LockScreenCoordinator) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    action(self)
                }
            }
            observers.append((center, token))
        }
        let ws = NSWorkspace.shared.notificationCenter
        let dist = DistributedNotificationCenter.default()
        let local = NotificationCenter.default
        watch(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.handlePresence(.sessionResigned) }
        watch(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.handlePresence(.sessionBecameActive) }
        watch(ws, NSWorkspace.screensDidSleepNotification) { $0.handlePresence(.displaysSlept) }
        watch(ws, NSWorkspace.screensDidWakeNotification) { $0.handlePresence(.displaysWoke) }
        watch(ws, NSWorkspace.willSleepNotification) { $0.handlePresence(.willSleep) }
        watch(ws, NSWorkspace.didWakeNotification) { $0.handlePresence(.didWake) }
        watch(dist, Notification.Name(EarbudsSessionBook.locked)) {
            $0.refreshScene()
            $0.handlePresence(.lockNotified)
        }
        watch(dist, Notification.Name(EarbudsSessionBook.unlocked)) { $0.handlePresence(.unlockNotified) }
        watch(dist, Notification.Name("com.apple.screensaver.didstart")) { $0.handlePresence(.screensaverStarted) }
        watch(dist, Notification.Name("com.apple.screensaver.didstop")) { $0.handlePresence(.screensaverStopped) }
        watch(local, NSApplication.didChangeScreenParametersNotification) { $0.refreshScene() }
    }

    private func handlePresence(_ event: SessionPresence.Event) {
        let effects = presence.reduce(event)
        publishPresence()
        for effect in effects {
            switch effect {
            case .readSession(let delay):
                scheduleSessionRead(after: delay)
            }
        }
    }

    private func scheduleSessionRead(after delay: TimeInterval) {
        sessionReadTask?.cancel()
        if delay <= 0 {
            sessionReadTask = nil
            let facts = Self.readSessionFacts()
            let effects = presence.reduce(.sessionRead(facts))
            if presence.lockSurfaceMayShow { refreshScene() }
            publishPresence()
            for effect in effects {
                if case .readSession(let nextDelay) = effect, nextDelay > 0 {
                    scheduleSessionRead(after: nextDelay)
                }
            }
            return
        }
        sessionReadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.handlePresence(.sessionRead(Self.readSessionFacts()))
        }
    }

    private static func readSessionFacts() -> SessionFacts? {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
        let locked = (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
        let onConsole = (session["kCGSSessionOnConsoleKey"] as? Bool) ?? true
        return SessionFacts(screenLocked: locked, onConsole: onConsole)
    }

    private func publishPresence() {
        send(.presence(LockPresenceInput(lockSurfaceMayShow: presence.lockSurfaceMayShow)))
    }

    private func send(_ event: LockSurface.Event) {
        let (next, effects) = LockSurface.reduce(state, event)
        state = next
        status = LockStatusText.status(for: next.phase)
        for effect in effects {
            run(effect)
        }
    }

    private func run(_ effect: LockSurface.Effect) {
        switch effect {
        case .loadSymbols:
            _ = space.loadSymbols()
            send(.symbolsLoaded(missing: space.missingSymbols()))
        case .writeMarker(let marker):
            writeMarker(marker)
        case .clearMarker:
            clearMarker()
        case .open(let generation, let frame, _):
            let now = Date()
            updateSurfaceModel(scene: buildContentScene(now: now), now: now)
            let rect = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
            let created = openPanel(frame: rect)
            let made = space.makeSpace()
            let attached = made && space.attach(windowNumber: created.windowNumber)
            let shown = attached && space.show()
            if shown {
                // Attach to the SkyLight lock space before ordering front so it never flashes on the desktop space.
                created.orderFrontRegardless()
                startClockTimer()
                send(.opened(generation, failedStep: nil))
            } else {
                stopClockTimer()
                closePanel()
                if made {
                    _ = space.hide()
                    _ = space.destroy()
                }
                let step = !made ? "space.make" : (!attached ? "space.attach" : "space.show")
                send(.opened(generation, failedStep: step))
            }
        case .redraw:
            let now = Date()
            updateSurfaceModel(scene: buildContentScene(now: now), now: now)
        case .move(let frame):
            let rect = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
            panel?.setFrame(rect, display: true)
        case .close(let generation):
            stopClockTimer()
            closePanel()
            let hidden = space.hide()
            let destroyed = space.destroy()
            send(.closed(generation, failedStep: (hidden && destroyed) ? nil : "space.close"))
        }
    }

    private func openPanel(frame: CGRect) -> LockScreenPanel {
        closePanel()
        let created = LockScreenPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.animationBehavior = .none
        created.isReleasedWhenClosed = false
        created.hidesOnDeactivate = false
        created.ignoresMouseEvents = true
        created.sharingType = .none
        created.collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: LockScreenSurfaceView(model: surfaceModel))
        host.sizingOptions = []
        created.contentView = host
        created.setFrame(frame, display: true)
        panel = created
        return created
    }

    private func closePanel() {
        guard let existing = panel else { return }
        panel = nil
        existing.orderOut(nil)
        existing.contentView = nil
        existing.close()
    }

    private func startClockTimer() {
        stopClockTimer()
        let interval: TimeInterval = SettingsStore.shared.bool(Self.lyricsID) ? 1 : 15
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel != nil else { return }
                let now = Date()
                self.updateSurfaceModel(scene: self.buildContentScene(now: now), now: now)
            }
        }
        timer.tolerance = interval > 1 ? 2 : 0.25
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    private func stopClockTimer() {
        clockTimer?.invalidate()
        clockTimer = nil
    }

    private static var markerURL: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("lock-surface-marker.json")
    }

    private func readMarker() -> LockMarker? {
        guard let data = try? Data(contentsOf: Self.markerURL),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bootID = dict["bootID"] as? String,
              let osBuild = dict["osBuild"] as? String else { return nil }
        return LockMarker(bootID: bootID, osBuild: osBuild, failedStep: dict["failedStep"] as? String)
    }

    private func writeMarker(_ marker: LockMarker) {
        var dict: [String: Any] = ["bootID": marker.bootID, "osBuild": marker.osBuild]
        if let step = marker.failedStep { dict["failedStep"] = step }
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
        let dir = Self.markerURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: Self.markerURL, options: .atomic)
    }

    private func clearMarker() {
        try? FileManager.default.removeItem(at: Self.markerURL)
    }

    private static func currentBootID() -> String {
        var size = 0
        sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &buf, &size, nil, 0) == 0 else { return "" }
        let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

private final class LockScreenPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor @Observable
private final class LockScreenSurfaceModel {
    var scene = LockScene(card: nil, showsClock: false, isEmpty: true)
    var timeText = ""
    var dayText = ""
    var spokenSummary = ""
}

private struct LockScreenSurfaceView: View {
    let model: LockScreenSurfaceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.scene.showsClock {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.timeText)
                        .font(.system(size: 16, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.white)
                    Spacer(minLength: 8)
                    Text(model.dayText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.68))
                        .lineLimit(1)
                }
            }
            if let card = model.scene.card {
                switch card {
                case .quiet(let isPlaying, _):
                    HStack(spacing: 8) {
                        Image(systemName: isPlaying ? "play.fill" : "pause.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.85))
                        Text(isPlaying ? "Playing" : "Paused")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.9))
                    }
                case .full(let title, let artist, let hue, let isPlaying, let progress, let lyric, _):
                    let accent = Color(hue: hue, saturation: 0.55, brightness: 0.95)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: isPlaying ? "play.fill" : "pause.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(accent)
                            Text(verbatim: title.isEmpty ? (isPlaying ? "Playing" : "Paused") : title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                        }
                        if !artist.isEmpty {
                            Text(verbatim: artist)
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.7))
                                .lineLimit(1)
                        }
                        if progress.duration > 0 {
                            let fraction = min(1, max(0, progress.elapsed / progress.duration))
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.16))
                                    Capsule().fill(accent.opacity(0.85))
                                        .frame(width: max(2, geo.size.width * CGFloat(fraction)))
                                }
                            }
                            .frame(height: 2.5)
                            .padding(.top, 2)
                            let times = LockProgress.times(elapsed: progress.elapsed, duration: progress.duration)
                            HStack {
                                Text(times.elapsed)
                                Spacer()
                                Text("-\(times.remaining)")
                            }
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.55))
                        }
                        if let lyric, !lyric.isEmpty {
                            Text(verbatim: lyric)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.88))
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding(CGFloat(LockLayout.pad))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(0.76))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.spokenSummary.isEmpty ? model.timeText : "\(model.timeText), \(model.spokenSummary)")
    }
}
