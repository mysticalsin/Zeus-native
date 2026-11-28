import Testing
@testable import ZeusCore

struct WorldClockCardDrawTests {
    private func cards(_ plan: WorldClockCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyWorldClockCitiesAndWhetherTheCardShowsThem() {
        let three = WorldClockCardDraw.plan(count: "3", list: "All")
        #expect(cards(three) == ["Cities", "Count: 3", "List: All"])
        #expect(WorldClockCardAsk.line(count: "3", list: "All") == "3 world clock cities are saved, and the card shows all of them.")
        #expect(three.boltCaption(at: 0) == "Cities")
        #expect(three.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "List: All")
        #expect(three.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(WorldClockCardAsk.line(count: "0", list: "All") == "No world clock cities are saved.")
        #expect(WorldClockCardAsk.line(count: "1", list: "All") == "1 world clock city is saved, and the card shows it.")
        #expect(WorldClockCardAsk.line(count: "5", list: "Some") == "5 world clock cities are saved, and the card shows 3 of them.")
        #expect(cards(WorldClockCardDraw.plan(count: "5", list: "All")) == ["Cities", "Can't"])
        #expect(cards(WorldClockCardDraw.plan(count: "2", list: "Some")) == ["Cities", "Can't"])
        #expect(WorldClockCardAsk.line(count: "100", list: "Some") == "I can't read the world clock card.")
    }

    @Test func theCityTimesStayOffThisAsk() {
        #expect(WorldClockCardAsk.matches("how many world clock cities"))
        #expect(WorldClockCardAsk.matches("Hey Zeus, does the world clock card show every city?"))
        #expect(WorldClockCardAsk.matches("how many cities are on the world clock"))
        #expect(!WorldClockCardAsk.matches("how is the world clock set"))
        #expect(!WorldClockCardAsk.matches("which world clock cities"))
        #expect(!WorldClockCardAsk.matches("what time is it"))
        #expect(!WorldClockCardAsk.matches("how far through the track"))
        #expect(!WorldClockCardAsk.matches("how many meeting decisions"))
    }
}
