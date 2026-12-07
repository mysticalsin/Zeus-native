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
    @ObservationIgnored private let space = LiveLockSpace.unloaded()
    @ObservationIgnored private let surfaceModel = LockScreenSurfaceModel()
    @ObservationIgnored private var panel: LockScreenPanel?
    @ObservationIgnored private var clockTimer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var sessionActive = true
    @ObservationIgnored private var screenLocked = false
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
    }

    func settingsChanged() {
        let enabled = SettingsStore.shared.bool(Self.enabledID)
        send(.enabled(enabled))
        refreshScene()
    }

    func turnOnAgain() {
        send(.turnOnAgain)
        refreshScene()
    }

    func willQuit() {
        stopClockTimer()
        closePanel()
        send(.willQuit)
        let ws = NSWorkspace.shared.notificationCenter
        let dist = DistributedNotificationCenter.default()
        for observer in observers {
            ws.removeObserver(observer)
            dist.removeObserver(observer)
        }
        observers.removeAll()
    }

    func refreshScene() {
        guard SettingsStore.shared.bool(Self.enabledID) else {
            send(.scene(.empty))
            return
        }
        let contentScene = buildContentScene(now: Date())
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
        updateSurfaceModel(scene: contentScene, now: Date())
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
        if let current = topBar?.nowPlaying {
            let kind: LockTrackKind
            switch current.source {
            case .player: kind = .player
            case .browser: kind = .other
            }
            track = LockTrack(
                kind: kind,
                playerRunning: true,
                title: current.title,
                artist: current.artist,
                hue: 0,
                isPlaying: current.isPlaying,
                duration: current.duration,
                position: current.position,
                positionAt: current.positionAt,
                canControl: false
            )
        } else {
            track = nil
        }
        return LockContentPolicy.scene(track: track, options: options, lyricLine: nil, at: now)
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
        let ws = NSWorkspace.shared.notificationCenter
        let dist = DistributedNotificationCenter.default()
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sessionActive = false
                self?.publishPresence()
            }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sessionActive = true
                self?.publishPresence()
            }
        })
        observers.append(dist.addObserver(forName: Notification.Name(EarbudsSessionBook.locked), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screenLocked = true
                self?.refreshScene()
                self?.publishPresence()
            }
        })
        observers.append(dist.addObserver(forName: Notification.Name(EarbudsSessionBook.unlocked), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screenLocked = false
                self?.publishPresence()
            }
        })
    }

    private func publishPresence() {
        send(.presence(LockPresenceInput(lockSurfaceMayShow: sessionActive && screenLocked)))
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
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.animationBehavior = .none
        created.isReleasedWhenClosed = false
        created.hidesOnDeactivate = false
        created.ignoresMouseEvents = true
        created.sharingType = .none
        created.collectionBehavior = [.stationary, .ignoresCycle]
        let host = NSHostingView(rootView: LockScreenSurfaceView(model: surfaceModel))
        host.sizingOptions = []
        created.contentView = host
        created.setFrame(frame, display: true)
        created.orderFrontRegardless()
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
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel != nil else { return }
                let now = Date()
                self.updateSurfaceModel(scene: self.buildContentScene(now: now), now: now)
            }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    private func stopClockTimer() {
        clockTimer?.invalidate()
        clockTimer = nil
    }

    private static var markerURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Zeus/lock-surface-marker.json")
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
                case .full(let title, let artist, _, let isPlaying, let progress, let lyric, _):
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: isPlaying ? "play.fill" : "pause.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.8))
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
                                .foregroundStyle(Color.white.opacity(0.85))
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
                .fill(Color.black.opacity(0.74))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.spokenSummary.isEmpty ? model.timeText : "\(model.timeText), \(model.spokenSummary)")
    }
}
