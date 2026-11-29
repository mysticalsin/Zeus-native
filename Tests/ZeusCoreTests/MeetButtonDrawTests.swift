import Testing
@testable import ZeusCore

struct MeetButtonDrawTests {
    private func cards(_ plan: MeetButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMeetingEndButtonSays() {
        let both = MeetButtonDraw.plan(end: "Dim", other: "Keep")
        #expect(cards(both) == ["Meet", "End: Dim", "Other: Keep"])
        #expect(MeetButtonAsk.line(end: "Hidden", other: "Hidden") == "The meeting end buttons are hidden.")
        #expect(MeetButtonAsk.line(end: "Ready", other: "Keep") == "The buttons say End meeting now and Keep recording.")
        #expect(MeetButtonAsk.line(end: "Dim", other: "Keep") == "End meeting now and Keep recording are dim.")
        #expect(MeetButtonAsk.line(end: "Hidden", other: "Retry") == "End meeting now is hidden, and the button says Retry save.")
        #expect(MeetButtonAsk.line(end: "Hidden", other: "Notes") == "End meeting now is hidden, and the button says Open notes.")
        #expect(both.boltCaption(at: 0) == "Meet")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Other: Keep")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MeetButtonDraw.plan(end: "Ready", other: "Retry")) == ["Meet", "Can't"])
        #expect(MeetButtonAsk.line(end: "Dim", other: "Notes") == "I can't read the meeting end buttons.")
    }

    @Test func theNotesAndTheRoutineStayOffThisAsk() {
        #expect(MeetButtonAsk.matches("what does the meeting end button say"))
        #expect(MeetButtonAsk.matches("Hey Zeus, does the meeting end button say keep recording?"))
        #expect(MeetButtonAsk.matches("how's the meeting end button set"))
        #expect(MeetButtonAsk.matches("does the meeting window say open notes"))
        #expect(!MeetButtonAsk.matches("how are the meeting notes set"))
        #expect(!MeetButtonAsk.matches("what does the routine button say"))
        #expect(!MeetButtonAsk.matches("what does the explanation retry button say"))
        #expect(!MeetButtonAsk.matches("is restore small voices on the scribe page"))
        #expect(!MeetButtonAsk.matches("what does the scribe notice button say"))
    }
}
