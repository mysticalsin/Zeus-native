import Testing
@testable import ZeusCore

struct ChatMenuDrawTests {
    private func cards(_ plan: ChatMenuDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheChatPinSays() {
        let mixed = ChatMenuDraw.plan(see: "List", word: "Mixed")
        #expect(cards(mixed) == ["Menu", "See: List", "Word: Mixed"])
        #expect(ChatMenuAsk.line(see: "Closed", word: "Hidden") == "The chat window is closed, so Pin, Copy, and Delete are hidden.")
        #expect(ChatMenuAsk.line(see: "Empty", word: "Hidden") == "No chat menu is on the list.")
        #expect(ChatMenuAsk.line(see: "List", word: "Pin") == "Every chat says Pin, and Copy and Delete are on each chat.")
        #expect(ChatMenuAsk.line(see: "List", word: "Mixed") == "Pin and Unpin are both on the chat list, and Copy and Delete are on each chat.")
        #expect(ChatMenuAsk.line(see: "List", word: "Unpin") == "Every chat says Unpin, and Copy and Delete are on each chat.")
        #expect(mixed.boltCaption(at: 0) == "Menu")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Word: Mixed")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ChatMenuDraw.plan(see: "Closed", word: "Pin")) == ["Menu", "Can't"])
        #expect(cards(ChatMenuDraw.plan(see: "List", word: "Hidden")) == ["Menu", "Can't"])
        #expect(ChatMenuAsk.line(see: "Empty", word: "Unpin") == "I can't read the chat menu.")
    }

    @Test func thePinCountAndTheWindowStayOffThisAsk() {
        #expect(ChatMenuAsk.matches("what does the chat pin say"))
        #expect(ChatMenuAsk.matches("Hey Zeus, is delete on the chat list?"))
        #expect(ChatMenuAsk.matches("how's the chat menu set"))
        #expect(ChatMenuAsk.matches("does a chat say unpin"))
        #expect(!ChatMenuAsk.matches("how many chats are pinned"))
        #expect(!ChatMenuAsk.matches("is the chat window open"))
        #expect(!ChatMenuAsk.matches("are any chats pinned"))
        #expect(!ChatMenuAsk.matches("is the chat line empty"))
        #expect(!ChatMenuAsk.matches("what does the tiling pause button say"))
        #expect(!ChatMenuAsk.matches("which focus chip is lit"))
    }
}
