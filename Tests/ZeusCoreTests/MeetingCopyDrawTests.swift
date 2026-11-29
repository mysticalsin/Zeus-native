import Testing
@testable import ZeusCore

struct MeetingCopyDrawTests {
    private func cards(_ plan: MeetingCopyDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMeetingCopyButtonSays() {
        let mixed = MeetingCopyDraw.plan(copy: "Shown", box: "Mixed")
        #expect(cards(mixed) == ["Copy", "Line: Shown", "Box: Mixed"])
        #expect(MeetingCopyAsk.line(copy: "Away", box: "Hidden") == "No saved meeting is open, so Copy and the action boxes are hidden.")
        #expect(MeetingCopyAsk.line(copy: "Hidden", box: "None") == "The transcript is empty, so Copy is hidden, and there are no action boxes.")
        #expect(MeetingCopyAsk.line(copy: "Shown", box: "Open") == "The button says Copy, and every action box is open.")
        #expect(MeetingCopyAsk.line(copy: "Shown", box: "Done") == "The button says Copy, and every action box is done.")
        #expect(mixed.boltCaption(at: 0) == "Copy")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Box: Mixed")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MeetingCopyDraw.plan(copy: "Away", box: "Open")) == ["Copy", "Can't"])
        #expect(MeetingCopyAsk.line(copy: "Shown", box: "Gone") == "I can't read the meeting copy button.")
    }

    @Test func theDecisionCountAndTheChatMenuStayOffThisAsk() {
        #expect(MeetingCopyAsk.matches("what does the meeting copy button say"))
        #expect(MeetingCopyAsk.matches("Hey Zeus, is copy on the meeting transcript?"))
        #expect(MeetingCopyAsk.matches("how's the meeting copy button set"))
        #expect(MeetingCopyAsk.matches("is an action box still open"))
        #expect(!MeetingCopyAsk.matches("how many meeting action items"))
        #expect(!MeetingCopyAsk.matches("how many meeting decisions"))
        #expect(!MeetingCopyAsk.matches("what does the saved meeting delete button say"))
        #expect(!MeetingCopyAsk.matches("is a speaker name waiting to be confirmed"))
        #expect(!MeetingCopyAsk.matches("what does a chat message menu say"))
        #expect(!MeetingCopyAsk.matches("what does the mute button say"))
    }
}
