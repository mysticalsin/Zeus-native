import Testing
@testable import ZeusCore

struct ChatLinkDrawTests {
    private func cards(_ plan: ChatLinkDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherThisChatHasAVisualExplanation() {
        let gone = ChatLinkDraw.plan(tie: "Linked", warn: "Gone")
        #expect(cards(gone) == ["Link", "Tie: Linked", "Warn: Gone"])
        #expect(ChatLinkAsk.line(tie: "Plain", warn: "Clear") == "This chat has no visual explanation, and there is no link warning.")
        #expect(ChatLinkAsk.line(tie: "Linked", warn: "Clear") == "This chat has a visual explanation, and there is no link warning.")
        #expect(ChatLinkAsk.line(tie: "Plain", warn: "Unsaved") == "This chat has no visual explanation, and a sidebar link could not be saved.")
        #expect(ChatLinkAsk.line(tie: "Linked", warn: "Unsaved") == "This chat has a visual explanation, and a sidebar link could not be saved.")
        #expect(ChatLinkAsk.line(tie: "Plain", warn: "Gone") == "This chat has no visual explanation, and a sidebar link is gone.")
        #expect(ChatLinkAsk.line(tie: "Linked", warn: "Gone") == "This chat has a visual explanation, and a sidebar link is gone.")
        #expect(gone.boltCaption(at: 0) == "Link")
        #expect(gone.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Warn: Gone")
        #expect(gone.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ChatLinkDraw.plan(tie: "Missing", warn: "Clear")) == ["Link", "Can't"])
        #expect(ChatLinkAsk.line(tie: "Linked", warn: "Open") == "I can't read the chat link.")
    }

    @Test func theChatLineAndTheWindowStayOffThisAsk() {
        #expect(ChatLinkAsk.matches("does this chat have a visual explanation"))
        #expect(ChatLinkAsk.matches("Hey Zeus, is there a chat link warning?"))
        #expect(ChatLinkAsk.matches("how's the chat link set"))
        #expect(ChatLinkAsk.matches("is a chat sidebar link gone"))
        #expect(!ChatLinkAsk.matches("is the chat line empty"))
        #expect(!ChatLinkAsk.matches("is the chat window open"))
        #expect(!ChatLinkAsk.matches("are visual explanations on"))
        #expect(!ChatLinkAsk.matches("how is visual explanation set"))
        #expect(!ChatLinkAsk.matches("is the chat search empty"))
        #expect(!ChatLinkAsk.matches("which keep awake chip is on"))
    }
}
