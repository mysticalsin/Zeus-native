import Testing
@testable import ZeusCore

struct LearnedBoardDrawTests {
    private func cards(_ plan: LearnedBoardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theCountAndWhetherOneWasSavedToday() {
        let empty = LearnedBoardDraw.plan(saved: "0", today: "None")
        #expect(cards(empty) == ["Learned", "Saved: 0", "Today: None"])
        #expect(LearnedBoardAsk.line(saved: "0", today: "None") == "No learned shortcuts are saved.")
        #expect(empty.boltCaption(at: 0) == "Learned")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Today: None")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(LearnedBoardAsk.line(saved: "1", today: "None") == "1 learned shortcut is saved, and none were saved today.")
        #expect(LearnedBoardAsk.line(saved: "1", today: "Today") == "1 learned shortcut is saved, and at least one was saved today.")
        #expect(LearnedBoardAsk.line(saved: "3", today: "Today") == "3 learned shortcuts are saved, and at least one was saved today.")
        #expect(cards(LearnedBoardDraw.plan(saved: "0", today: "Today")) == ["Learned", "Can't"])
        #expect(LearnedBoardAsk.line(saved: "1000", today: "None") == "I can't read the learned shortcuts.")
    }

    @Test func routinesStayOffThisAsk() {
        #expect(LearnedBoardAsk.matches("how many learned shortcuts are saved"))
        #expect(LearnedBoardAsk.matches("Hey Zeus, was a shortcut learned today?"))
        #expect(LearnedBoardAsk.matches("did you learn a shortcut today"))
        #expect(!LearnedBoardAsk.matches("how many routines are saved"))
        #expect(!LearnedBoardAsk.matches("is the spectrum running"))
        #expect(!LearnedBoardAsk.matches("which month is the calendar showing"))
        #expect(!LearnedBoardAsk.matches("what is the quick to do key"))
    }
}
