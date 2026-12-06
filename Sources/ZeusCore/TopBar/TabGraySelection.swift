import Foundation

/// Home's gray selected pill, and the Music cluster that wears it when clicked.
///
/// The open row already puts that pill behind a primary tab. Music and the four
/// daily icons beside it are drawn as compact logos, so they need the same gray
/// when they are the open page. The numbers are the measured pill (53, 53, 55).
public enum TabGraySelection {
    public static let red: Double = 53
    public static let green: Double = 53
    public static let blue: Double = 55

    /// Full white on the gray pill, matching a selected Home glyph.
    public static let selectedIconOpacity: Double = 1
    /// Quiet white for a logo that is not the open page, matching an unselected Home tab.
    public static let restingIconOpacity: Double = 0.78

    public static let music = "music"
    /// Today, Calendar, To-do, and Weather. They sit with Music in the daily cluster.
    public static let lastFour = ["today", "calendar", "todo", "weather"]

    public static var musicAndLastFour: [String] { [music] + lastFour }

    /// True when this logo is the open page and belongs to the Music cluster.
    /// Home's own pill is drawn by the primary row from the same gray components.
    public static func wearsHomePill(tab: String, selected: Bool) -> Bool {
        selected && musicAndLastFour.contains(tab)
    }

    public static func iconOpacity(selected: Bool) -> Double {
        selected ? selectedIconOpacity : restingIconOpacity
    }
}
