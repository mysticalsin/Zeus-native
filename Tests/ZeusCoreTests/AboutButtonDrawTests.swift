import Testing
@testable import ZeusCore

struct AboutButtonDrawTests {
    private func cards(_ plan: AboutButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAboutPageButtonSays() {
        let open = AboutButtonDraw.plan(page: "Here", done: "Shown")
        #expect(cards(open) == ["About", "Page: Here", "Done: Shown"])
        #expect(AboutButtonAsk.line(page: "Away", done: "Away") == "The about page buttons are hidden.")
        #expect(AboutButtonAsk.line(page: "Here", done: "Hidden") == "The buttons say Show, Privacy settings, and GitHub, and Done is hidden.")
        #expect(AboutButtonAsk.line(page: "Here", done: "Shown") == "The buttons say Show, Privacy settings, and GitHub, and the button says Done.")
        #expect(open.boltCaption(at: 0) == "About")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Done: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AboutButtonDraw.plan(page: "Away", done: "Shown")) == ["About", "Can't"])
        #expect(AboutButtonAsk.line(page: "Here", done: "Away") == "I can't read the about page button.")
    }

    @Test func theUpdateButtonAndTheNewStickyStayOffThisAsk() {
        #expect(AboutButtonAsk.matches("what does the about page button say"))
        #expect(AboutButtonAsk.matches("Hey Zeus, does the about page button say show?"))
        #expect(AboutButtonAsk.matches("how's the about page button set"))
        #expect(AboutButtonAsk.matches("does the about page button say done"))
        #expect(AboutButtonAsk.matches("is the about page button hidden"))
        #expect(!AboutButtonAsk.matches("what does the update button say"))
        #expect(!AboutButtonAsk.matches("does the button say check now on about"))
        #expect(!AboutButtonAsk.matches("is dismiss beside the update button"))
        #expect(!AboutButtonAsk.matches("what does the new sticky button say"))
    }
}
