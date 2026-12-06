import Foundation

/// Weather, agenda, and to-do on the open Home top bar.
///
/// The primary row can leave them off. The same capsule still offers each page, and a Home card
/// opens that page. A page already in the visible row is not drawn twice.
public enum HomeDailyBar {
    public enum Page: String, CaseIterable, Sendable {
        case weather
        case agenda
        case todo
    }

    /// Today and Music stay with the daily logos. Weather, agenda (Calendar), and to-do follow.
    public static let capsuleOrder: [TopBarTab] = [.today, .music, .calendar, .todo, .weather]

    public static func tab(opening page: Page) -> TopBarTab {
        switch page {
        case .weather: .weather
        case .agenda: .calendar
        case .todo: .todo
        }
    }

    /// Daily logos missing from the visible primary row, in capsule order.
    public static func offered(primaryVisible: [TopBarTab]) -> [TopBarTab] {
        capsuleOrder.filter { !primaryVisible.contains($0) }
    }
}
