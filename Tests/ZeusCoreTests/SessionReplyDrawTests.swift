import Testing
@testable import ZeusCore

struct SessionReplyDrawTests {
    private func cards(_ plan: SessionReplyDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherASessionReplyIsOpenAndSending() {
        let hidden = SessionReplyDraw.plan(pane: "Hidden", line: "Hidden", send: "Hidden")
        #expect(cards(hidden) == ["Reply", "Pane: Hidden", "Line: Hidden", "Send: Hidden"])
        #expect(SessionReplyAsk.line(pane: "Hidden", line: "Hidden", send: "Hidden") == "No session reply is open.")
        #expect(hidden.boltCaption(at: 0) == "Reply")
        #expect(hidden.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Send: Hidden")
        #expect(hidden.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(SessionReplyAsk.line(pane: "Open", line: "Empty", send: "Ready") == "A session reply is open, the reply is empty, and it is not sending.")
        #expect(SessionReplyAsk.line(pane: "Open", line: "Typed", send: "Ready") == "A session reply is open, a reply is typed, and it is not sending.")
        #expect(SessionReplyAsk.line(pane: "Open", line: "Typed", send: "Sending") == "A session reply is open, a reply is typed, and it is sending.")
        #expect(SessionReplyAsk.line(pane: "Open", line: "Empty", send: "Sending") == "A session reply is open, the reply is empty, and it is sending.")
        #expect(cards(SessionReplyDraw.plan(pane: "Hidden", line: "Typed", send: "Ready")) == ["Reply", "Can't"])
        #expect(cards(SessionReplyDraw.plan(pane: "Open", line: "Hidden", send: "Ready")) == ["Reply", "Can't"])
        #expect(SessionReplyAsk.line(pane: "Open", line: "Typed", send: "Maybe") == "I can't read the session reply.")
    }

    @Test func aNewChatStaysOffThisAsk() {
        #expect(SessionReplyAsk.matches("is a session reply open"))
        #expect(SessionReplyAsk.matches("Hey Zeus, is the session reply empty?"))
        #expect(SessionReplyAsk.matches("is the session reply sending"))
        #expect(!SessionReplyAsk.matches("is a new chat open"))
        #expect(!SessionReplyAsk.matches("is the new chat form open"))
        #expect(!SessionReplyAsk.matches("how many agents are working"))
        #expect(!SessionReplyAsk.matches("is the chat window open"))
        #expect(!SessionReplyAsk.matches("is downloads access allowed"))
    }
}
