import Testing
@testable import ZeusCore

struct DictationShownDrawTests {
    private func cards(_ plan: DictationShownDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheDictationHistoryShowsEveryOne() {
        let some = DictationShownDraw.plan(saved: "40", list: "Some")
        #expect(cards(some) == ["History", "Saved: 40", "List: Some"])
        #expect(DictationShownAsk.line(saved: "40", list: "Some") == "40 dictations are in the history, and the list shows 20 of them.")
        #expect(some.boltCaption(at: 0) == "History")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "List: Some")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(DictationShownAsk.line(saved: "0", list: "All") == "No dictations are in the history.")
        #expect(DictationShownAsk.line(saved: "1", list: "All") == "1 dictation is in the history, and the list shows it.")
        #expect(DictationShownAsk.line(saved: "4", list: "All") == "4 dictations are in the history, and the list shows all of them.")
        #expect(DictationShownAsk.line(saved: "20", list: "All") == "20 dictations are in the history, and the list shows all of them.")
        #expect(DictationShownAsk.line(saved: "21", list: "Some") == "21 dictations are in the history, and the list shows 20 of them.")
        #expect(cards(DictationShownDraw.plan(saved: "21", list: "All")) == ["History", "Can't"])
        #expect(cards(DictationShownDraw.plan(saved: "4", list: "Some")) == ["History", "Can't"])
        #expect(DictationShownAsk.line(saved: "1000", list: "Some") == "I can't read the dictation history.")
    }

    @Test func theSavedTodayCountStaysOffThisAsk() {
        #expect(DictationShownAsk.matches("does the dictation history show every one"))
        #expect(DictationShownAsk.matches("Hey Zeus, is the dictation history cut off?"))
        #expect(DictationShownAsk.matches("how's the dictation history set"))
        #expect(DictationShownAsk.matches("does the history leave dictations out"))
        #expect(!DictationShownAsk.matches("how many dictations are saved"))
        #expect(!DictationShownAsk.matches("were any dictations saved today"))
        #expect(!DictationShownAsk.matches("how many words today"))
        #expect(!DictationShownAsk.matches("how many agents are listed"))
        #expect(!DictationShownAsk.matches("what is the humidity"))
        #expect(!DictationShownAsk.matches("is dictation on"))
    }
}
