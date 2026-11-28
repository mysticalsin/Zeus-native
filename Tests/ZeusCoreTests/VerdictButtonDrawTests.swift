import Testing
@testable import ZeusCore

struct VerdictButtonDrawTests {
    private func cards(_ plan: VerdictButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheApprovalButtonSays() {
        let open = VerdictButtonDraw.plan(kind: "Both", chat: "Shown")
        #expect(cards(open) == ["Verdict", "Kind: Both", "Chat: Shown"])
        #expect(VerdictButtonAsk.line(kind: "Away", chat: "Away") == "The approval buttons are hidden.")
        #expect(VerdictButtonAsk.line(kind: "Both", chat: "Hidden") == "The buttons say Deny and Approve. Allow this whole chat is hidden.")
        #expect(VerdictButtonAsk.line(kind: "Both", chat: "Shown") == "The buttons say Deny and Approve, and the button says Allow this whole chat.")
        #expect(VerdictButtonAsk.line(kind: "Deny", chat: "Hidden") == "The button says Deny. Approve is hidden.")
        #expect(VerdictButtonAsk.line(kind: "Plan", chat: "Hidden") == "The buttons say Edit in Terminal, Keep Planning, and Approve Plan.")
        #expect(VerdictButtonAsk.line(kind: "Wait", chat: "Hidden") == "The button says Answer in Terminal, and Send Answers is dim.")
        #expect(open.boltCaption(at: 0) == "Verdict")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Chat: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(VerdictButtonDraw.plan(kind: "Plan", chat: "Shown")) == ["Verdict", "Can't"])
        #expect(VerdictButtonAsk.line(kind: "Both", chat: "Away") == "I can't read the approval button.")
    }

    @Test func theApprovalCardAndTheAgentButtonStayOffThisAsk() {
        #expect(VerdictButtonAsk.matches("what does the approval button say"))
        #expect(VerdictButtonAsk.matches("Hey Zeus, does the approval button say approve?"))
        #expect(VerdictButtonAsk.matches("how's the approval button set"))
        #expect(VerdictButtonAsk.matches("does the approval button say allow this whole chat"))
        #expect(VerdictButtonAsk.matches("is the approval button hidden"))
        #expect(!VerdictButtonAsk.matches("is an approval waiting"))
        #expect(!VerdictButtonAsk.matches("can this whole chat be allowed"))
        #expect(!VerdictButtonAsk.matches("how is the approval card set"))
        #expect(!VerdictButtonAsk.matches("what does the default agent button say"))
    }
}
