import Testing
@testable import ZeusCore

struct ZoneDayDrawTests {
    private func cards(_ plan: ZoneDayDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAWorldClockCityIsADayAhead() {
        let split = ZoneDayDraw.plan(see: "On", rows: "3", shift: "Mixed")
        #expect(cards(split) == ["Zones", "See: On", "Rows: 3", "Shift: Mixed"])
        #expect(ZoneDayAsk.line(see: "Off", rows: "Hidden", shift: "Hidden") == "The world clock card is not on Home.")
        #expect(ZoneDayAsk.line(see: "On", rows: "1", shift: "Same") == "The world clock card has 1 city, and it is on today.")
        #expect(ZoneDayAsk.line(see: "On", rows: "3", shift: "Same") == "The world clock card has 3 cities, and they are all on today.")
        #expect(ZoneDayAsk.line(see: "On", rows: "3", shift: "Ahead") == "The world clock card has 3 cities, and at least one is a day ahead.")
        #expect(ZoneDayAsk.line(see: "On", rows: "2", shift: "Behind") == "The world clock card has 2 cities, and at least one is a day behind.")
        #expect(ZoneDayAsk.line(see: "On", rows: "3", shift: "Mixed") == "The world clock card has 3 cities, and the days are split.")
        #expect(split.boltCaption(at: 0) == "Zones")
        #expect(split.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Shift: Mixed")
        #expect(split.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ZoneDayDraw.plan(see: "On", rows: "1", shift: "Mixed")) == ["Zones", "Can't"])
        #expect(cards(ZoneDayDraw.plan(see: "Off", rows: "3", shift: "Same")) == ["Zones", "Can't"])
        #expect(ZoneDayAsk.line(see: "On", rows: "4", shift: "Same") == "I can't read the world clock days.")
    }

    @Test func theCityNamesStayOffThisAsk() {
        #expect(ZoneDayAsk.matches("is a world clock city a day ahead"))
        #expect(ZoneDayAsk.matches("Hey Zeus, is the world clock card on home?"))
        #expect(ZoneDayAsk.matches("how's the world clock day row set"))
        #expect(ZoneDayAsk.matches("are the world clock days split"))
        #expect(!ZoneDayAsk.matches("how many world clock cities"))
        #expect(!ZoneDayAsk.matches("what time is it"))
        #expect(!ZoneDayAsk.matches("what time is it in tokyo"))
        #expect(!ZoneDayAsk.matches("which clock face is on home"))
        #expect(!ZoneDayAsk.matches("is an approval waiting"))
        #expect(!ZoneDayAsk.matches("what does the agents card say"))
    }
}
