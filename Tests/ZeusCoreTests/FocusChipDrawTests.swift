import Testing
@testable import ZeusCore

struct FocusChipDrawTests {
    private func cards(_ plan: FocusChipDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whichFocusChipIsLit() {
        let going = FocusChipDraw.plan(pick: "None", round: "Going")
        #expect(cards(going) == ["Chips", "Pick: None", "Round: Going"])
        #expect(FocusChipAsk.line(pick: "Fifteen", round: "Idle") == "The 15 minute chip is lit, and focus is ready to start.")
        #expect(FocusChipAsk.line(pick: "Twenty", round: "Going") == "The 25 minute chip is lit, and a focus round is going.")
        #expect(FocusChipAsk.line(pick: "Fifty", round: "Idle") == "The 50 minute chip is lit, and focus is ready to start.")
        #expect(FocusChipAsk.line(pick: "None", round: "Going") == "No focus chip is lit, and a focus round is going.")
        #expect(FocusChipAsk.line(pick: "None", round: "Idle") == "No focus chip is lit, and focus is ready to start.")
        #expect(going.boltCaption(at: 0) == "Chips")
        #expect(going.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Round: Going")
        #expect(going.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(FocusChipDraw.plan(pick: "Ten", round: "Idle")) == ["Chips", "Can't"])
        #expect(FocusChipAsk.line(pick: "Fifteen", round: "Paused") == "I can't read the focus chips.")
    }

    @Test func theSavedLengthAndTheStartButtonStayOffThisAsk() {
        #expect(FocusChipAsk.matches("which focus chip is lit"))
        #expect(FocusChipAsk.matches("Hey Zeus, is the 25 minute focus chip lit?"))
        #expect(FocusChipAsk.matches("how's the focus chip set"))
        #expect(FocusChipAsk.matches("is no focus chip lit"))
        #expect(!FocusChipAsk.matches("how long is a focus round"))
        #expect(!FocusChipAsk.matches("what does the focus button say"))
        #expect(!FocusChipAsk.matches("is focus running"))
        #expect(!FocusChipAsk.matches("what is the focus length"))
        #expect(!FocusChipAsk.matches("is transcribe a file on the dictation page"))
        #expect(!FocusChipAsk.matches("what does the scribe notice button say"))
    }
}
