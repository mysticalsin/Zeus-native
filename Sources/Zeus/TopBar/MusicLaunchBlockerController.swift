import AppKit
import Foundation
import ZeusCore

/// Opt-in blocker that stops media keys and Bluetooth accessories from auto-launching Apple Music.
///
/// Launches off (`music.blockAutoLaunch` default false) and installs zero observers while off.
/// Includes a timed escape hatch (`allowTemporarily`) so the user can open Apple Music intentionally.
@MainActor
final class MusicLaunchBlockerController {
    static let shared = MusicLaunchBlockerController()

    private var observers: [NSObjectProtocol] = []
    private var allowUntil: Date?
    private var lastMediaKeyAt: Date?
    var hasActiveMedia: @MainActor () -> Bool = { false }

    var isEnabled: Bool {
        SettingsStore.shared.bool(MusicLaunchBlockerPolicy.settingID)
    }

    var mediaKeyOnly: Bool {
        SettingsStore.shared.bool(MusicLaunchBlockerPolicy.mediaKeyOnlySettingID)
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        if isEnabled {
            start()
        } else {
            stop()
        }
    }

    func stop() {
        for token in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        observers.removeAll()
        allowUntil = nil
        lastMediaKeyAt = nil
    }

    /// Temporarily allows Apple Music to launch (for example when the owner intentionally clicks "Open Music anyway").
    func allowTemporarily(seconds: TimeInterval = 60) {
        allowUntil = Date().addingTimeInterval(max(5, seconds))
    }

    /// Called by `SystemHUDEventTap` (on main run loop) to swallow playback keys when no media player is running.
    func shouldSwallowMediaKey(_ keyCode: Int) -> Bool {
        if MusicLaunchBlockerPolicy.playbackKeyCodes.contains(keyCode) {
            lastMediaKeyAt = Date()
        }
        let running = hasActiveMedia() || Self.anyMediaPlayerRunning()
        return MusicLaunchBlockerPolicy.shouldSwallowMediaKey(
            enabled: isEnabled,
            keyCode: keyCode,
            anyMediaPlayerRunning: running,
            allowUntil: allowUntil,
            now: Date()
        )
    }

    private func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willLaunchApplicationNotification, NSWorkspace.didLaunchApplicationNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier ?? 0
                let bundleID = app?.bundleIdentifier
                MainActor.assumeIsolated {
                    self?.handleLaunch(pid: pid, bundleID: bundleID)
                }
            }
            observers.append(token)
        }
    }

    private func handleLaunch(pid: pid_t, bundleID: String?) {
        guard pid > 0, let bundleID else { return }
        guard MusicLaunchBlockerPolicy.shouldBlockLaunch(
            enabled: isEnabled,
            bundleID: bundleID,
            allowUntil: allowUntil,
            now: Date(),
            mediaKeyOnly: mediaKeyOnly,
            lastMediaKeyAt: lastMediaKeyAt
        ) else { return }
        _ = NSRunningApplication(processIdentifier: pid)?.terminate()
    }

    private static func anyMediaPlayerRunning() -> Bool {
        let players: Set<String> = [
            "com.apple.Music",
            "com.spotify.client",
            "com.apple.TV",
            "com.apple.podcasts",
            "com.colliderli.iina",
            "org.videolan.vlc",
        ]
        return NSWorkspace.shared.runningApplications.contains { app in
            guard let id = app.bundleIdentifier else { return false }
            return players.contains(id)
        }
    }
}
