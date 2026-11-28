import Testing
@testable import ZeusCore

struct ChatLineDrawTests {
    private func cards(_ plan: ChatLineDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherSendIsReady() {
        let ready = ChatLineDraw.plan(field: "Typed", hold: "Free", button: "Ready")
        #expect(cards(ready) == ["Chat", "Line: Typed", "Hold: Free", "Button: Ready"])
        #expect(ChatLineAsk.line(field: "Empty", hold: "Free", button: "Dim") == "The chat line is empty, and Send is waiting.")
        #expect(ChatLineAsk.line(field: "Typed", hold: "Free", button: "Ready") == "A chat is typed, and Send is ready.")
        #expect(ChatLineAsk.line(field: "Typed", hold: "Busy", button: "Dim") == "A chat is typed, and Send is waiting on another chat.")
        #expect(ChatLineAsk.line(field: "Empty", hold: "Busy", button: "Dim") == "The chat line is empty, and Send is waiting on another chat.")
        #expect(ChatLineAsk.line(field: "Empty", hold: "Free", button: "Stop") == "The chat line is empty, and Stop is on the chat line.")
        #expect(ChatLineAsk.line(field: "Typed", hold: "Busy", button: "Stop") == "A chat is typed, Stop is on the chat line, and another chat is still answering.")
        #expect(ready.boltCaption(at: 0) == "Chat")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Button: Ready")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ChatLineDraw.plan(field: "Empty", hold: "Free", button: "Ready")) == ["Chat", "Can't"])
        #expect(cards(ChatLineDraw.plan(field: "Typed", hold: "Free", button: "Dim")) == ["Chat", "Can't"])
        #expect(ChatLineAsk.line(field: "Typed", hold: "Busy", button: "Ready") == "I can't read the chat line.")
    }

    @Test func theSearchAndTheSessionReplyStayOffThisAsk() {
        #expect(ChatLineAsk.matches("is the chat line empty"))
        #expect(ChatLineAsk.matches("Hey Zeus, is Send ready on the chat line?"))
        #expect(ChatLineAsk.matches("how's the chat line set"))
        #expect(ChatLineAsk.matches("is Zeus answering in another chat"))
        #expect(!ChatLineAsk.matches("is the chat search empty"))
        #expect(!ChatLineAsk.matches("is a session reply open"))
        #expect(!ChatLineAsk.matches("is the session reply sending"))
        #expect(!ChatLineAsk.matches("is a file over the shelf"))
        #expect(!ChatLineAsk.matches("does recordly have a notice"))
        #expect(!ChatLineAsk.matches("what are the closed wings showing"))
    }
}
