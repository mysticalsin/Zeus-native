import Foundation

/// Pure auto-clear and plain-text paste policy for the clipboard.
///
/// Auto-clear stays off until the owner enables it. Clearing is gated on the pasteboard's
/// `changeCount` matching what Zeus armed, so a newer user copy is never wiped.
public enum ClipboardAutoClearPolicy {
    public static let enabledSettingID = "clipboard.autoClear"
    public static let durationSettingID = "clipboard.autoClearMinutes"
    public static let cleanLinksSettingID = "clipboard.cleanLinks"
    public static let clearOnSleepSettingID = "clipboard.clearOnSleep"
    public static let clearOnLockSettingID = "clipboard.clearOnLock"
    public static let autoCleanURLsSettingID = "clipboard.autoCleanURLs"
    public static let persistHistorySettingID = "clipboard.persistHistory"
    public static let ignoredAppsSettingID = "clipboard.ignoredApps"

    public enum ClearEvent: Equatable, Sendable {
        case sleep
        case screenLock
    }

    public static let durationChoices: [String] = [
        "1 min",
        "5 min",
        "15 min",
        "30 min",
        "1 hour",
    ]
    public static let defaultDurationChoice = "5 min"

    public struct ArmState: Equatable, Sendable {
        public var changeCount: Int
        public var armedAt: Date
        public var durationSeconds: TimeInterval

        public init(changeCount: Int, armedAt: Date, durationSeconds: TimeInterval) {
            self.changeCount = changeCount
            self.armedAt = armedAt
            self.durationSeconds = durationSeconds
        }
    }

    public static func seconds(forChoice choice: String) -> TimeInterval {
        switch choice {
        case "1 min": 60
        case "5 min": 300
        case "15 min": 900
        case "30 min": 1_800
        case "1 hour": 3_600
        default: 300
        }
    }

    /// True only when auto-clear is enabled, armed, still on the same pasteboard changeCount,
    /// and the chosen window has elapsed.
    public static func shouldClear(enabled: Bool, arm: ArmState?, currentChangeCount: Int, now: Date) -> Bool {
        guard enabled, let arm, arm.durationSeconds > 0 else { return false }
        guard arm.changeCount == currentChangeCount else { return false }
        return now.timeIntervalSince(arm.armedAt) >= arm.durationSeconds
    }

    /// True when the matching opt-in sleep or screen-lock clipboard wipe trigger is enabled.
    public static func shouldClearForEvent(clearOnSleep: Bool, clearOnLock: Bool, event: ClearEvent) -> Bool {
        switch event {
        case .sleep: clearOnSleep
        case .screenLock: clearOnLock
        }
    }

    /// True when the frontmost app matches any comma/newline-separated bundle ID or app name in `ignoredRaw`.
    public static func shouldIgnoreApp(bundleID: String?, appName: String?, ignoredRaw: String) -> Bool {
        let tokens = ignoredRaw
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return false }
        let bid = bundleID?.lowercased()
        let name = appName?.lowercased()
        for token in tokens {
            if let bid, bid == token || bid.hasSuffix("." + token) { return true }
            if let name, name == token { return true }
        }
        return false
    }

    /// Returns plain text (stripped of rich styling by writing only `.string` to the pasteboard),
    /// optionally stripping tracking query parameters from http/https URLs via `LinkClean`.
    public static func plainText(from raw: String, cleanLinks: Bool) -> String {
        guard cleanLinks, let cleaned = LinkClean.cleaned(raw) else { return raw }
        return cleaned
    }
}
