import Testing
@testable import ZeusCore

struct ChatBubbleDrawTests {
    private func cards(_ plan: ChatBubbleDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatAChatMessageMenuSays() {
        let some = ChatBubbleDraw.plan(see: "Some", fail: "Here")
        #expect(cards(some) == ["Bubble", "See: Some", "Fail: Here"])
        #expect(ChatBubbleAsk.line(see: "Away", fail: "Hidden") == "The chat transcript is not up, so Make Sticky and Save to Brain are hidden.")
        #expect(ChatBubbleAsk.line(see: "Quiet", fail: "Here") == "The messages that failed have no menu, and no message says Make Sticky.")
        #expect(ChatBubbleAsk.line(see: "Some", fail: "Hidden") == "Some messages say Make Sticky and Save to Brain.")
        #expect(ChatBubbleAsk.line(see: "All", fail: "Hidden") == "Every message says Make Sticky and Save to Brain.")
        #expect(some.boltCaption(at: 0) == "Bubble")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Fail: Here")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ChatBubbleDraw.plan(see: "All", fail: "Here")) == ["Bubble", "Can't"])
        #expect(ChatBubbleAsk.line(see: "Some", fail: "Gone") == "I can't read the chat message menu.")
    }

    @Test func thePinMenuAndTheShelfFileStayOffThisAsk() {
        #expect(ChatBubbleAsk.matches("what does a chat message menu say"))
        #expect(ChatBubbleAsk.matches("Hey Zeus, is make sticky on a chat message?"))
        #expect(ChatBubbleAsk.matches("how's the chat message menu set"))
        #expect(ChatBubbleAsk.matches("is a failed chat missing make sticky"))
        #expect(!ChatBubbleAsk.matches("what does the chat pin say"))
        #expect(!ChatBubbleAsk.matches("are the conversation buttons on the chat"))
        #expect(!ChatBubbleAsk.matches("is the chat window open"))
        #expect(!ChatBubbleAsk.matches("is make sticky on a shelf file"))
        #expect(!ChatBubbleAsk.matches("what does the mute button say"))
        #expect(!ChatBubbleAsk.matches("can you drag the music progress"))
    }
}
