import Testing
@testable import ZeusCore

struct FlingStripDrawTests {
    private func cards(_ plan: FlingStripDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheFlingStripButtonSays() {
        let looking = FlingStripDraw.plan(act: "Look", pair: "Some")
        #expect(cards(looking) == ["Strip", "Act: Look", "Pair: Some"])
        #expect(FlingStripAsk.line(act: "Away", pair: "Hidden") == "The nearby strip is not on the shelf, so Turn on and Pair are hidden.")
        #expect(FlingStripAsk.line(act: "Turn", pair: "Hidden") == "The fling strip says Turn on.")
        #expect(FlingStripAsk.line(act: "Settings", pair: "Hidden") == "The fling strip says Open Settings.")
        #expect(FlingStripAsk.line(act: "Look", pair: "None") == "Fling is looking, AirDrop is on the strip, and Pair is hidden.")
        #expect(FlingStripAsk.line(act: "Look", pair: "Some") == "Fling is looking, AirDrop is on the strip, and Pair is on a Mac.")
        #expect(looking.boltCaption(at: 0) == "Strip")
        #expect(looking.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Pair: Some")
        #expect(looking.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(FlingStripDraw.plan(act: "Turn", pair: "Some")) == ["Strip", "Can't"])
        #expect(cards(FlingStripDraw.plan(act: "Look", pair: "Hidden")) == ["Strip", "Can't"])
        #expect(FlingStripAsk.line(act: "Away", pair: "None") == "I can't read the fling strip buttons.")
    }

    @Test func theNearbyCountAndTheShelfStayOffThisAsk() {
        #expect(FlingStripAsk.matches("what does the fling strip button say"))
        #expect(FlingStripAsk.matches("Hey Zeus, is pair on a nearby mac?"))
        #expect(FlingStripAsk.matches("how's the fling strip button set"))
        #expect(FlingStripAsk.matches("is airdrop on the nearby strip"))
        #expect(!FlingStripAsk.matches("how many macs are nearby"))
        #expect(!FlingStripAsk.matches("is fling looking"))
        #expect(!FlingStripAsk.matches("is local network off for fling"))
        #expect(!FlingStripAsk.matches("is airdrop on the shelf"))
        #expect(!FlingStripAsk.matches("what does the saved meeting delete button say"))
        #expect(!FlingStripAsk.matches("what does the prompter start button say"))
    }
}
