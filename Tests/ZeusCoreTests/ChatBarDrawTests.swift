import Testing
@testable import ZeusCore

struct ChatBarDrawTests {
    private func cards(_ plan: ChatBarDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheConversationBarIsOnTheChat() {
        let shown = ChatBarDraw.plan(bar: "Shown", tie: "Plain")
        #expect(cards(shown) == ["Bar", "Bar: Shown", "Tie: Plain"])
        #expect(ChatBarAsk.line(bar: "Hidden", tie: "Plain") == "The Conversation bar is hidden, and this chat has no visual explanation.")
        #expect(ChatBarAsk.line(bar: "Hidden", tie: "Linked") == "The Conversation bar is hidden, and this chat has a visual explanation.")
        #expect(ChatBarAsk.line(bar: "Shown", tie: "Plain") == "The buttons say Conversation and Visual explanation, and this chat has no visual explanation.")
        #expect(ChatBarAsk.line(bar: "Shown", tie: "Linked") == "The buttons say Conversation and Visual explanation, and this chat has a visual explanation.")
        #expect(shown.boltCaption(at: 0) == "Bar")
        #expect(shown.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Tie: Plain")
        #expect(shown.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ChatBarDraw.plan(bar: "Open", tie: "Plain")) == ["Bar", "Can't"])
        #expect(ChatBarAsk.line(bar: "Shown", tie: "Gone") == "I can't read the chat bar.")
    }

    @Test func theLinkWarningAndThePinMenuStayOffThisAsk() {
        #expect(ChatBarAsk.matches("are the conversation buttons on the chat"))
        #expect(ChatBarAsk.matches("Hey Zeus, does the chat bar say visual explanation?"))
        #expect(ChatBarAsk.matches("how's the chat bar set"))
        #expect(ChatBarAsk.matches("is the chat bar up without a visual explanation"))
        #expect(!ChatBarAsk.matches("does this chat have a visual explanation"))
        #expect(!ChatBarAsk.matches("is the chat window open"))
        #expect(!ChatBarAsk.matches("are visual explanations on"))
        #expect(!ChatBarAsk.matches("what does the chat pin say"))
        #expect(!ChatBarAsk.matches("what does the reminders button say"))
        #expect(!ChatBarAsk.matches("is the scribe microphone being recorded"))
    }
}
