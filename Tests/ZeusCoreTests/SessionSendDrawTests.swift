import Testing
@testable import ZeusCore

struct SessionSendDrawTests {
    private func cards(_ plan: SessionSendDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSessionSendButtonSays() {
        let busy = SessionSendDraw.plan(word: "Busy", open: "Shown")
        #expect(cards(busy) == ["Send", "Word: Busy", "Open: Shown"])
        #expect(SessionSendAsk.line(word: "Away", open: "Hidden") == "No session reply is open, so Send and Open are hidden.")
        #expect(SessionSendAsk.line(word: "Ready", open: "Hidden") == "The button says Send.")
        #expect(SessionSendAsk.line(word: "Dim", open: "Shown") == "The button says Send, and it is dim, and Open is on the page.")
        #expect(SessionSendAsk.line(word: "Busy", open: "Shown") == "The button says Sending\u{2026}, and Open is on the page.")
        #expect(busy.boltCaption(at: 0) == "Send")
        #expect(busy.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Open: Shown")
        #expect(busy.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SessionSendDraw.plan(word: "Away", open: "Shown")) == ["Send", "Can't"])
        #expect(SessionSendAsk.line(word: "Ready", open: "Gone") == "I can't read the session send button.")
    }

    @Test func theReplyFieldAndTheMeetingCopyStayOffThisAsk() {
        #expect(SessionSendAsk.matches("what does the session send button say"))
        #expect(SessionSendAsk.matches("Hey Zeus, is the session send button dim?"))
        #expect(SessionSendAsk.matches("how's the session send button set"))
        #expect(SessionSendAsk.matches("is the session send button saying sending"))
        #expect(!SessionSendAsk.matches("is a session reply open"))
        #expect(!SessionSendAsk.matches("is the session reply empty"))
        #expect(!SessionSendAsk.matches("is the session reply sending"))
        #expect(!SessionSendAsk.matches("how is the session reply set"))
        #expect(!SessionSendAsk.matches("what does a chat message menu say"))
        #expect(!SessionSendAsk.matches("what does the meeting copy button say"))
    }
}
