import Testing
@testable import ZeusCore

struct ForgetButtonDrawTests {
    private func cards(_ plan: ForgetButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheForgetMeetingButtonSays() {
        let open = ForgetButtonDraw.plan(meet: "Shown", ask: "Shown")
        #expect(cards(open) == ["Recall", "Meet: Shown", "Ask: Shown"])
        #expect(ForgetButtonAsk.line(meet: "Away", ask: "Away") == "The forget meeting buttons are hidden.")
        #expect(ForgetButtonAsk.line(meet: "Hidden", ask: "Hidden") == "Forget this meeting is hidden, and Cancel is hidden.")
        #expect(ForgetButtonAsk.line(meet: "Shown", ask: "Hidden") == "The button says Forget this meeting. Cancel is hidden.")
        #expect(ForgetButtonAsk.line(meet: "Hidden", ask: "Shown") == "Forget this meeting is hidden. The buttons say Forget and Cancel.")
        #expect(ForgetButtonAsk.line(meet: "Shown", ask: "Shown") == "The button says Forget this meeting. The buttons say Forget and Cancel.")
        #expect(open.boltCaption(at: 0) == "Recall")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Ask: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ForgetButtonDraw.plan(meet: "Away", ask: "Shown")) == ["Recall", "Can't"])
        #expect(ForgetButtonAsk.line(meet: "Shown", ask: "Away") == "I can't read the forget meeting button.")
    }

    @Test func theMemoryPageAndTheInstallRowStayOffThisAsk() {
        #expect(ForgetButtonAsk.matches("what does the forget meeting button say"))
        #expect(ForgetButtonAsk.matches("Hey Zeus, does the forget meeting button say forget this meeting?"))
        #expect(ForgetButtonAsk.matches("how's the forget meeting button set"))
        #expect(ForgetButtonAsk.matches("does the forget meeting button say cancel"))
        #expect(ForgetButtonAsk.matches("is the forget meeting button hidden"))
        #expect(!ForgetButtonAsk.matches("what does the memory page button say"))
        #expect(!ForgetButtonAsk.matches("what does the install row button say"))
        #expect(!ForgetButtonAsk.matches("what does the graph view button say"))
        #expect(!ForgetButtonAsk.matches("what does the connection button say"))
    }
}
