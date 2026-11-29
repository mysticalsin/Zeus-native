import Testing
@testable import ZeusCore

struct TodoLineDrawTests {
    private func cards(_ plan: TodoLineDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theLineAndTheSuggestions() {
        let empty = TodoLineDraw.plan(draft: "Empty", ideas: "0")
        #expect(cards(empty) == ["Line", "Line: Empty", "Ideas: 0"])
        #expect(TodoLineAsk.line(draft: "Empty", ideas: "0") == "The to-do line is empty, and there are no suggestions.")
        #expect(empty.boltCaption(at: 0) == "Line")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Ideas: 0")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(TodoLineAsk.line(draft: "Typed", ideas: "0") == "A to-do is typed, and there are no suggestions.")
        #expect(TodoLineAsk.line(draft: "Empty", ideas: "1") == "The to-do line is empty, and there is 1 suggestion.")
        #expect(TodoLineAsk.line(draft: "Typed", ideas: "3") == "A to-do is typed, and there are 3 suggestions.")
        #expect(cards(TodoLineDraw.plan(draft: "Empty", ideas: "4")) == ["Line", "Can't"])
        #expect(TodoLineAsk.line(draft: "Maybe", ideas: "0") == "I can't read the to-do line.")
    }

    @Test func theOpenCountStaysOffThisAsk() {
        #expect(TodoLineAsk.matches("is the to do line empty"))
        #expect(TodoLineAsk.matches("Hey Zeus, is a to do typed?"))
        #expect(TodoLineAsk.matches("how many to do suggestions"))
        #expect(!TodoLineAsk.matches("how many to dos"))
        #expect(!TodoLineAsk.matches("are done to dos shown"))
        #expect(!TodoLineAsk.matches("how many dictations are saved"))
        #expect(!TodoLineAsk.matches("how many agents are working"))
    }
}
