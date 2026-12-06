import AppKit
import ZeusCore

/// Music and Spotify as sources: reads what each player says (its public change notifications, and an Apple Event
/// read for a player already running at launch), reports to the hub, and carries out the commands the hub sends.
/// Nothing here decides what is shown. Apple Events go through `SpotifyPlayer.osascript`, out of process and bounded,
/// only to a running player Zeus is already allowed to script; nothing here ever prompts.
@MainActor
final class MusicPlayerFeed {
    private let hub: NowPlayingHub
    private let model: TopBarModel
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var localObservers: [NSObjectProtocol] = []
    private var musicSyncTasks: [NowPlaying.Player: Task<Void, Never>] = [:]
    /// Bumped by each player notification, so a slower state read started earlier never overwrites it.
    private var musicRevision: [NowPlaying.Player: Int] = [:]
    /// Runs the shuffle and repeat sends and reads one after another, so a press is read back after its own script.
    private var musicModesTask: Task<Void, Never>?
    /// Play, pause, next and previous run one after another, so two taps cannot toggle out of order.
    private var transportTail: Task<Void, Never>?
    /// Bumped by each press, reset and new read, so a slower earlier read never overwrites a newer state.
    private var musicModesRevision = 0

    private static let lastTrackKey = "zeus.nowPlaying.lastTrack.v1"

    private struct CachedTrack: Codable {
        var playerRaw: String
        var title: String
        var artist: String
        var album: String
        var duration: Double
        var position: Double
        var trackID: String?
    }

    init(hub: NowPlayingHub, model: TopBarModel) {
        self.hub = hub
        self.model = model
    }

    func start() {
        hub.ports.sendToPlayer = { [weak self] player, kind in self?.send(kind, to: player) ?? false }
        hub.ports.seekPlayer = { [weak self] player, seconds in self?.seek(to: seconds, player: player) ?? false }
        hub.ports.readBack = { [weak self] player in self?.syncMusicSoon(player, delays: [1.5, 4]) }
        hub.ports.readModes = { [weak self] player in self?.refreshMusicModes(player) }
        hub.ports.resetModes = { [weak self] in self?.resetMusicModes() }
        hub.observeMusicPage { [weak self] visible in
            guard visible, let self else { return }
            for player in NowPlaying.Player.allCases where self.isRunning(player) {
                self.syncMusicSoon(player, delays: [0.1, 1.5])
            }
        }
        seedCachedTrackIfRunning()
        Automation.scheduleChecksForRunningPlayers()
        observeMusic()
    }

    /// Removes the notification observers, stops pending reads and takes the players' entries off the hub.
    func stop() {
        for observer in observers { DistributedNotificationCenter.default().removeObserver(observer) }
        observers.removeAll()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers.removeAll()
        for observer in localObservers { NotificationCenter.default.removeObserver(observer) }
        localObservers.removeAll()
        for task in musicSyncTasks.values { task.cancel() }
        musicSyncTasks.removeAll()
        transportTail?.cancel()
        transportTail = nil
        // Drops every queued or in-flight read and readback, not only the newest task.
        musicModesRevision += 1
        musicModesTask?.cancel()
        musicModesTask = nil
        hub.remove { $0.scriptedPlayer != nil }
    }

    // MARK: Reading (public player notifications)

