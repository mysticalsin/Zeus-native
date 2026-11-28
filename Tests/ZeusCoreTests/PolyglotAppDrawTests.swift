import Testing
@testable import ZeusCore

struct PolyglotAppDrawTests {
    private func cards(_ plan: PolyglotAppDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePolyglotSettingsButtonSays() {
        let open = PolyglotAppDraw.plan(app: "Shown", float: "Close")
        #expect(cards(open) == ["Open", "App: Shown", "Float: Close"])
        #expect(PolyglotAppAsk.line(app: "Hidden", float: "Pop") == "Open Polyglot.app is hidden, and the button says Pop out.")
        #expect(PolyglotAppAsk.line(app: "Hidden", float: "Close") == "Open Polyglot.app is hidden, and the button says Close.")
        #expect(PolyglotAppAsk.line(app: "Shown", float: "Pop") == "The button says Open Polyglot.app, and the other says Pop out.")
        #expect(open.boltCaption(at: 0) == "Open")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Float: Close")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PolyglotAppDraw.plan(app: "Gone", float: "Pop")) == ["Open", "Can't"])
        #expect(PolyglotAppAsk.line(app: "Shown", float: "Away") == "I can't read the Polyglot settings buttons.")
    }

    @Test func theNotchStartButtonAndTheModeEditorStayOffThisAsk() {
        #expect(PolyglotAppAsk.matches("what does the polyglot settings button say"))
        #expect(PolyglotAppAsk.matches("Hey Zeus, does the polyglot settings button say pop out?"))
        #expect(PolyglotAppAsk.matches("how's the polyglot settings button set"))
        #expect(PolyglotAppAsk.matches("is open polyglot app on the page"))
        #expect(!PolyglotAppAsk.matches("how is polyglot set"))
        #expect(!PolyglotAppAsk.matches("what does the polyglot start button say"))
        #expect(!PolyglotAppAsk.matches("does the polyglot page say pop out floating captions"))
        #expect(!PolyglotAppAsk.matches("are the floating captions open"))
        #expect(!PolyglotAppAsk.matches("what does the dictation mode button say"))
    }
}
