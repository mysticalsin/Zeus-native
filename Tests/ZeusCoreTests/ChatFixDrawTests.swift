import Testing
@testable import ZeusCore

struct ChatFixDrawTests {
    private func cards(_ plan: ChatFixDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheChatShortcutButtonSays() {
        let move = ChatFixDraw.plan(face: "Move", note: "Note")
        #expect(cards(move) == ["Fix", "Face: Move", "Note: Note"])
        #expect(ChatFixAsk.line(face: "Hidden", note: "Clear") == "No chat shortcut button is waiting.")
        #expect(ChatFixAsk.line(face: "Off", note: "Note") == "The button says Turn Chat off, and a warning is on the page.")
        #expect(ChatFixAsk.line(face: "Move", note: "Clear") == "The button says Move Chat to Control-Option-C.")
        #expect(move.boltCaption(at: 0) == "Fix")
        #expect(move.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Note: Note")
        #expect(move.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ChatFixDraw.plan(face: "Gone", note: "Clear")) == ["Fix", "Can't"])
        #expect(ChatFixAsk.line(face: "Off", note: "Loud") == "I can't read the chat shortcut button.")
    }

    @Test func theShortcutAndTheEqualiserStopStayOffThisAsk() {
        #expect(ChatFixAsk.matches("what does the chat shortcut button say"))
        #expect(ChatFixAsk.matches("Hey Zeus, does the chat shortcut button say turn chat off?"))
        #expect(ChatFixAsk.matches("how's the chat shortcut button set"))
        #expect(ChatFixAsk.matches("is a chat shortcut warning on the page"))
        #expect(!ChatFixAsk.matches("what is the chat shortcut"))
        #expect(!ChatFixAsk.matches("how is the chat shortcut"))
        #expect(!ChatFixAsk.matches("chat shortcut"))
        #expect(!ChatFixAsk.matches("what does the equaliser stop button say"))
        #expect(!ChatFixAsk.matches("what does the license button say"))
    }
}
