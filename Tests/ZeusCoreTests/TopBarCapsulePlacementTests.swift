import Testing
@testable import ZeusCore

@Suite struct TopBarCapsulePlacementTests {
    @Test func calendarWeatherAndTodoSitRightOfTheOneCapsule() {
        let split = TopBarCapsulePlacement.split(tabs: TopBarLayout.defaultRow, selected: .home, snapshot: false)
        #expect(split.right == [.calendar, .weather, .todo])
        #expect(split.capsule == TopBarLayout.defaultRow)
        #expect(split.inside == [.today, .music])
        for tab in split.right {
            #expect(!split.capsule.contains(tab))
            #expect(!split.inside.contains(tab))
        }
    }

    @Test func selectingARightTabDoesNotStealACapsuleSlot() {
        let long = TopBarLayout.defaultRow + [.usage, .machine]
        let split = TopBarCapsulePlacement.split(tabs: long, selected: .calendar, snapshot: false)
        #expect(split.capsule.count == GlanceTopBar.maxTabs)
        #expect(split.capsule.first == .home)
        #expect(!split.capsule.contains(.calendar))
        #expect(!split.capsule.contains(.weather))
        #expect(!split.capsule.contains(.todo))
        #expect(split.right == [.calendar, .weather, .todo])
    }

    @Test func aSavedCopyDoesNotAppearInsideTheCapsule() {
        let withCopies = TopBarLayout(tabs: TopBarLayout.defaultRow + [.calendar, .todo, .weather, .today])
        let split = TopBarCapsulePlacement.split(tabs: withCopies.tabs, selected: .todo, snapshot: false)
        #expect(split.capsule.filter { TopBarCapsulePlacement.rightOfCapsule.contains($0) }.isEmpty)
        #expect(!split.inside.contains(.today))
        #expect(split.inside == [.music])
        #expect(split.right == [.calendar, .weather, .todo])
    }

    @Test func snapshotsKeepTheSavedRowInsideTheCapsule() {
        let split = TopBarCapsulePlacement.split(tabs: [.home, .calendar, .chat], selected: .calendar, snapshot: true)
        #expect(split.right.isEmpty)
        #expect(split.inside.isEmpty)
        #expect(split.capsule == [.home, .calendar, .chat])
    }
}
