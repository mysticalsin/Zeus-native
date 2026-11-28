import Testing
@testable import ZeusCore

struct RecordlyNewDrawTests {
    private func cards(_ plan: RecordlyNewDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRecordlyNewButtonSays() {
        let busy = RecordlyNewDraw.plan(see: "Here", ask: "Quiet", work: "Busy")
        #expect(cards(busy) == ["New", "See: Here", "Ask: Quiet", "Work: Busy"])
        #expect(RecordlyNewAsk.line(see: "Away", ask: "Hidden", work: "Hidden") == "Recordly is not in the editor, so New is hidden.")
        #expect(RecordlyNewAsk.line(see: "Here", ask: "Quiet", work: "Idle") == "The editor button says New.")
        #expect(RecordlyNewAsk.line(see: "Here", ask: "Quiet", work: "Busy") == "An export is running, and New is dim.")
        #expect(RecordlyNewAsk.line(see: "Here", ask: "Confirm", work: "Idle") == "The editor is asking before a new recording, and New is hidden.")
        #expect(RecordlyNewAsk.line(see: "Here", ask: "Confirm", work: "Busy") == "An export is running, and the editor is asking before a new recording.")
        #expect(busy.boltCaption(at: 0) == "New")
        #expect(busy.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Work: Busy")
        #expect(busy.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(RecordlyNewDraw.plan(see: "Away", ask: "Quiet", work: "Idle")) == ["New", "Can't"])
        #expect(cards(RecordlyNewDraw.plan(see: "Here", ask: "Hidden", work: "Idle")) == ["New", "Can't"])
        #expect(RecordlyNewAsk.line(see: "Here", ask: "Quiet", work: "Hidden") == "I can't read the Recordly New button.")
    }

    @Test func theSavedClipAndTheExportStayOffThisAsk() {
        #expect(RecordlyNewAsk.matches("what does the recordly new button say"))
        #expect(RecordlyNewAsk.matches("Hey Zeus, is recordly asking before a new recording?"))
        #expect(RecordlyNewAsk.matches("how's the recordly new button set"))
        #expect(RecordlyNewAsk.matches("is the recordly new button dim"))
        #expect(!RecordlyNewAsk.matches("how many zoom regions are on the saved clip"))
        #expect(!RecordlyNewAsk.matches("is recordly in the editor"))
        #expect(!RecordlyNewAsk.matches("how is recordly export set"))
        #expect(!RecordlyNewAsk.matches("what does the recordly button say"))
        #expect(!RecordlyNewAsk.matches("how many apps are frozen for keep awake"))
        #expect(!RecordlyNewAsk.matches("which routine engine is saved"))
    }
}
