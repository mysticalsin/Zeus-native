import Testing
@testable import ZeusCore

struct DoseButtonDrawTests {
    private func cards(_ plan: DoseButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDictationPillButtonSays() {
        let open = DoseButtonDraw.plan(see: "Up", mark: "Live")
        #expect(cards(open) == ["Dose", "See: Up", "Mark: Live"])
        #expect(DoseButtonAsk.line(see: "Away", mark: "Away") == "The dictation pill is hidden, so Cancel and Finish are hidden.")
        #expect(DoseButtonAsk.line(see: "Up", mark: "Live") == "The buttons say Cancel and Finish.")
        #expect(DoseButtonAsk.line(see: "Up", mark: "Spin") == "The dictation pill says Transcribing, and Cancel and Finish are hidden.")
        #expect(DoseButtonAsk.line(see: "Up", mark: "Write") == "The dictation pill says Writing, and Cancel and Finish are hidden.")
        #expect(DoseButtonAsk.line(see: "Up", mark: "Done") == "The dictation pill says Written, and Cancel and Finish are hidden.")
        #expect(DoseButtonAsk.line(see: "Up", mark: "Fail") == "The dictation pill says it failed, and Cancel and Finish are hidden.")
        #expect(open.boltCaption(at: 0) == "Dose")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Mark: Live")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DoseButtonDraw.plan(see: "Away", mark: "Live")) == ["Dose", "Can't"])
        #expect(DoseButtonAsk.line(see: "Up", mark: "Away") == "I can't read the dictation pill button.")
    }

    @Test func dictationListeningAndThePanelStayOffThisAsk() {
        #expect(DoseButtonAsk.matches("what does the dictation pill button say"))
        #expect(DoseButtonAsk.matches("Hey Zeus, does the dictation pill button say finish?"))
        #expect(DoseButtonAsk.matches("how's the dictation pill button set"))
        #expect(DoseButtonAsk.matches("is cancel on the dictation pill"))
        #expect(DoseButtonAsk.matches("is the dictation pill button hidden"))
        #expect(!DoseButtonAsk.matches("is dictation listening"))
        #expect(!DoseButtonAsk.matches("is dictation on"))
        #expect(!DoseButtonAsk.matches("how is recording set"))
        #expect(!DoseButtonAsk.matches("is the recorder on"))
        #expect(!DoseButtonAsk.matches("what does the claude panel button say"))
        #expect(!DoseButtonAsk.matches("what does the validate button say"))
    }
}
