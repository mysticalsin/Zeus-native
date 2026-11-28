import Testing
@testable import ZeusCore

struct RecordlyGoDrawTests {
    private func cards(_ plan: RecordlyGoDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRecordlyExportButtonSays() {
        let finder = RecordlyGoDraw.plan(work: "Dim", file: "Finder")
        #expect(cards(finder) == ["Go", "Work: Dim", "File: Finder"])
        #expect(RecordlyGoAsk.line(work: "Away", file: "Hidden") == "Recordly is not in the editor, so Export and Show in Finder are hidden.")
        #expect(RecordlyGoAsk.line(work: "Ready", file: "Hidden") == "The button says Export.")
        #expect(RecordlyGoAsk.line(work: "Dim", file: "Finder") == "The button says Export, and it is dim, and Show in Finder is on the page.")
        #expect(RecordlyGoAsk.line(work: "Cancel", file: "Hidden") == "The button says Cancel.")
        #expect(finder.boltCaption(at: 0) == "Go")
        #expect(finder.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "File: Finder")
        #expect(finder.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RecordlyGoDraw.plan(work: "Cancel", file: "Finder")) == ["Go", "Can't"])
        #expect(RecordlyGoAsk.line(work: "Ready", file: "Gone") == "I can't read the Recordly export button.")
    }

    @Test func theExportSettingsAndNewStayOffThisAsk() {
        #expect(RecordlyGoAsk.matches("what does the recordly export button say"))
        #expect(RecordlyGoAsk.matches("Hey Zeus, is the recordly export button dim?"))
        #expect(RecordlyGoAsk.matches("how's the recordly export button set"))
        #expect(RecordlyGoAsk.matches("is cancel on the recordly export"))
        #expect(!RecordlyGoAsk.matches("how is recordly export set"))
        #expect(!RecordlyGoAsk.matches("recordly export settings"))
        #expect(!RecordlyGoAsk.matches("what is the recordly size"))
        #expect(!RecordlyGoAsk.matches("what does the recordly new button say"))
        #expect(!RecordlyGoAsk.matches("is an export running in the editor"))
        #expect(!RecordlyGoAsk.matches("which tiling key button is checked"))
    }
}
