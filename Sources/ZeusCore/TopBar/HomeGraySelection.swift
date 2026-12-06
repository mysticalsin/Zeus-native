import Foundation

/// Which open pages wear the gray card Home's widgets already draw, and which trailing icons
/// share one selected pill.
///
/// Home draws that card on each widget, so Home is not wrapped again. Murmure is the dictation
/// tab and Music is the music tab: those two pages were plain panels. The last four icons in the
/// daily cluster (Music, Calendar, To-do, Weather) share Home's gray pill when selected. Today
/// stays a compact logo. Reading this does not open a page, start dictation, or change playback.
public enum HomeGraySelection {
    /// Home's selected pill, measured as 53, 53, 55.
    public static let pillRed = 53
    public static let pillGreen = 53
    public static let pillBlue = 55

    /// `TopBarTab.dictation` is titled Murmure. `TopBarTab.music` is Music.
    public static let cardTabs: Set<String> = ["dictation", "music"]

    /// True only for Murmure and Music. Home is not in this set.
    public static func wraps(rawTab: String) -> Bool {
        cardTabs.contains(rawTab)
    }

    /// Today, then the last four: Music, Calendar, To-do, Weather.
    public static let cluster = ["today", "music", "calendar", "todo", "weather"]

    /// The last four icons. They share one selected treatment.
    public static var lastFour: [String] { Array(cluster.suffix(4)) }

    /// SF Symbols for those four, in the same order. Each one is distinct.
    public static let lastFourSymbols = ["music.note", "calendar", "checklist", "cloud.sun.fill"]

    /// True when this icon is one of the last four, so its selected state uses Home's pill.
    public static func sharesSelection(_ rawTab: String) -> Bool {
        lastFour.contains(rawTab)
    }

    /// The gray pill for a last-four icon, or nil when that icon keeps another treatment.
    public static func selectedFill(rawTab: String) -> (red: Int, green: Int, blue: Int)? {
        guard sharesSelection(rawTab) else { return nil }
        return (pillRed, pillGreen, pillBlue)
    }

    /// Every `TopBarTab` raw value. A tab missing here is not a pass.
    public static let knownTabs = [
        "home", "today", "agents", "chat", "notifications", "music", "calendar", "todo",
        "reminders", "weather", "clipboard", "shelf", "focus", "dictation", "teleprompter",
        "insomnia", "polyglot", "recordly", "scribe", "usage", "machine", "continuity",
        "waves", "tiling",
    ]
}
