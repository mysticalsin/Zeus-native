import Testing
@testable import ZeusCore

@Suite struct DailySideMarksTests {
    @Test func calendarWeatherAndTodoUseDistinctLogos() {
        #expect(DailySideMarks.tabs == ["calendar", "todo", "weather"])
        #expect(DailySideMarks.logo("calendar") == "calendar")
        #expect(DailySideMarks.logo("todo") == "checkmark.square.fill")
        #expect(DailySideMarks.logo("weather") == "cloud.sun.fill")
        let logos = DailySideMarks.tabs.map(DailySideMarks.logo)
        #expect(Set(logos).count == logos.count)
        #expect(logos.allSatisfy { !$0.isEmpty })
        // Home's grid, Today's horizon, Music's note, and the old shared checklist stay off this cluster.
        #expect(!logos.contains("square.grid.2x2.fill"))
        #expect(!logos.contains("sun.horizon.fill"))
        #expect(!logos.contains("music.note"))
        #expect(!logos.contains("checklist"))
        #expect(!logos.contains("list.bullet.rectangle"))
        #expect(DailySideMarks.logo("home").isEmpty)
        #expect(DailySideMarks.spacing(crowded: true) >= 8)
        #expect(DailySideMarks.selectionFill == "homePill")
    }

    @Test func rightSideIconsStaySpaced() {
        #expect(DailySideMarks.spacing(crowded: false) == 10)
        #expect(DailySideMarks.spacing(crowded: true) == 8)
        #expect(DailySideMarks.spacing(crowded: false) > DailySideMarks.spacing(crowded: true))
        #expect(DailySideMarks.clusterLead(crowded: false) == 10)
        #expect(DailySideMarks.clusterLead(crowded: true) == 6)
        #expect(DailySideMarks.iconSlot == 26)
        #expect(DailySideMarks.selectedSlot > DailySideMarks.iconSlot)
        #expect(DailySideMarks.iconPointSize == 13.5)
    }

    @Test func selectionUsesTheHomeGrayPill() {
        #expect(DailySideMarks.selectionFill == "homePill")
        #expect(DailySideMarks.homePillRed == 53.0 / 255)
        #expect(DailySideMarks.homePillGreen == 53.0 / 255)
        #expect(DailySideMarks.homePillBlue == 55.0 / 255)
        #expect(DailySideMarks.isHomePill(red: 53.0 / 255, green: 53.0 / 255, blue: 55.0 / 255))
        #expect(!DailySideMarks.isHomePill(red: 1, green: 1, blue: 1))
    }
}
