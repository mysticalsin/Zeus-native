import Testing
@testable import ZeusCore

struct ConnButtonDrawTests {
    private func cards(_ plan: ConnButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheConnectionButtonSays() {
        let open = ConnButtonDraw.plan(reset: "Ready", drop: "Shown")
        #expect(cards(open) == ["Link", "Reset: Ready", "Dismiss: Shown"])
        #expect(ConnButtonAsk.line(reset: "Away", drop: "Away") == "The connection buttons are hidden.")
        #expect(ConnButtonAsk.line(reset: "Dim", drop: "Hidden") == "Reset filters is dim, and Dismiss is hidden. The button says Done.")
        #expect(ConnButtonAsk.line(reset: "Ready", drop: "Hidden") == "The button says Reset filters, and Dismiss is hidden. The button says Done.")
        #expect(ConnButtonAsk.line(reset: "Dim", drop: "Shown") == "Reset filters is dim, and the button says Dismiss. The button says Done.")
        #expect(ConnButtonAsk.line(reset: "Ready", drop: "Shown") == "The button says Reset filters, and the button says Dismiss. The button says Done.")
        #expect(open.boltCaption(at: 0) == "Link")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Dismiss: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ConnButtonDraw.plan(reset: "Away", drop: "Shown")) == ["Link", "Can't"])
        #expect(ConnButtonAsk.line(reset: "Ready", drop: "Away") == "I can't read the connection button.")
    }

    @Test func theMemoryBarAndTheTalkButtonStayOffThisAsk() {
        #expect(ConnButtonAsk.matches("what does the connection button say"))
        #expect(ConnButtonAsk.matches("Hey Zeus, is reset filters dim?"))
        #expect(ConnButtonAsk.matches("how's the connection button set"))
        #expect(ConnButtonAsk.matches("does the connection button say dismiss"))
        #expect(ConnButtonAsk.matches("is the connection button hidden"))
        #expect(!ConnButtonAsk.matches("what does the memory bar button say"))
        #expect(!ConnButtonAsk.matches("what does the memory page button say"))
        #expect(!ConnButtonAsk.matches("what does the explanation talk button say"))
        #expect(!ConnButtonAsk.matches("what does the recordly notice button say"))
    }
}
