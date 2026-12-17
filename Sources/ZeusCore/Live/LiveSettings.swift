import Foundation

// The "Zeus Live" settings card, as values and storage (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 11).

public enum LiveStartMode: String, CaseIterable, Sendable {
    case voice, text
    public var title: String { self == .voice ? "Voice" : "Text" }
}

/// Sensitive actions (default) or everything. There is no "never".
public enum LiveReviewMode: String, CaseIterable, Sendable {
    case sensitive, everything
    public var title: String { self == .sensitive ? "Sensitive actions" : "Everything" }
}

public struct LiveSettingsValues: Equatable, Sendable {
    public var cursorSpeed = LiveCursorSpeed.standard
    public var startIn = LiveStartMode.voice
    public var earconsOn = true
    public var earconVolumePercent = LiveEarconPolicy.defaultVolumePercent
    public var reviewMode = LiveReviewMode.sensitive
    /// Off disables eager commit and speculative calls. Ghosts remain.
    public var speculation = false
    /// Off is text-only: no live screen or voice stream.
    public var liveStream = true
    /// Placeholder: ambient offers are off by default and nothing reads this yet.
    public var ambientOffers = false
    public var answerCardStyle = AnswerCardStyle.preset(.dark)
    /// The wake phrase opens a continuous cloud session. Off by default: the one-shot wake turn stays unless the person
    /// opts in here, apart from the wake word's own switch.
    public var wakeStartsLive = false
    /// A click on a wing of the closed notch starts Live. Off by default: the click keeps opening the notch.
    public var notchClickStartsLive = false

    public init() {}
}

public enum LiveSettingsStore {
    public enum Key {
        public static let cursorSpeed = "live.cursorSpeed"
        public static let startIn = "live.startIn"
        public static let earcons = "live.earcons"
        public static let earconVolume = "live.earconVolume"
        public static let reviewMode = "live.reviewMode"
        public static let speculation = "live.speculation"
        public static let liveStream = "live.liveStream"
        public static let ambientOffers = "live.ambientOffers"
        public static let answerCardStyle = "live.answerCardStyle"
        public static let wakeStartsLive = "live.wakeStartsLive"
        public static let notchClickStartsLive = "live.notchClickStartsLive"
        /// The title of the shortcut Zeus Live actually registered last, for the card and the menu.
        public static let registeredShortcutTitle = "live.registeredShortcutTitle"
        public static let answerCardPositions = "live.answerCardPositions"
    }

    public static func load(from defaults: UserDefaults) -> LiveSettingsValues {
        var values = LiveSettingsValues()
        values.cursorSpeed = LiveCursorSpeed(storedValue: defaults.string(forKey: Key.cursorSpeed))
        values.startIn = LiveStartMode(rawValue: defaults.string(forKey: Key.startIn) ?? "") ?? .voice
        values.earconsOn = defaults.object(forKey: Key.earcons) as? Bool ?? true
        if let volume = defaults.object(forKey: Key.earconVolume) as? Int {
            values.earconVolumePercent = min(max(volume, 0), 100)
        }
        // Nothing reads the review mode or speculation yet, so whatever was saved loads as the supported value:
        // a stored "Everything" or an "on" must not read as a promise the app does not keep.
        values.reviewMode = .sensitive
        values.speculation = false
        values.liveStream = defaults.object(forKey: Key.liveStream) as? Bool ?? true
        values.ambientOffers = defaults.object(forKey: Key.ambientOffers) as? Bool ?? false
        values.wakeStartsLive = defaults.object(forKey: Key.wakeStartsLive) as? Bool ?? false
        values.notchClickStartsLive = defaults.object(forKey: Key.notchClickStartsLive) as? Bool ?? false
        if let data = defaults.data(forKey: Key.answerCardStyle),
           let style = try? JSONDecoder().decode(AnswerCardStyle.self, from: data) {
            values.answerCardStyle = style.clamped
        }
        return values
    }

    public static func save(_ values: LiveSettingsValues, to defaults: UserDefaults) {
        defaults.set(values.cursorSpeed.rawValue, forKey: Key.cursorSpeed)
        defaults.set(values.startIn.rawValue, forKey: Key.startIn)
        defaults.set(values.earconsOn, forKey: Key.earcons)
        defaults.set(min(max(values.earconVolumePercent, 0), 100), forKey: Key.earconVolume)
        defaults.set(values.reviewMode.rawValue, forKey: Key.reviewMode)
        defaults.set(values.speculation, forKey: Key.speculation)
        defaults.set(values.liveStream, forKey: Key.liveStream)
        defaults.set(values.ambientOffers, forKey: Key.ambientOffers)
        defaults.set(values.wakeStartsLive, forKey: Key.wakeStartsLive)
        defaults.set(values.notchClickStartsLive, forKey: Key.notchClickStartsLive)
        if let data = try? JSONEncoder().encode(values.answerCardStyle.clamped) {
            defaults.set(data, forKey: Key.answerCardStyle)
        }
    }
}
