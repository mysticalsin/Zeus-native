import Testing
@testable import ZeusCore

struct AssignButtonDrawTests {
    private func cards(_ plan: AssignButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAssignButtonSays() {
        let both = AssignButtonDraw.plan(tap: "Ready", list: "Shown")
        #expect(cards(both) == ["Assign", "Tap: Ready", "Names: Shown"])
        #expect(AssignButtonAsk.line(tap: "Away", list: "Away") == "The assign button is hidden.")
        #expect(AssignButtonAsk.line(tap: "Dim", list: "Hidden") == "The assign button is dim, and no name is listed.")
        #expect(AssignButtonAsk.line(tap: "Dim", list: "Shown") == "The assign button is dim, and a name is listed.")
        #expect(AssignButtonAsk.line(tap: "Ready", list: "Hidden") == "The button says Assign, and no name is listed.")
        #expect(AssignButtonAsk.line(tap: "Ready", list: "Shown") == "The button says Assign, and a name is listed.")
        #expect(both.boltCaption(at: 0) == "Assign")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Names: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AssignButtonDraw.plan(tap: "Away", list: "Shown")) == ["Assign", "Can't"])
        #expect(AssignButtonAsk.line(tap: "Ready", list: "Away") == "I can't read the assign button.")
    }

    @Test func theTranscriptMenuAndTheAddEventButtonStayOffThisAsk() {
        #expect(AssignButtonAsk.matches("what does the assign button say"))
        #expect(AssignButtonAsk.matches("Hey Zeus, is the assign button dim?"))
        #expect(AssignButtonAsk.matches("how's the assign button set"))
        #expect(AssignButtonAsk.matches("is a name listed on the assign picker"))
        #expect(AssignButtonAsk.matches("is the assign button hidden"))
        #expect(!AssignButtonAsk.matches("what does the transcript block button say"))
        #expect(!AssignButtonAsk.matches("is assign selected words on the transcript"))
        #expect(!AssignButtonAsk.matches("what does the add event button say"))
        #expect(!AssignButtonAsk.matches("what does the name button say"))
        #expect(!AssignButtonAsk.matches("is save name dim"))
    }
}
