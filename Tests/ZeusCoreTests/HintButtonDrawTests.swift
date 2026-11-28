import Testing
@testable import ZeusCore

struct HintButtonDrawTests {
    private func cards(_ plan: HintButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMacVoiceButtonSays() {
        let open = HintButtonDraw.plan(need: "Yes", note: "Open")
        #expect(cards(open) == ["Hint", "Need: Yes", "Note: Open"])
        #expect(HintButtonAsk.line(need: "Yes", note: "Open") == "The buttons say Open Spoken Content and Dismiss.")
        #expect(HintButtonAsk.line(need: "Yes", note: "Shut") == "A better Mac voice is needed, and the note was dismissed, so those buttons are hidden.")
        #expect(HintButtonAsk.line(need: "No", note: "Open") == "A better Mac voice is not needed, so those buttons are hidden.")
        #expect(HintButtonAsk.line(need: "No", note: "Shut") == "A better Mac voice is not needed, and the note was dismissed, so those buttons are hidden.")
        #expect(open.boltCaption(at: 0) == "Hint")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Note: Open")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HintButtonDraw.plan(need: "Gone", note: "Open")) == ["Hint", "Can't"])
        #expect(HintButtonAsk.line(need: "Yes", note: "Away") == "I can't read the Mac voice buttons.")
    }

    @Test func theChosenVoiceAndTheNewChatStayOffThisAsk() {
        #expect(HintButtonAsk.matches("what does the mac voice button say"))
        #expect(HintButtonAsk.matches("Hey Zeus, does the mac voice button say open spoken content?"))
        #expect(HintButtonAsk.matches("how's the mac voice button set"))
        #expect(HintButtonAsk.matches("is the mac voice note dismissed"))
        #expect(!HintButtonAsk.matches("which voice"))
        #expect(!HintButtonAsk.matches("what does the test voice button say"))
        #expect(!HintButtonAsk.matches("what does the elevenlabs key button say"))
        #expect(!HintButtonAsk.matches("what does the new chat start button say"))
        #expect(!HintButtonAsk.matches("what does the enroll button say"))
    }
}
