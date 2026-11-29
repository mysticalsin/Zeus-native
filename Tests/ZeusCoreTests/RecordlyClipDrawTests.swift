import Testing
@testable import ZeusCore

struct RecordlyClipDrawTests {
    private func cards(_ plan: RecordlyClipDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyZoomRegionsAreOnTheSavedClip() {
        let saved = RecordlyClipDraw.plan(see: "Here", zoom: "3", note: "Both")
        #expect(cards(saved) == ["Clip", "See: Here", "Zoom: 3", "Note: Both"])
        #expect(RecordlyClipAsk.line(see: "Away", zoom: "Hidden", note: "Hidden") == "Recordly is not in the editor, so the saved clip is hidden.")
        #expect(RecordlyClipAsk.line(see: "Here", zoom: "None", note: "None") == "The saved clip has no zoom regions, and there is no editor warning.")
        #expect(RecordlyClipAsk.line(see: "Here", zoom: "1", note: "Save") == "The saved clip has 1 zoom region, and the save warning is up.")
        #expect(RecordlyClipAsk.line(see: "Here", zoom: "3", note: "None") == "The saved clip has 3 zoom regions, and there is no editor warning.")
        #expect(RecordlyClipAsk.line(see: "Here", zoom: "Missing", note: "Recover") == "The saved clip has no project, and a recovery note is up.")
        #expect(RecordlyClipAsk.line(see: "Here", zoom: "2", note: "Both") == "The saved clip has 2 zoom regions, and a save warning and a recovery note are up.")
        #expect(saved.boltCaption(at: 0) == "Clip")
        #expect(saved.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Note: Both")
        #expect(saved.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(RecordlyClipDraw.plan(see: "Away", zoom: "1", note: "Hidden")) == ["Clip", "Can't"])
        #expect(cards(RecordlyClipDraw.plan(see: "Here", zoom: "0", note: "None")) == ["Clip", "Can't"])
        #expect(RecordlyClipAsk.line(see: "Here", zoom: "100", note: "None") == "I can't read the saved clip.")
    }

    @Test func theRecordlyScreenAndTheExportStayOffThisAsk() {
        #expect(RecordlyClipAsk.matches("how many zoom regions are on the saved clip"))
        #expect(RecordlyClipAsk.matches("Hey Zeus, does the recordly editor have a warning?"))
        #expect(RecordlyClipAsk.matches("how's the saved clip set"))
        #expect(RecordlyClipAsk.matches("is a recordly recovery note up"))
        #expect(!RecordlyClipAsk.matches("is recordly in the editor"))
        #expect(!RecordlyClipAsk.matches("which recordly screen is open"))
        #expect(!RecordlyClipAsk.matches("how is recordly export set"))
        #expect(!RecordlyClipAsk.matches("what does the system audio chip say"))
        #expect(!RecordlyClipAsk.matches("what does the continuity button say"))
        #expect(!RecordlyClipAsk.matches("which equaliser preset is saved"))
    }
}
