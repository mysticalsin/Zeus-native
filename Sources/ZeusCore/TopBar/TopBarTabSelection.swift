import Foundation

/// The one rule for which top-bar page is selected, and which mark wears Home's gray pill.
///
/// Live clicks, menus, cards, and voice actions ask `choose`. The open capsule asks `row`.
/// Music and the daily logos use the same pill as Home. A daily logo is drawn once, on the
/// right, and selecting it does not push a primary tab off the row.
public enum TopBarTabSelection {
    /// Right-hand logos, in draw order. Today leads. Music sits with Calendar, To-do, and Weather.
    public static let dailyOrder: [TopBarTab] = [.today, .music, .calendar, .todo, .weather]

    /// Home's selected pill, measured on the live pair: 53, 53, 55.
    public static let homePillRed = 53.0 / 255
    public static let homePillGreen = 53.0 / 255
    public static let homePillBlue = 55.0 / 255

    /// Unselected daily logo slot.
    public static let logoSlot = 26.0
    /// Selected daily logo: the gray pill around the icon, without a second title.
    public static let selectedLogoSlot = 32.0

    /// A page, a note, a square check, and a cloud with a sun. To-do does not reuse the checklist.
    public static func logo(_ tab: TopBarTab) -> String {
        switch tab {
        case .todo: "checkmark.square.fill"
        default: tab.symbol
        }
    }

    /// One row. Daily logos leave the saved primary list so they cannot be drawn twice, then
    /// join the end in `dailyOrder`. Selecting one does not take a primary slot.
    /// `includeDaily` is false for a snapshot, which draws only the saved row.
    public static func row(layout tabs: [TopBarTab], selected: TopBarTab, includeDaily: Bool = true, maxPrimary: Int = 14) -> [TopBarTab] {
        if !includeDaily {
            return visible(tabs, selected: selected, max: maxPrimary)
        }
        let parked = Set(dailyOrder)
        let primary = tabs.filter { !parked.contains($0) }
        let anchor = parked.contains(selected) ? (primary.first ?? selected) : selected
        var row = visible(primary, selected: anchor, max: maxPrimary)
        for logo in dailyOrder where !row.contains(logo) {
            row.append(logo)
        }
        return row
    }

    /// True only for the open page, and only when that page is on the row.
    /// Home, Music, and every daily logo share this pill. An unselected icon does not.
    public static func wearsHomeGrayPill(tab: TopBarTab, selected: TopBarTab, row: [TopBarTab]) -> Bool {
        tab == selected && row.contains(tab)
    }

    /// Primary pages show their name inside the pill. A daily logo stays an icon.
    public static func showsTitle(tab: TopBarTab, selected: TopBarTab) -> Bool {
        tab == selected && !dailyOrder.contains(tab)
    }

    /// The page a click, a menu item, a card, or a voice action opens.
    /// Repeating the open page leaves it open.
    public static func choose(current: TopBarTab, requested: TopBarTab) -> TopBarTab {
        requested == current ? current : requested
    }

    public static func isHomePill(red: Double, green: Double, blue: Double) -> Bool {
        abs(red - homePillRed) < 0.000_001
            && abs(green - homePillGreen) < 0.000_001
            && abs(blue - homePillBlue) < 0.000_001
    }

    private static func visible(_ tabs: [TopBarTab], selected: TopBarTab, max: Int) -> [TopBarTab] {
        guard tabs.count > max else { return tabs }
        var row = Array(tabs.prefix(max))
        if !row.contains(selected), tabs.contains(selected) { row[max - 1] = selected }
        return row
    }
}
