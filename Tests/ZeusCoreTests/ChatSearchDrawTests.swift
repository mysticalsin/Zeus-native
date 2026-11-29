import Testing
@testable import ZeusCore

struct ChatSearchDrawTests {
    private func cards(_ plan: ChatSearchDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theFieldAndWhatItKeeps() {
        let empty = ChatSearchDraw.plan(field: "Empty", reach: "All")
        #expect(cards(empty) == ["Search", "Field: Empty", "Reach: All"])
        #expect(ChatSearchAsk.line(field: "Empty", reach: "All") == "The chat search is empty, and it is not narrowing the list.")
        #expect(empty.boltCaption(at: 0) == "Search")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Reach: All")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ChatSearchAsk.line(field: "Typed", reach: "All") == "A chat search is typed, and every chat still matches.")
        #expect(ChatSearchAsk.line(field: "Typed", reach: "Some") == "A chat search is typed, and only some chats match.")
        #expect(ChatSearchAsk.line(field: "Typed", reach: "None") == "A chat search is typed, and nothing matches.")
        #expect(cards(ChatSearchDraw.plan(field: "Empty", reach: "None")) == ["Search", "Can't"])
        #expect(ChatSearchAsk.line(field: "Typed", reach: "Maybe") == "I can't read the chat search.")
    }

    @Test func theChatCountStaysOffThisAsk() {
        #expect(ChatSearchAsk.matches("is the chat search empty"))
        #expect(ChatSearchAsk.matches("Hey Zeus, is a chat search typed?"))
        #expect(ChatSearchAsk.matches("does the chat search narrow the list"))
        #expect(!ChatSearchAsk.matches("how many chats"))
        #expect(!ChatSearchAsk.matches("is the chat window open"))
        #expect(!ChatSearchAsk.matches("is chat history showing"))
        #expect(!ChatSearchAsk.matches("how many learned shortcuts are saved"))
        #expect(!ChatSearchAsk.matches("is the clipboard search empty"))
    }
}
