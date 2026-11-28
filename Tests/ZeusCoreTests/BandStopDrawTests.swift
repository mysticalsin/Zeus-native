import Testing
@testable import ZeusCore

struct BandStopDrawTests {
    private func cards(_ plan: BandStopDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheEqualiserStopButtonSays() {
        let both = BandStopDraw.plan(see: "Here", word: "Both")
        #expect(cards(both) == ["Stop", "See: Here", "Word: Both"])
        #expect(BandStopAsk.line(see: "Away", word: "Hidden") == "Per-app sound has not been checked, so Try again and Open System Settings are hidden.")
        #expect(BandStopAsk.line(see: "Here", word: "Hidden") == "Per-app sound is checked, and Try again is hidden.")
        #expect(BandStopAsk.line(see: "Here", word: "Again") == "The equaliser stop button says Try again.")
        #expect(both.boltCaption(at: 0) == "Stop")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Word: Both")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(BandStopDraw.plan(see: "Away", word: "Again")) == ["Stop", "Can't"])
        #expect(BandStopAsk.line(see: "Here", word: "Gone") == "I can't read the equaliser stop button.")
    }

    @Test func theLiveStateAndTheLicenseButtonStayOffThisAsk() {
        #expect(BandStopAsk.matches("what does the equaliser stop button say"))
        #expect(BandStopAsk.matches("Hey Zeus, does the equaliser stop button say try again?"))
        #expect(BandStopAsk.matches("how's the equaliser stop button set"))
        #expect(BandStopAsk.matches("is open system settings on the equaliser"))
        #expect(!BandStopAsk.matches("what is the equaliser doing"))
        #expect(!BandStopAsk.matches("is an equaliser app playing"))
        #expect(!BandStopAsk.matches("equaliser live settings"))
        #expect(!BandStopAsk.matches("how is the equaliser row set"))
        #expect(!BandStopAsk.matches("what does the license button say"))
    }
}
