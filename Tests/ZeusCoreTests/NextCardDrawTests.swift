import Testing
@testable import ZeusCore

struct NextCardDrawTests {
    private func cards(_ plan: NextCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheNextEventCardIsWaiting() {
        let ahead = NextCardDraw.plan(see: "Waiting", when: "Ahead")
        #expect(cards(ahead) == ["Next", "See: Waiting", "When: Ahead"])
        #expect(NextCardAsk.line(see: "Waiting", when: "Ahead") == "An event is on the next card, and it has not started.")
        #expect(NextCardAsk.line(see: "Waiting", when: "Now") == "An event is on the next card, and it has started.")
        #expect(NextCardAsk.line(see: "Clear", when: "Hidden") == "The next event card is up, and nothing is waiting.")
        #expect(NextCardAsk.line(see: "Off", when: "Hidden") == "The next event card is not on Home.")
        #expect(ahead.boltCaption(at: 0) == "Next")
        #expect(ahead.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "When: Ahead")
        #expect(ahead.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(NextCardDraw.plan(see: "Clear", when: "Now")) == ["Next", "Can't"])
        #expect(cards(NextCardDraw.plan(see: "Waiting", when: "Hidden")) == ["Next", "Can't"])
        #expect(cards(NextCardDraw.plan(see: "Off", when: "Ahead")) == ["Next", "Can't"])
        #expect(NextCardAsk.line(see: "Waiting", when: "Later") == "I can't read the next event card.")
    }

    @Test func namingTheEventStaysOffThisAsk() {
        #expect(NextCardAsk.matches("is anything waiting on the next card"))
        #expect(NextCardAsk.matches("Hey Zeus, is the next event card on home?"))
        #expect(NextCardAsk.matches("how's the next event card set"))
        #expect(NextCardAsk.matches("has the event on the next card started"))
        #expect(!NextCardAsk.matches("what is next"))
        #expect(!NextCardAsk.matches("next event"))
        #expect(!NextCardAsk.matches("what is my next event"))
        #expect(!NextCardAsk.matches("how many events are coming up"))
        #expect(!NextCardAsk.matches("is the month card on home"))
        #expect(!NextCardAsk.matches("does it feel warmer than the air"))
        #expect(!NextCardAsk.matches("is a new reminder typed"))
    }
}
