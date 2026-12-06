import Testing
@testable import ZeusCore

@Suite("Top bar tab selection")
struct TopBarTabSelectionTests {
    /// The same primary pages as `TopBarLayout.defaultRow`.
    private static let defaultRow: [TopBarTab] = [
        .home, .tiling, .agents, .chat, .notifications, .clipboard, .shelf, .dictation,
        .teleprompter, .insomnia, .polyglot, .recordly, .scribe,
    ]

    @Test func theDefaultRowKeepsDailyLogosOnceOnTheRight() {
        let row = TopBarTabSelection.row(layout: Self.defaultRow, selected: .home)
        let daily = TopBarTabSelection.dailyOrder
        #expect(row.suffix(daily.count) == daily[...])
        #expect(row.filter { daily.contains($0) }.count == daily.count)
        #expect(row.first == .home)
        #expect(!row.dropLast(daily.count).contains(.music))
        #expect(!row.dropLast(daily.count).contains(.todo))
    }

    @Test func aSavedDailyLogoIsNotDrawnTwiceAndDoesNotEvictAPrimaryTab() {
        var saved = Self.defaultRow
        saved.append(.music)
        saved.append(.todo)
        let once = TopBarTabSelection.row(layout: saved, selected: .todo)
        #expect(once.filter { $0 == .music }.count == 1)
        #expect(once.filter { $0 == .todo }.count == 1)
        let primary = TopBarTab.allCases.filter { !TopBarTabSelection.dailyOrder.contains($0) }
        let selectedMusic = TopBarTabSelection.row(layout: primary, selected: .music, maxPrimary: 14)
        #expect(primary.count > 14)
        #expect(Array(selectedMusic.prefix(14)) == Array(primary.prefix(14)))
        #expect(selectedMusic.filter { $0 == .music }.count == 1)
    }

    @Test func musicAndTheDailyLogosShareHomesGrayPill() {
        let row = TopBarTabSelection.row(layout: Self.defaultRow, selected: .music)
        for tab in [TopBarTab.home, .music, .today, .calendar, .todo, .weather] {
            let selectedRow = TopBarTabSelection.row(layout: Self.defaultRow, selected: tab)
            #expect(TopBarTabSelection.wearsHomeGrayPill(tab: tab, selected: tab, row: selectedRow))
        }
        #expect(!TopBarTabSelection.wearsHomeGrayPill(tab: .music, selected: .home, row: row))
        #expect(!TopBarTabSelection.wearsHomeGrayPill(tab: .calendar, selected: .calendar, row: [.home]))
        #expect(TopBarTabSelection.showsTitle(tab: .home, selected: .home))
        #expect(!TopBarTabSelection.showsTitle(tab: .music, selected: .music))
        #expect(TopBarTabSelection.isHomePill(red: 53.0 / 255, green: 53.0 / 255, blue: 55.0 / 255))
    }

    @Test func dailyLogosStayDistinctAndAChoiceRepeatsInPlace() {
        let logos = TopBarTabSelection.dailyOrder.map(TopBarTabSelection.logo)
        #expect(Set(logos).count == logos.count)
        #expect(TopBarTabSelection.logo(.todo) == "checkmark.square.fill")
        #expect(TopBarTabSelection.logo(.todo) != TopBarTab.reminders.symbol)
        #expect(TopBarTabSelection.logo(.home) != TopBarTabSelection.logo(.today))
        #expect(TopBarTabSelection.choose(current: .home, requested: .music) == .music)
        #expect(TopBarTabSelection.choose(current: .music, requested: .music) == .music)
        let snapshot = TopBarTabSelection.row(layout: Self.defaultRow, selected: .home, includeDaily: false)
        #expect(snapshot == Self.defaultRow)
    }
}
