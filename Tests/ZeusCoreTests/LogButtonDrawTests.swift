import Testing
@testable import ZeusCore

struct LogButtonDrawTests {
    private func cards(_ plan: LogButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDiagnosticsLogButtonSays() {
        let saved = LogButtonDraw.plan(card: "Here", finder: "Shown")
        #expect(cards(saved) == ["Log", "Card: Here", "Finder: Shown"])
        #expect(LogButtonAsk.line(card: "Away", finder: "Hidden") == "The diagnostics log buttons are hidden.")
        #expect(LogButtonAsk.line(card: "Here", finder: "Hidden") == "The buttons say Copy log, Choose folder, and Export, and Show in Finder is hidden.")
        #expect(LogButtonAsk.line(card: "Here", finder: "Shown") == "The buttons say Copy log, Choose folder, and Export, and the button says Show in Finder.")
        #expect(saved.boltCaption(at: 0) == "Log")
        #expect(saved.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Finder: Shown")
        #expect(saved.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LogButtonDraw.plan(card: "Away", finder: "Shown")) == ["Log", "Can't"])
        #expect(LogButtonAsk.line(card: "Away", finder: "Shown") == "I can't read the diagnostics log button.")
    }

    @Test func theRecordlyExportAndTheKeepSavedButtonStayOffThisAsk() {
        #expect(LogButtonAsk.matches("what does the diagnostics log button say"))
        #expect(LogButtonAsk.matches("Hey Zeus, is show in finder on the diagnostics log?"))
        #expect(LogButtonAsk.matches("how's the diagnostics log button set"))
        #expect(LogButtonAsk.matches("is copy log on the diagnostics page"))
        #expect(LogButtonAsk.matches("is the diagnostics log button hidden"))
        #expect(!LogButtonAsk.matches("what does the recordly export button say"))
        #expect(!LogButtonAsk.matches("is show in finder on the recordly export"))
        #expect(!LogButtonAsk.matches("what does the keep saved button say"))
        #expect(!LogButtonAsk.matches("what does the teach button say"))
        #expect(!LogButtonAsk.matches("is retry save on the recordly editor"))
    }
}
