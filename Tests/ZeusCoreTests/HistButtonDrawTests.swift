import Testing
@testable import ZeusCore

struct HistButtonDrawTests {
    private func cards(_ plan: HistButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDictationHistoryButtonSays() {
        let both = HistButtonDraw.plan(save: "Dim", work: "Busy")
        #expect(cards(both) == ["Fix", "Save: Dim", "Work: Busy"])
        #expect(HistButtonAsk.line(save: "Hidden", work: "Hidden") == "Save Correction and Reprocess are hidden.")
        #expect(HistButtonAsk.line(save: "Ready", work: "Ready") == "The button says Save Correction, and the button says Reprocess.")
        #expect(HistButtonAsk.line(save: "Dim", work: "Dim") == "Save Correction is dim, and Reprocess is dim.")
        #expect(HistButtonAsk.line(save: "Ready", work: "Busy") == "The button says Save Correction, and the button says Working\u{2026}.")
        #expect(both.boltCaption(at: 0) == "Fix")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Work: Busy")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HistButtonDraw.plan(save: "Hidden", work: "Ready")) == ["Fix", "Can't"])
        #expect(HistButtonAsk.line(save: "Ready", work: "Off") == "I can't read the dictation history buttons.")
    }

    @Test func theHistoryListAndResearchStayOffThisAsk() {
        #expect(HistButtonAsk.matches("what does the dictation history button say"))
        #expect(HistButtonAsk.matches("Hey Zeus, does the dictation history button say working?"))
        #expect(HistButtonAsk.matches("how's the dictation history button set"))
        #expect(HistButtonAsk.matches("is save correction dim"))
        #expect(!HistButtonAsk.matches("how is the dictation history set"))
        #expect(!HistButtonAsk.matches("how is dictation history set"))
        #expect(!HistButtonAsk.matches("dictation history settings"))
        #expect(!HistButtonAsk.matches("what does the research button say"))
        #expect(!HistButtonAsk.matches("what does the vocabulary button say"))
    }
}
