import Foundation

/// What a `zeus://` link may do. Any web page or app can open one.
public enum DeepLinkGuard {
    /// Stopping or cancelling a recording is the person's to do.
    public static func allows(_ link: ZeusDeepLink, dictating: Bool) -> Bool {
        switch link {
        case .dictationStop, .dictationCancel: false
        case .dictationToggle: !dictating
        default: true
        }
    }

    public static func draft(prefill: String, existing: String) -> String {
        existing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? prefill : existing
    }

    /// Sticky notes a link may add in one window.
    public static let noteLimit = 5
    public static let noteWindow: TimeInterval = 60

    public static func allowsNote(recent: [Date], now: Date) -> Bool {
        recent.filter { now.timeIntervalSince($0) < noteWindow }.count < noteLimit
    }

    /// Model-made lessons a link may start in one window. Built-in samples cost nothing and are not counted.
    public static let lessonLimit = 3
    public static let lessonWindow: TimeInterval = 60

    public static func allowsLesson(recent: [Date], now: Date) -> Bool {
        recent.filter { now.timeIntervalSince($0) < lessonWindow }.count < lessonLimit
    }
}