    private func observeMusic() {
        let center = DistributedNotificationCenter.default()
        for player in NowPlaying.Player.allCases {
            observers.append(center.addObserver(forName: .init(player.notificationName), object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                let parsed = NowPlaying.parse(info, player: player)
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // A dropped echo must not look like a newer sample, or the read after the press stops early.
                    guard self.hub.update(.player(player), parsed) else { return }
                    self.musicRevision[player, default: 0] += 1
                    if let parsed {
                        self.rememberTrack(parsed, for: player)
                    } else {
                        self.clearRememberedTrack(for: player)
                    }
                }
            })
        }
        // Apps launching or quitting: catch music already playing, and drop a track whose player is gone.
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let player = app?.bundleIdentifier.flatMap(NowPlaying.Player.init(bundleID:)) else { return }
            MainActor.assumeIsolated {
                Automation.scheduleChecksForRunningPlayers()
                self?.syncMusicSoon(player, delays: [1.5, 4, 9])
            }
        })
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let player = app?.bundleIdentifier.flatMap(NowPlaying.Player.init(bundleID:)) else { return }
            MainActor.assumeIsolated {
                self?.musicSyncTasks[player]?.cancel()
                self?.clearRememberedTrack(for: player)
                self?.hub.update(.player(player), nil)
            }
        })
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for player in NowPlaying.Player.allCases where self.isRunning(player) {
                    self.syncMusicSoon(player, delays: [1.5, 4])
                }
            }
        })
        localObservers.append(NotificationCenter.default.addObserver(forName: Automation.cacheUpdatedNotification, object: nil, queue: .main) { [weak self] note in
            let bundleID = note.object as? String
            MainActor.assumeIsolated {
                guard let self else { return }
                if let bundleID, let player = NowPlaying.Player(bundleID: bundleID) {
                    if Automation.allowed(bundleID), self.isRunning(player) {
                        self.syncMusicSoon(player, delays: [0.1, 2])
                    }
                } else {
                    for player in NowPlaying.Player.allCases where self.isRunning(player) && Automation.allowed(player.bundleID) {
                        self.syncMusicSoon(player, delays: [0.1, 2])
                    }
                }
            }
        })
        // Music already playing or paused at launch sends no notification. The Automation check is asynchronous,
        // so the first tries may find it unresolved; each try stops once it could read (or nothing runs).
        for player in NowPlaying.Player.allCases { syncMusicSoon(player, delays: [0.5, 2, 5, 10]) }
    }

    private func seedCachedTrackIfRunning() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        guard let data = UserDefaults.standard.data(forKey: Self.lastTrackKey),
              let cached = try? JSONDecoder().decode(CachedTrack.self, from: data),
              let player = NowPlaying.Player(rawValue: cached.playerRaw),
              isRunning(player), !cached.title.isEmpty else { return }
        let seeded = NowPlaying(player: player, title: cached.title, artist: cached.artist, album: cached.album,
                                isPlaying: false, duration: cached.duration, position: cached.position,
                                positionAt: Date(), trackID: cached.trackID)
        hub.update(.player(player), seeded, announce: false)
    }

    private func rememberTrack(_ track: NowPlaying?, for player: NowPlaying.Player) {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        guard let track else { return }
        let payload = CachedTrack(playerRaw: player.rawValue, title: track.title, artist: track.artist,
                                  album: track.album, duration: track.duration, position: track.position,
                                  trackID: track.trackID)
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: Self.lastTrackKey)
        }
    }

    private func clearRememberedTrack(for player: NowPlaying.Player) {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        guard let data = UserDefaults.standard.data(forKey: Self.lastTrackKey),
              let cached = try? JSONDecoder().decode(CachedTrack.self, from: data),
              cached.playerRaw == player.rawValue else { return }
        UserDefaults.standard.removeObject(forKey: Self.lastTrackKey)
    }

    /// Reads the player's current state a few times with growing gaps, stopping after the first try that could.
    private func syncMusicSoon(_ player: NowPlaying.Player, delays: [TimeInterval]) {
        musicSyncTasks[player]?.cancel()
        musicSyncTasks[player] = Task { @MainActor [weak self] in
            for delay in delays {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self else { return }
                if await self.syncMusic(player) { return }
            }
        }
    }

    /// One read of the player's state through Apple Events. True when it is settled (answered, or the
    /// player isn't running); false when Automation isn't confirmed yet or the probe timed out/failed.
    /// Never prompts: without consent no AppleScript runs at all.
    private func syncMusic(_ player: NowPlaying.Player) async -> Bool {
        guard isRunning(player) else { return true }
        guard Automation.allowed(player.bundleID) else { return false }
        let revision = musicRevision[player, default: 0]
        let output = await SpotifyPlayer.osascript(NowPlaying.probeScript(player: player))
        // A notification that arrived during the read is newer than this answer.
        guard musicRevision[player, default: 0] == revision else { return true }
        guard !Task.isCancelled, isRunning(player) else { return true }
        guard let output else { return false }
        if let playing = NowPlaying.parseProbe(output, player: player) {
            // A press echo is not settled: try the later read instead of painting the old state.
            guard hub.update(.player(player), playing, announce: false) else { return false }
            rememberTrack(playing, for: player)
        } else {
            // A stopped player (or one with no track) leaves nothing to show.
            guard hub.update(.player(player), nil) else { return false }
            clearRememberedTrack(for: player)
        }
        return true
    }

    // MARK: Commands

    private func isRunning(_ player: NowPlaying.Player) -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID).isEmpty == false
    }

    private func canScript(_ player: NowPlaying.Player) -> Bool {
        isRunning(player) && Automation.allowed(player.bundleID)
    }

    /// Only a player that is already running is talked to, so a tap never launches one. Apple Events would prompt
    /// the first time; without consent the notch points to Settings. True when the bar may flip the entry it asked
    /// about. A command that had to go to a different running player returns false so that entry is not flipped.
    ///
    /// When nothing is running, play/pause/next/previous fall back to the hardware media key. A pin is never
    /// sent to the other player, and it does not post a key that would reach that player.
    private func send(_ kind: MusicCommandKind, to player: NowPlaying.Player) -> Bool {
        let verb: String? = switch kind {
        case .playPause: "playpause"
        case .play: "play"
        case .pause: "pause"
        case .next: "next track"
        case .previous: "previous track"
        case .toggleShuffle, .cycleRepeat, .seek, .open: nil
        }
        guard let verb else {
            if isRunning(player) {
                if Automation.allowed(player.bundleID) {
                    changeMusicMode(kind, player: player)
                } else {
                    NSLog("[ZEUS] permissions: Automation off for %@, showing hint", player.bundleID)
                    model.show(.hint(PermissionsModel.hint(.automation)))
                }
            }
            return false
        }
        let follow = NowPlayingArbiter.Follow(label: SettingsStore.shared.string(NowPlayingHub.followSettingID))
        let pinned = if case .pinned = follow { true } else { false }
        let other = NowPlaying.Player.allCases.first { $0 != player && isRunning($0) && Automation.allowed($0.bundleID) }
        let route = MusicCommandRouting.route(
            requested: player,
            requestedRunning: isRunning(player),
            requestedScriptable: isRunning(player) && Automation.allowed(player.bundleID),
            followPinned: pinned,
            otherScriptable: other)
        switch route {
        case .script(let target, let reports):
            // An in-flight probe captured the old revision and must not paint over this press.
            musicRevision[target, default: 0] += 1
            enqueueTransport(target, verb: verb)
            return reports
        case .mediaKey(let reports):
            if isRunning(player), !Automation.allowed(player.bundleID) {
                NSLog("[ZEUS] permissions: Automation off for %@, showing hint", player.bundleID)
                model.show(.hint(PermissionsModel.hint(.automation)))
            }
            let posted = postMediaKey(for: kind)
            if posted, reports { musicRevision[player, default: 0] += 1 }
            return posted && reports
        case .withheld:
            return false
        }
    }

    /// Scripts run in order, off the main thread. The player is read after its own script, not before.
    /// The last read sits past the echo window, so a press the player refused can still correct the bar.
    private func enqueueTransport(_ player: NowPlaying.Player, verb: String) {
        let source = "tell application id \"\(player.bundleID)\" to \(verb)"
        let previous = transportTail
        transportTail = Task { [weak self] in
            await previous?.value
            await Task.detached(priority: .userInitiated) {
                _ = await SpotifyPlayer.osascript(source)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.syncMusicSoon(player, delays: [0.4, 1.5, 4])
        }
    }

    /// Posts the matching hardware media key. False when this command has no media-key equivalent.
    private func postMediaKey(for kind: MusicCommandKind) -> Bool {
        let key: MediaKeys.Key?
        switch kind {
        case .playPause, .play, .pause: key = .play
        case .next: key = .next
        case .previous: key = .previous
        case .toggleShuffle, .cycleRepeat, .seek, .open: key = nil
        }
        guard let key else { return false }
        MediaKeys.post(key)
        return true
    }

    /// Scrub: `set player position`, only for a running player Zeus may already script. The bar moves at once
    /// (the hub does that); the player confirms on its next notification.
    private func seek(to seconds: Double, player: NowPlaying.Player) -> Bool {
        guard isRunning(player) else { return false }
        guard Automation.allowed(player.bundleID) else {
            model.show(.hint(PermissionsModel.hint(.automation)))
            return false
        }
        let script = MusicSeek.script(player: player, seconds: seconds)
        Task.detached(priority: .userInitiated) {
            if await SpotifyPlayer.osascript(script) == nil { NSLog("[ZEUS] seek failed") }
        }
        return true
    }

    // MARK: Shuffle and repeat

    /// The press itself is `MusicModePress`: a known mode moves at once and the change is sent; an unknown
    /// mode is read from the player first. This carries out each effect and reports what happened.
    /// Runs after `send` has checked the player is running and allowed.
    private func changeMusicMode(_ kind: MusicCommandKind, player: NowPlaying.Player) {
        let control: MusicModePress.Control
        switch kind {
        case .toggleShuffle: control = .shuffle
        case .cycleRepeat: control = .repeatMode
        case .play, .pause, .playPause, .next, .previous, .seek, .open: return
        }
        var press = MusicModePress(control: control, player: player)
        let start = press.press(current: model.musicModes)
        if let shown = start.optimistic { model.musicModes = shown }
        musicModesRevision += 1
        let revision = musicModesRevision
        let started = press
        enqueueMusicModes { feed in
            await feed.runMusicPress(started, first: start.next, revision: revision)
        }
    }

    private func runMusicPress(_ started: MusicModePress, first: MusicModePress.Effect, revision: Int) async {
        var press = started
        let player = press.player
        var effect = first
        while !Task.isCancelled {
            let event: MusicModePress.Event
            switch effect {
            case .stop:
                return
            case .show(let modes):
                model.musicModes = modes
                return
            case .readPlayer:
                // Read directly: a newer read bumping the shared revision must not leave this press without
                // an answer. If the player says nothing, the press is skipped.
                guard canScript(player) else { event = .unavailable; break }
                let output = await SpotifyPlayer.osascript(MusicModeRules.readScript(player: player))
                event = .playerRead(MusicModeRules.parse(output, player: player))
            case .send(let script):
                // The player may have quit or lost consent while this press waited behind a read.
                guard canScript(player) else { event = .unavailable; break }
                _ = await SpotifyPlayer.osascript(script)
                event = .sent
            case .readBack:
                // A newer press, read or reset already owns the control: skip the read, drop the answer.
                guard musicModesRevision == revision else {
                    event = .readBack(output: nil, current: model.musicModes, isCurrent: false)
                    break
                }
                guard canScript(player) else { event = .unavailable; break }
                let output = await SpotifyPlayer.osascript(MusicModeRules.readScript(player: player))
                let current = musicModesRevision == revision && isRunning(player)
                event = .readBack(output: output, current: model.musicModes, isCurrent: current)
            }
            guard !Task.isCancelled else { return }
            effect = press.handle(event)
        }
    }

    /// Reads the modes for a new player or track. Skipped when the player is not running or not allowed.
    private func refreshMusicModes(_ player: NowPlaying.Player) {
        musicModesRevision += 1
        let revision = musicModesRevision
        enqueueMusicModes { await $0.readMusicModes(player, revision: revision) }
    }

    private func resetMusicModes() {
        musicModesRevision += 1
        model.musicModes = MusicModes()
    }

    private func enqueueMusicModes(_ work: @escaping @MainActor (MusicPlayerFeed) async -> Void) {
        let previous = musicModesTask
        musicModesTask = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            await work(self)
        }
    }

    /// One bounded read through Apple Events; never prompts, and only for a running player Zeus may script.
    /// A failed read changes nothing.
    private func readMusicModes(_ player: NowPlaying.Player, revision: Int) async {
        guard musicModesRevision == revision, canScript(player) else { return }
        let output = await SpotifyPlayer.osascript(MusicModeRules.readScript(player: player))
        guard musicModesRevision == revision, !Task.isCancelled, isRunning(player) else { return }
        model.musicModes = MusicModeRules.resolved(output: output, player: player, current: model.musicModes, afterPress: false)
    }
}
