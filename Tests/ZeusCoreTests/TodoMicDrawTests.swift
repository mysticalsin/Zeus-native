import Testing
@testable import ZeusCore

struct TodoMicDrawTests {
    private func cards(_ plan: TodoMicDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheToDoMicIsOnAndTheLineIsEmpty() {
        let hearing = TodoMicDraw.plan(hear: "On", draft: "Typed")
        #expect(cards(hearing) == ["Mic", "Hear: On", "Line: Typed"])
        #expect(TodoMicAsk.line(hear: "On", draft: "Typed") == "The to-do mic is on, and a to-do is typed.")
        #expect(hearing.boltCaption(at: 0) == "Mic")
        #expect(hearing.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Line: Typed")
        #expect(hearing.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(TodoMicAsk.line(hear: "Off", draft: "Empty") == "The to-do mic is off, and the line is empty.")
        #expect(TodoMicAsk.line(hear: "Off", draft: "Typed") == "The to-do mic is off, and a to-do is typed.")
        #expect(TodoMicAsk.line(hear: "On", draft: "Empty") == "The to-do mic is on, and the line is empty.")
        #expect(cards(TodoMicDraw.plan(hear: "Maybe", draft: "Empty")) == ["Mic", "Can't"])
        #expect(TodoMicAsk.line(hear: "On", draft: "Blank") == "I can't read the to-do mic.")
    }

    @Test func theOpenCountStaysOffThisAsk() {
        #expect(TodoMicAsk.matches("is the to-do microphone on"))
        #expect(TodoMicAsk.matches("Hey Zeus, is Zeus listening for a to-do?"))
        #expect(TodoMicAsk.matches("how's the to-do mic set"))
        #expect(TodoMicAsk.matches("can I say a to-do now"))
        #expect(!TodoMicAsk.matches("is the to-do mic on"))
        #expect(!TodoMicAsk.matches("is the to-do line empty"))
        #expect(!TodoMicAsk.matches("is a to-do typed"))
        #expect(!TodoMicAsk.matches("how many to-dos"))
        #expect(!TodoMicAsk.matches("are done to-dos shown"))
        #expect(!TodoMicAsk.matches("how many loose shelf files"))
        #expect(!TodoMicAsk.matches("is the month card on home"))
    }
}
