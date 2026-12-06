import Testing
@testable import ZeusCore

@Suite("Tab gray selection")
struct TabGraySelectionTests {
    @Test func homePillIsTheMeasuredGray() {
        #expect(TabGraySelection.red == 53)
        #expect(TabGraySelection.green == 53)
        #expect(TabGraySelection.blue == 55)
        #expect(TabGraySelection.selectedIconOpacity == 1)
        #expect(TabGraySelection.restingIconOpacity == 0.78)
    }

    @Test func musicAndTheLastFourWearThatGrayWhenSelected() {
        #expect(TabGraySelection.lastFour.count == 4)
        #expect(Set(TabGraySelection.lastFour).count == 4)
        #expect(!TabGraySelection.lastFour.contains(TabGraySelection.music))
        #expect(TabGraySelection.musicAndLastFour == ["music", "today", "calendar", "todo", "weather"])
        for tab in TabGraySelection.musicAndLastFour {
            #expect(TabGraySelection.wearsHomePill(tab: tab, selected: true))
            #expect(TabGraySelection.iconOpacity(selected: true) == TabGraySelection.selectedIconOpacity)
        }
    }

    @Test func anUnselectedOrOtherIconDoesNotWearIt() {
        for tab in TabGraySelection.musicAndLastFour {
            #expect(!TabGraySelection.wearsHomePill(tab: tab, selected: false))
        }
        #expect(!TabGraySelection.wearsHomePill(tab: "home", selected: true))
        #expect(!TabGraySelection.wearsHomePill(tab: "chat", selected: true))
        #expect(!TabGraySelection.wearsHomePill(tab: "scribe", selected: true))
        #expect(TabGraySelection.iconOpacity(selected: false) == TabGraySelection.restingIconOpacity)
    }
}
