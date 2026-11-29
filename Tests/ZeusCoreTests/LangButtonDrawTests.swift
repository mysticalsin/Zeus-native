import Testing
@testable import ZeusCore

struct LangButtonDrawTests {
    private func cards(_ plan: LangButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePolyglotBannerButtonSays() {
        let open = LangButtonDraw.plan(pack: "Download", pane: "Shown")
        #expect(cards(open) == ["Lang", "Pack: Download", "Pane: Shown"])
        #expect(LangButtonAsk.line(pack: "Away", pane: "Away") == "The Polyglot banner buttons are hidden.")
        #expect(LangButtonAsk.line(pack: "Hidden", pane: "Hidden") == "Download is hidden, and Open Settings is hidden.")
        #expect(LangButtonAsk.line(pack: "Download", pane: "Hidden") == "The button says Download. Open Settings is hidden.")
        #expect(LangButtonAsk.line(pack: "Hidden", pane: "Shown") == "Download is hidden, and the button says Open Settings.")
        #expect(LangButtonAsk.line(pack: "Download", pane: "Shown") == "The button says Download, and the button says Open Settings.")
        #expect(open.boltCaption(at: 0) == "Lang")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Pane: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LangButtonDraw.plan(pack: "Download", pane: "Away")) == ["Lang", "Can't"])
        #expect(LangButtonAsk.line(pack: "Away", pane: "Shown") == "I can't read the Polyglot banner button.")
    }

    @Test func thePackStatusAndTheStartButtonStayOffThisAsk() {
        #expect(LangButtonAsk.matches("what does the polyglot banner button say"))
        #expect(LangButtonAsk.matches("Hey Zeus, does the polyglot banner button say download?"))
        #expect(LangButtonAsk.matches("how's the polyglot banner button set"))
        #expect(LangButtonAsk.matches("does the polyglot banner button say open settings"))
        #expect(LangButtonAsk.matches("is the polyglot banner button hidden"))
        #expect(!LangButtonAsk.matches("does polyglot need a language pack"))
        #expect(!LangButtonAsk.matches("how is the polyglot banner set"))
        #expect(!LangButtonAsk.matches("what does the polyglot start button say"))
        #expect(!LangButtonAsk.matches("what does the app row button say"))
    }
}
