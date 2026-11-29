import Testing
@testable import ZeusCore

struct ClosedWingDrawTests {
    private func cards(_ plan: ClosedWingDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheClosedWingsAreShowing() {
        let both = ClosedWingDraw.plan(see: "On", kind: "Recordly", mate: "Both")
        #expect(cards(both) == ["Wings", "See: On", "Kind: Recordly", "Mate: Both"])
        #expect(ClosedWingAsk.line(see: "Off", kind: "Hidden", mate: "Hidden") == "The closed wings are empty.")
        #expect(ClosedWingAsk.line(see: "On", kind: "Recordly", mate: "Solo") == "The closed wings are Recordly.")
        #expect(ClosedWingAsk.line(see: "On", kind: "Recordly", mate: "Both") == "The closed wings are Recordly, and Scribe is on the other side.")
        #expect(ClosedWingAsk.line(see: "On", kind: "Scribe", mate: "Solo") == "The closed wings are Scribe.")
        #expect(ClosedWingAsk.line(see: "On", kind: "Feedback", mate: "Solo") == "The closed wings are a recording notice.")
        #expect(ClosedWingAsk.line(see: "On", kind: "Cue", mate: "Solo") == "The closed wings are a cue.")
        #expect(ClosedWingAsk.line(see: "On", kind: "Music", mate: "Solo") == "The closed wings are music.")
        #expect(both.boltCaption(at: 0) == "Wings")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Mate: Both")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ClosedWingDraw.plan(see: "On", kind: "Scribe", mate: "Both")) == ["Wings", "Can't"])
        #expect(cards(ClosedWingDraw.plan(see: "Off", kind: "Music", mate: "Solo")) == ["Wings", "Can't"])
        #expect(ClosedWingAsk.line(see: "On", kind: "Timer", mate: "Solo") == "I can't read the closed wings.")
    }

    @Test func aLiveRecordingCountStaysOffThisAsk() {
        #expect(ClosedWingAsk.matches("what are the closed wings showing"))
        #expect(ClosedWingAsk.matches("Hey Zeus, are the closed wings empty?"))
        #expect(ClosedWingAsk.matches("how's the closed wing set"))
        #expect(ClosedWingAsk.matches("is recordly on the closed wings"))
        #expect(!ClosedWingAsk.matches("is scribe recording"))
        #expect(!ClosedWingAsk.matches("is recordly recording"))
        #expect(!ClosedWingAsk.matches("what stage is scribe on"))
        #expect(!ClosedWingAsk.matches("which tab is open"))
        #expect(!ClosedWingAsk.matches("is the notch open"))
        #expect(!ClosedWingAsk.matches("is there a to-do warning"))
    }
}
