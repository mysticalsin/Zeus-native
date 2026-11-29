import Testing
@testable import ZeusCore

struct UsageCardsDrawTests {
    private func cards(_ plan: UsageCardsDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyUsageCardsAreShowingAndHowManyHaveSessions() {
        let loading = UsageCardsDraw.plan(shown: "0", week: "0")
        #expect(cards(loading) == ["Cards", "Shown: 0", "Week: 0"])
        #expect(UsageCardsAsk.line(shown: "0", week: "0") == "Usage is still loading.")
        #expect(loading.boltCaption(at: 0) == "Cards")
        #expect(loading.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Week: 0")
        #expect(loading.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(UsageCardsAsk.line(shown: "1", week: "0") == "1 usage card is showing, and it has no sessions this week.")
        #expect(UsageCardsAsk.line(shown: "1", week: "1") == "1 usage card is showing, and it has sessions this week.")
        #expect(UsageCardsAsk.line(shown: "2", week: "0") == "2 usage cards are showing, and none have sessions this week.")
        #expect(UsageCardsAsk.line(shown: "2", week: "1") == "2 usage cards are showing, and 1 has sessions this week.")
        #expect(UsageCardsAsk.line(shown: "2", week: "2") == "2 usage cards are showing, and all have sessions this week.")
        #expect(cards(UsageCardsDraw.plan(shown: "1", week: "2")) == ["Cards", "Can't"])
        #expect(UsageCardsAsk.line(shown: "100", week: "0") == "I can't read the usage cards.")
    }

    @Test func todaysTokensStayOffThisAsk() {
        #expect(UsageCardsAsk.matches("is usage still loading"))
        #expect(UsageCardsAsk.matches("Hey Zeus, how many usage cards are showing?"))
        #expect(UsageCardsAsk.matches("do any usage cards have sessions"))
        #expect(!UsageCardsAsk.matches("what is my usage"))
        #expect(!UsageCardsAsk.matches("how many tokens today"))
        #expect(!UsageCardsAsk.matches("how is the usage meter set"))
        #expect(!UsageCardsAsk.matches("is the new chat form open"))
    }
}
