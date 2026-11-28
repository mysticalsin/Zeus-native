import Testing
@testable import ZeusCore

struct CountCardDrawTests {
    private func cards(_ plan: CountCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheCountdownCardSays() {
        let ahead = CountCardDraw.plan(see: "Ready", when: "Ahead", count: "12")
        #expect(cards(ahead) == ["Count", "See: Ready", "When: Ahead", "Count: 12"])
        #expect(CountCardAsk.line(see: "Off", when: "Hidden", count: "Hidden") == "The countdown card is not on Home.")
        #expect(CountCardAsk.line(see: "Empty", when: "Hidden", count: "Hidden") == "The countdown card is on Home, and no date is set.")
        #expect(CountCardAsk.line(see: "Ready", when: "Today", count: "0") == "The countdown card says today.")
        #expect(CountCardAsk.line(see: "Ready", when: "Ahead", count: "1") == "The countdown card says 1 day to go.")
        #expect(CountCardAsk.line(see: "Ready", when: "Ahead", count: "12") == "The countdown card says 12 days to go.")
        #expect(CountCardAsk.line(see: "Ready", when: "Ago", count: "1") == "The countdown card says 1 day ago.")
        #expect(CountCardAsk.line(see: "Ready", when: "Ago", count: "3") == "The countdown card says 3 days ago.")
        #expect(ahead.boltCaption(at: 0) == "Count")
        #expect(ahead.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Count: 12")
        #expect(ahead.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(CountCardDraw.plan(see: "Ready", when: "Today", count: "2")) == ["Count", "Can't"])
        #expect(cards(CountCardDraw.plan(see: "Empty", when: "Ahead", count: "1")) == ["Count", "Can't"])
        #expect(CountCardAsk.line(see: "Ready", when: "Ahead", count: "10000") == "I can't read the countdown card.")
    }

    @Test func namingTheCountdownStaysOffThisAsk() {
        #expect(CountCardAsk.matches("is the countdown card on home"))
        #expect(CountCardAsk.matches("Hey Zeus, is a countdown date set?"))
        #expect(CountCardAsk.matches("how's the countdown card set"))
        #expect(CountCardAsk.matches("how many days does the countdown card say"))
        #expect(!CountCardAsk.matches("what is the countdown"))
        #expect(!CountCardAsk.matches("how many days left"))
        #expect(!CountCardAsk.matches("days left"))
        #expect(!CountCardAsk.matches("what does the battery card say"))
        #expect(!CountCardAsk.matches("what does the weather card say"))
        #expect(!CountCardAsk.matches("countdown"))
    }
}
