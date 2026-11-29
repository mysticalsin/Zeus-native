import Testing
@testable import ZeusCore

struct ExportChipDrawTests {
    private func cards(_ plan: ExportChipDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheExportChipSays() {
        let open = ExportChipDraw.plan(press: "Dim", follow: "On")
        #expect(cards(open) == ["Zoom", "Press: Dim", "Follow: On"])
        #expect(ExportChipAsk.line(press: "Away", follow: "Away") == "The export chips are hidden.")
        #expect(ExportChipAsk.line(press: "Hidden", follow: "Hidden") == "The export options are closed, so the chips are hidden.")
        #expect(ExportChipAsk.line(press: "Ready", follow: "Off") == "The export chips can be pressed. Follow while zoomed is off.")
        #expect(ExportChipAsk.line(press: "Ready", follow: "On") == "The export chips can be pressed. Follow while zoomed is on.")
        #expect(ExportChipAsk.line(press: "Dim", follow: "Off") == "The export chips are dim. Follow while zoomed is off.")
        #expect(ExportChipAsk.line(press: "Dim", follow: "On") == "The export chips are dim. Follow while zoomed is on.")
        #expect(open.boltCaption(at: 0) == "Zoom")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Follow: On")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ExportChipDraw.plan(press: "Ready", follow: "Hidden")) == ["Zoom", "Can't"])
        #expect(ExportChipAsk.line(press: "Dim", follow: "Away") == "I can't read the export chip.")
    }

    @Test func theExportButtonAndTheSavedSettingsStayOffThisAsk() {
        #expect(ExportChipAsk.matches("what does the export chip say"))
        #expect(ExportChipAsk.matches("Hey Zeus, is the export chip dim?"))
        #expect(ExportChipAsk.matches("how's the export chip button set"))
        #expect(ExportChipAsk.matches("does the export chip say follow while zoomed"))
        #expect(ExportChipAsk.matches("is follow while zoomed off"))
        #expect(!ExportChipAsk.matches("how is recordly export set"))
        #expect(!ExportChipAsk.matches("what does the recordly export button say"))
        #expect(!ExportChipAsk.matches("does recordly follow the cursor"))
        #expect(!ExportChipAsk.matches("what does the system audio chip say"))
        #expect(!ExportChipAsk.matches("what does the agent connect button say"))
    }
}
