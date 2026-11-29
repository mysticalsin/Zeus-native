import Testing
@testable import ZeusCore

struct NoticeButtonDrawTests {
    private func cards(_ plan: NoticeButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRecordlyNoticeButtonSays() {
        let both = NoticeButtonDraw.plan(see: "Here", retry: "Shown", open: "Shown")
        #expect(cards(both) == ["Notice", "Try: Shown", "Open: Shown"])
        #expect(NoticeButtonAsk.line(see: "Away", retry: "Hidden", open: "Hidden") == "Recordly is not choosing a source, so Try again and Open Screen Recording settings are hidden.")
        #expect(NoticeButtonAsk.line(see: "Here", retry: "Hidden", open: "Hidden") == "Recordly is choosing a source. Try again is hidden, and Open Screen Recording settings is hidden.")
        #expect(NoticeButtonAsk.line(see: "Here", retry: "Shown", open: "Hidden") == "The button says Try again, and Open Screen Recording settings is hidden.")
        #expect(NoticeButtonAsk.line(see: "Here", retry: "Hidden", open: "Shown") == "Try again is hidden, and the button says Open Screen Recording settings.")
        #expect(NoticeButtonAsk.line(see: "Here", retry: "Shown", open: "Shown") == "The button says Try again, and the button says Open Screen Recording settings.")
        #expect(both.boltCaption(at: 0) == "Notice")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Open: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(NoticeButtonDraw.plan(see: "Away", retry: "Shown", open: "Hidden")) == ["Notice", "Can't"])
        #expect(NoticeButtonAsk.line(see: "Away", retry: "Shown", open: "Shown") == "I can't read the recordly notice button.")
    }

    @Test func theNoticeLineAndTheModeListStayOffThisAsk() {
        #expect(NoticeButtonAsk.matches("what does the recordly notice button say"))
        #expect(NoticeButtonAsk.matches("Hey Zeus, does the recordly notice button say try again?"))
        #expect(NoticeButtonAsk.matches("how's the recordly notice button set"))
        #expect(NoticeButtonAsk.matches("does the recordly notice button say open settings"))
        #expect(NoticeButtonAsk.matches("is the recordly notice button hidden"))
        #expect(!NoticeButtonAsk.matches("does recordly have a notice"))
        #expect(!NoticeButtonAsk.matches("is recordly offering to try again"))
        #expect(!NoticeButtonAsk.matches("does recordly have a permission pill"))
        #expect(!NoticeButtonAsk.matches("what does the mode list button say"))
    }
}
