import Foundation

/// Pure policy for blocking accidental Apple Music auto-launches triggered by media keys or Bluetooth devices.
///
/// Off by default. Includes a timed escape hatch so the owner can intentionally open Apple Music at any time.
public enum MusicLaunchBlockerPolicy {
    public static let settingID = "music.blockAutoLaunch"
    public static let mediaKeyOnlySettingID = "music.blockMediaKeyOnly"
    public static let appleMusicBundleID = "com.apple.Music"
    public static let recentMediaKeyWindowSeconds: TimeInterval = 4.0

    /// NX_KEYTYPE media playback keys that cause macOS `rcd` to launch Apple Music when no player runs.
    public static let playbackKeyCodes: Set<Int> = [
        16, // NX_KEYTYPE_PLAY
        17, // NX_KEYTYPE_FAST
        18, // NX_KEYTYPE_REWIND
        19, // NX_KEYTYPE_NEXT
        20, // NX_KEYTYPE_PREVIOUS
    ]

    /// True when the event tap should swallow the playback media key so `rcd` does not launch Apple Music.
    public static func shouldSwallowMediaKey(
        enabled: Bool,
        keyCode: Int,
        anyMediaPlayerRunning: Bool,
        allowUntil: Date?,
        now: Date
    ) -> Bool {
        guard enabled, playbackKeyCodes.contains(keyCode), !anyMediaPlayerRunning else { return false }
        if let allowUntil, now < allowUntil { return false }
        return true
    }

    /// True when an unexpected launch of `com.apple.Music` should be stopped.
    public static func shouldBlockLaunch(
        enabled: Bool,
        bundleID: String,
        allowUntil: Date?,
        now: Date,
        mediaKeyOnly: Bool = false,
        lastMediaKeyAt: Date? = nil
    ) -> Bool {
        guard enabled, bundleID == appleMusicBundleID else { return false }
        if let allowUntil, now < allowUntil { return false }
        if mediaKeyOnly {
            guard let lastMediaKeyAt else { return false }
            let delta = now.timeIntervalSince(lastMediaKeyAt)
            return delta >= 0 && delta <= recentMediaKeyWindowSeconds
        }
        return true
    }
}
