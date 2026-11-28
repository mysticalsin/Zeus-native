import Testing
@testable import ZeusCore

struct ScribeDeleteDrawTests {
    private func cards(_ plan: ScribeDeleteDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSavedMeetingDeleteButtonSays() {
        let asking = ScribeDeleteDraw.plan(see: "Open", ask: "Confirm", note: "Waiting")
        #expect(cards(asking) == ["Delete", "See: Open", "Ask: Confirm", "Note: Waiting"])
        #expect(ScribeDeleteAsk.line(see: "Away", ask: "Hidden", note: "Hidden") == "No saved meeting is open, so Delete and Keep are hidden.")
        #expect(ScribeDeleteAsk.line(see: "Open", ask: "Ready", note: "Clear") == "The button says Delete permanently, and Keep is hidden.")
        #expect(ScribeDeleteAsk.line(see: "Open", ask: "Ready", note: "Waiting") == "The button says Delete permanently, and Keep is hidden, and a meeting note is waiting.")
        #expect(ScribeDeleteAsk.line(see: "Open", ask: "Confirm", note: "Clear") == "The buttons say Delete permanently and Keep.")
        #expect(ScribeDeleteAsk.line(see: "Open", ask: "Confirm", note: "Waiting") == "The buttons say Delete permanently and Keep, and a meeting note is waiting.")
        #expect(asking.boltCaption(at: 0) == "Delete")
        #expect(asking.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Note: Waiting")
        #expect(asking.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ScribeDeleteDraw.plan(see: "Away", ask: "Confirm", note: "Hidden")) == ["Delete", "Can't"])
        #expect(cards(ScribeDeleteDraw.plan(see: "Open", ask: "Hidden", note: "Clear")) == ["Delete", "Can't"])
        #expect(ScribeDeleteAsk.line(see: "Open", ask: "Ready", note: "Hidden") == "I can't read the saved meeting delete button.")
    }

    @Test func theStorageNoticeAndTheSpeakerListStayOffThisAsk() {
        #expect(ScribeDeleteAsk.matches("what does the saved meeting delete button say"))
        #expect(ScribeDeleteAsk.matches("Hey Zeus, is keep on the saved meeting?"))
        #expect(ScribeDeleteAsk.matches("how's the saved meeting delete set"))
        #expect(ScribeDeleteAsk.matches("is scribe asking before a permanent delete"))
        #expect(!ScribeDeleteAsk.matches("what does the scribe notice button say"))
        #expect(!ScribeDeleteAsk.matches("is scribe asking before a discard"))
        #expect(!ScribeDeleteAsk.matches("does the scribe notice say keep meeting"))
        #expect(!ScribeDeleteAsk.matches("is a speaker name waiting to be confirmed"))
        #expect(!ScribeDeleteAsk.matches("what does the prompter start button say"))
        #expect(!ScribeDeleteAsk.matches("is an equaliser app playing"))
    }
}
