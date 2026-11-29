import Testing
@testable import ZeusCore

struct PageButtonDrawTests {
    private func cards(_ plan: PageButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRecordlyPageButtonSays() {
        let both = PageButtonDraw.plan(back: "Ready", next: "Ready")
        #expect(cards(both) == ["Page", "Previous: Ready", "Next: Ready"])
        #expect(PageButtonAsk.line(back: "Hidden", next: "Hidden") == "Previous page and Next page are hidden.")
        #expect(PageButtonAsk.line(back: "Dim", next: "Ready") == "Previous page is dim, and Next page can be pressed.")
        #expect(PageButtonAsk.line(back: "Ready", next: "Dim") == "Previous page can be pressed, and Next page is dim.")
        #expect(PageButtonAsk.line(back: "Ready", next: "Ready") == "Previous page and Next page can be pressed.")
        #expect(both.boltCaption(at: 0) == "Page")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Next: Ready")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PageButtonDraw.plan(back: "Dim", next: "Dim")) == ["Page", "Can't"])
        #expect(PageButtonAsk.line(back: "Hidden", next: "Ready") == "I can't read the recordly page button.")
    }

    @Test func theSourceListAndTheRecordButtonStayOffThisAsk() {
        #expect(PageButtonAsk.matches("what does the recordly page button say"))
        #expect(PageButtonAsk.matches("Hey Zeus, is previous page dim on recordly?"))
        #expect(PageButtonAsk.matches("how's the recordly page button set"))
        #expect(PageButtonAsk.matches("is next page dim on recordly"))
        #expect(PageButtonAsk.matches("is the recordly page button hidden"))
        #expect(!PageButtonAsk.matches("what does the recordly source button say"))
        #expect(!PageButtonAsk.matches("does the recordly source button say load windows"))
        #expect(!PageButtonAsk.matches("what does the recordly button say"))
        #expect(!PageButtonAsk.matches("what does the take notes button say"))
        #expect(!PageButtonAsk.matches("how many memory pages"))
    }
}
