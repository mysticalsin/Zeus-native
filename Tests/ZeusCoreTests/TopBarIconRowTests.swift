import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Top bar icon row")
struct TopBarIconRowTests {
    @Test func calendarMusicTodoAndWeatherSitOnceOnTheRightAndEveryIconGrows() {
        let row = TopBarIconRow.row(layout: TopBarLayout.standard.tabs, selected: .home)
        #expect(Array(row.suffix(4)) == TopBarIconRow.rightLogos)
        #expect(row.prefix(TopBarLayout.defaultRow.count).elementsEqual(TopBarLayout.defaultRow))
        #expect(Set(row).count == row.count)
        #expect(row.filter { TopBarIconRow.rightLogos.contains($0) }.count == TopBarIconRow.rightLogos.count)

        let duplicated = TopBarIconRow.row(
            layout: TopBarLayout.standard.tabs + [.music, .calendar, .todo, .weather, .today],
            selected: .music)
        #expect(duplicated.filter { $0 == .music }.count == 1)
        #expect(duplicated.filter { $0 == .calendar }.count == 1)
        #expect(Array(duplicated.suffix(4)) == TopBarIconRow.rightLogos)
        #expect(!duplicated.dropLast(4).contains(.music))
        #expect(!duplicated.dropLast(4).contains(.calendar))
        #expect(duplicated.contains(.today))

        let long = TopBarLayout.defaultRow + [.usage, .reminders, .focus, .calendar]
        let kept = TopBarIconRow.row(layout: long, selected: .calendar)
        #expect(kept.contains(.scribe))
        #expect(kept.filter { $0 == .calendar }.count == 1)
        #expect(Array(kept.suffix(4)) == TopBarIconRow.rightLogos)

        #expect(TopBarIconRow.symbolsAreDistinct())
        #expect(TopBarIconRow.symbolsAreDistinct(TopBarIconRow.rightLogos + [.home]))
        #expect(Set(TopBarIconRow.rightLogos.map(\.symbol)).count == TopBarIconRow.rightLogos.count)

        let grows = TopBarIconRow.growsOnPress(count: row.count)
        #expect(grows.count == row.count)
        #expect(grows.allSatisfy { $0 })
        #expect(TopBarIconRow.growsOnPress(count: 1) == [true])
        #expect(TopBarIconRow.growsOnPress(count: 0).isEmpty)
        #expect(TopBarIconRow.clickGrow > 1)
        #expect(TopBarIconRow.growAnchorTrailing(index: row.count - 1, count: row.count))
        #expect(!TopBarIconRow.growAnchorTrailing(index: 0, count: row.count))
        #expect(!TopBarIconRow.growAnchorTrailing(index: row.count - 2, count: row.count))
        #expect(!TopBarIconRow.growAnchorTrailing(index: 0, count: 0))

        for tab in TopBarIconRow.rightLogos {
            #expect(TopBarIconRow.sharesHomeGraySelection(tab, row: row))
        }
        #expect(TopBarIconRow.sharesHomeGraySelection(.music, row: row))
        #expect(TopBarIconRow.sharesHomeGraySelection(.home, row: row))
        #expect(!TopBarIconRow.sharesHomeGraySelection(.scribe, row: row))

        let widths = Array(repeating: CGFloat(20), count: 5)
        #expect(TopBarIconRow.gap(width: 200, iconWidths: widths) == 25)
        #expect(TopBarIconRow.gap(width: 50, iconWidths: widths) == TopBarIconRow.minimumGap)
        #expect(TopBarIconRow.gap(width: .nan, iconWidths: [10, 10]) == 0)
        #expect(TopBarIconRow.gap(width: 100, iconWidths: [10]) == 0)
        #expect(TopBarIconRow.gap(width: 100, iconWidths: [.nan, 10]) == TopBarIconRow.minimumGap)

        #expect(GlanceTopBar.homeBarNotchDrop == (GlanceTopBar.bodyHeight(home: true) * GlanceTopBar.homeBarNotchDropFraction).rounded())
        #expect(GlanceTopBar.tabRowTop == GlanceTopBar.glanceTabRowTop + GlanceTopBar.homeBarNotchDrop)
        #expect(GlanceTopBar.tabRowTop > GlanceTopBar.glanceTabRowTop)
        #expect(GlanceTopBar.tabRowTop + GlanceTopBar.tabRowHeight < GlanceTopBar.cardTop)
        #expect(TopBarPosition.resolved(chosen: nil) == 0)
        #expect(TopBarPosition.applied(resolved: 0, panelOpen: true) == 0)
    }
}
