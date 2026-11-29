import Testing
@testable import ZeusCore

struct RoutineWhenDrawTests {
    private func cards(_ plan: RoutineWhenDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whenRoutinesRun() {
        let mixed = RoutineWhenDraw.plan(days: "Mixed", when: "Split")
        #expect(cards(mixed) == ["When", "Days: Mixed", "When: Split"])
        #expect(RoutineWhenAsk.line(days: "Unread", when: "Hidden") == "The routine schedule could not be read.")
        #expect(RoutineWhenAsk.line(days: "Empty", when: "Hidden") == "No routines are saved, so there is no schedule.")
        #expect(RoutineWhenAsk.line(days: "Daily", when: "Morning") == "Every saved routine runs every day, and they all run in the morning.")
        #expect(RoutineWhenAsk.line(days: "Week", when: "Afternoon") == "Every saved routine runs on weekdays, and they all run in the afternoon.")
        #expect(RoutineWhenAsk.line(days: "Mixed", when: "Evening") == "The routine days are mixed, and they all run in the evening.")
        #expect(RoutineWhenAsk.line(days: "Daily", when: "Split") == "Every saved routine runs every day, and the times are split.")
        #expect(RoutineWhenAsk.line(days: "Week", when: "Split") == "Every saved routine runs on weekdays, and the times are split.")
        #expect(mixed.boltCaption(at: 0) == "When")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "When: Split")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RoutineWhenDraw.plan(days: "Empty", when: "Morning")) == ["When", "Can't"])
        #expect(cards(RoutineWhenDraw.plan(days: "Daily", when: "Hidden")) == ["When", "Can't"])
        #expect(RoutineWhenAsk.line(days: "Night", when: "Hidden") == "I can't read the routine schedule.")
    }

    @Test func theSavedCountAndTheHistoryStayOffThisAsk() {
        #expect(RoutineWhenAsk.matches("are routines set for weekdays"))
        #expect(RoutineWhenAsk.matches("Hey Zeus, when do routines run?"))
        #expect(RoutineWhenAsk.matches("how's the routine schedule set"))
        #expect(RoutineWhenAsk.matches("do the routine times split"))
        #expect(!RoutineWhenAsk.matches("how are routines set"))
        #expect(!RoutineWhenAsk.matches("how many routines are saved"))
        #expect(!RoutineWhenAsk.matches("how many routines have run"))
        #expect(!RoutineWhenAsk.matches("routine history settings"))
        #expect(!RoutineWhenAsk.matches("is the mac on power for keep awake"))
        #expect(!RoutineWhenAsk.matches("is the scribe microphone line clear"))
    }
}
