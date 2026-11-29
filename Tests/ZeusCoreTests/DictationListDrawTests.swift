import Testing
@testable import ZeusCore

struct DictationListDrawTests {
    private func cards(_ plan: DictationListDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyAreSavedAndHowManyToday() {
        let empty = DictationListDraw.plan(saved: "0", today: "0")
        #expect(cards(empty) == ["Saved", "Saved: 0", "Today: 0"])
        #expect(DictationListAsk.line(saved: "0", today: "0") == "No dictations are saved.")
        #expect(empty.boltCaption(at: 0) == "Saved")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Today: 0")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(DictationListAsk.line(saved: "1", today: "0") == "1 dictation is saved, and none were saved today.")
        #expect(DictationListAsk.line(saved: "1", today: "1") == "1 dictation is saved, and it was saved today.")
        #expect(DictationListAsk.line(saved: "4", today: "1") == "4 dictations are saved, and 1 was saved today.")
        #expect(DictationListAsk.line(saved: "4", today: "4") == "4 dictations are saved, and all were saved today.")
        #expect(cards(DictationListDraw.plan(saved: "1", today: "2")) == ["Saved", "Can't"])
        #expect(DictationListAsk.line(saved: "1000", today: "0") == "I can't read the saved dictations.")
    }

    @Test func todaysWordCountStaysOffThisAsk() {
        #expect(DictationListAsk.matches("how many dictations are saved"))
        #expect(DictationListAsk.matches("Hey Zeus, were any dictations saved today?"))
        #expect(DictationListAsk.matches("are any dictations saved"))
        #expect(!DictationListAsk.matches("how many words today"))
        #expect(!DictationListAsk.matches("how long is dictation kept"))
        #expect(!DictationListAsk.matches("dictation history settings"))
        #expect(!DictationListAsk.matches("how many agents are working"))
    }
}
