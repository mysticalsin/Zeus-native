import Testing
@testable import ZeusCore

struct TodoNoticeDrawTests {
    private func cards(_ plan: TodoNoticeDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAToDoWarningIsShowing() {
        let both = TodoNoticeDraw.plan(hear: "Problem", warn: "Problem", keep: "Note")
        #expect(cards(both) == ["Notice", "Hear: Problem", "Warn: Problem", "Keep: Note"])
        #expect(TodoNoticeAsk.line(hear: "Clear", warn: "Clear", keep: "Mac") == "To-dos are clear, and to-dos are kept on this Mac.")
        #expect(TodoNoticeAsk.line(hear: "Clear", warn: "Clear", keep: "Note") == "To-dos are clear, and to-dos are synced with a note.")
        #expect(TodoNoticeAsk.line(hear: "Clear", warn: "Clear", keep: "Locked") == "To-dos are clear, and the list is read only.")
        #expect(TodoNoticeAsk.line(hear: "Problem", warn: "Clear", keep: "Mac") == "There is a to-do microphone problem, and to-dos are kept on this Mac.")
        #expect(TodoNoticeAsk.line(hear: "Clear", warn: "Problem", keep: "Locked") == "There is a to-do warning, and the list is read only.")
        #expect(TodoNoticeAsk.line(hear: "Problem", warn: "Problem", keep: "Note") == "There is a to-do microphone problem and a warning, and to-dos are synced with a note.")
        #expect(both.boltCaption(at: 0) == "Notice")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Keep: Note")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(TodoNoticeDraw.plan(hear: "Clear", warn: "Clear", keep: "Cloud")) == ["Notice", "Can't"])
        #expect(TodoNoticeAsk.line(hear: "Loud", warn: "Clear", keep: "Mac") == "I can't read the to-do notices.")
    }

    @Test func theMicAndTheLineStayOffThisAsk() {
        #expect(TodoNoticeAsk.matches("is there a to-do warning"))
        #expect(TodoNoticeAsk.matches("Hey Zeus, is there a to-do microphone problem?"))
        #expect(TodoNoticeAsk.matches("how's the to-do notice set"))
        #expect(TodoNoticeAsk.matches("are to-dos kept on this Mac"))
        #expect(TodoNoticeAsk.matches("are to-dos read only"))
        #expect(!TodoNoticeAsk.matches("is the to-do microphone on"))
        #expect(!TodoNoticeAsk.matches("is the to-do mic on"))
        #expect(!TodoNoticeAsk.matches("how many to-do suggestions"))
        #expect(!TodoNoticeAsk.matches("is the to-do line empty"))
        #expect(!TodoNoticeAsk.matches("what does the calendar add note say"))
        #expect(!TodoNoticeAsk.matches("is a world clock city a day ahead"))
    }
}
