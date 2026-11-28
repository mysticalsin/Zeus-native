import Testing
@testable import ZeusCore

struct CuePlayDrawTests {
    private func cards(_ plan: CuePlayDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheCuePlayButtonSays() {
        let open = CuePlayDraw.plan(cue: "Ready", voice: "Dim")
        #expect(cards(open) == ["Cue", "Cue: Ready", "Voice: Dim"])
        #expect(CuePlayAsk.line(cue: "Away", voice: "Away") == "The cue play buttons are hidden.")
        #expect(CuePlayAsk.line(cue: "Ready", voice: "Dim") == "The cue buttons say Play, and the voice cue buttons are dim.")
        #expect(CuePlayAsk.line(cue: "Ready", voice: "Ready") == "The cue buttons say Play, and the voice cue buttons say Play.")
        #expect(open.boltCaption(at: 0) == "Cue")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Voice: Dim")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(CuePlayDraw.plan(cue: "Ready", voice: "Away")) == ["Cue", "Can't"])
        #expect(CuePlayAsk.line(cue: "Away", voice: "Dim") == "I can't read the cue play button.")
    }

    @Test func theCueNamesAndTheChimeStayOffThisAsk() {
        #expect(CuePlayAsk.matches("what does the cue play button say"))
        #expect(CuePlayAsk.matches("Hey Zeus, does the cue play button say play?"))
        #expect(CuePlayAsk.matches("how's the cue play button set"))
        #expect(CuePlayAsk.matches("is the voice cue play button dim"))
        #expect(CuePlayAsk.matches("is the cue play button hidden"))
        #expect(!CuePlayAsk.matches("what are the cue sounds"))
        #expect(!CuePlayAsk.matches("what does the chime button say"))
        #expect(!CuePlayAsk.matches("does the chime button say play"))
        #expect(!CuePlayAsk.matches("what does the calendar allow button say"))
    }
}
