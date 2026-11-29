import Testing
@testable import ZeusCore

struct HomeEditDrawTests {
    private func cards(_ plan: HomeEditDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheHomeCustomizeBarSays() {
        let music = HomeEditDraw.plan(kind: "Music", style: "Disc")
        #expect(cards(music) == ["Edit", "Kind: Music", "Style: Disc"])
        #expect(HomeEditAsk.line(kind: "Away", style: "Hidden") == "Home is not being customized, so the slot buttons and Done are hidden.")
        #expect(HomeEditAsk.line(kind: "Focus", style: "Hidden") == "The Focus button is checked, there is no style row, and Done is on the bar.")
        #expect(HomeEditAsk.line(kind: "Clock", style: "Blue halo") == "The Clock button is checked, the style says Blue halo, and Done is on the bar.")
        #expect(music.boltCaption(at: 0) == "Edit")
        #expect(music.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Style: Disc")
        #expect(music.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HomeEditDraw.plan(kind: "Focus", style: "Art")) == ["Edit", "Can't"])
        #expect(HomeEditAsk.line(kind: "Music", style: "Gone") == "I can't read the Home customize bar.")
    }

    @Test func theBackdropAndThePolyglotButtonStayOffThisAsk() {
        #expect(HomeEditAsk.matches("what does the home customize bar say"))
        #expect(HomeEditAsk.matches("Hey Zeus, which home slot button is checked?"))
        #expect(HomeEditAsk.matches("how's the home customize bar set"))
        #expect(HomeEditAsk.matches("is done on the home customize bar"))
        #expect(!HomeEditAsk.matches("what is the home backdrop"))
        #expect(!HomeEditAsk.matches("does the home backdrop move"))
        #expect(!HomeEditAsk.matches("what does the home strip button say"))
        #expect(!HomeEditAsk.matches("what does the polyglot start button say"))
        #expect(!HomeEditAsk.matches("what does the session send button say"))
    }
}
