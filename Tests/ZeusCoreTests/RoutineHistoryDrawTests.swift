import Testing
@testable import ZeusCore

struct RoutineHistoryDrawTests {
    private func cards(_ plan: RoutineHistoryDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyRoutinesHaveRunAndHowManyFailed() {
        let empty = RoutineHistoryDraw.plan(kept: "0", list: "All", fail: "0")
        #expect(cards(empty) == ["History", "Kept: 0", "List: All", "Fail: 0"])
        #expect(RoutineHistoryAsk.line(kept: "0", list: "All", fail: "0") == "Nothing has run yet.")
        #expect(empty.boltCaption(at: 0) == "History")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Fail: 0")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(RoutineHistoryAsk.line(kept: "1", list: "All", fail: "0") == "1 routine has run, and it did not fail.")
        #expect(RoutineHistoryAsk.line(kept: "1", list: "All", fail: "1") == "1 routine has run, and it failed.")
        #expect(RoutineHistoryAsk.line(kept: "4", list: "All", fail: "0") == "4 routines have run, and none failed.")
        #expect(RoutineHistoryAsk.line(kept: "4", list: "All", fail: "2") == "4 routines have run, and 2 failed.")
        #expect(RoutineHistoryAsk.line(kept: "4", list: "All", fail: "4") == "4 routines have run, and all failed.")
        #expect(RoutineHistoryAsk.line(kept: "20", list: "Some", fail: "0") == "20 routines have run, the list shows 15, and none of those failed.")
        #expect(RoutineHistoryAsk.line(kept: "20", list: "Some", fail: "1") == "20 routines have run, the list shows 15, and 1 of those failed.")
        #expect(RoutineHistoryAsk.line(kept: "20", list: "Some", fail: "15") == "20 routines have run, the list shows 15, and all of those failed.")
        #expect(cards(RoutineHistoryDraw.plan(kept: "0", list: "Some", fail: "0")) == ["History", "Can't"])
        #expect(cards(RoutineHistoryDraw.plan(kept: "4", list: "All", fail: "5")) == ["History", "Can't"])
        #expect(cards(RoutineHistoryDraw.plan(kept: "20", list: "All", fail: "0")) == ["History", "Can't"])
        #expect(RoutineHistoryAsk.line(kept: "1000", list: "Some", fail: "0") == "I can't read the routine history.")
    }

    @Test func theSavedListStaysOffThisAsk() {
        #expect(RoutineHistoryAsk.matches("how many routines have run"))
        #expect(RoutineHistoryAsk.matches("Hey Zeus, did a routine run fail?"))
        #expect(RoutineHistoryAsk.matches("have any routines run"))
        #expect(!RoutineHistoryAsk.matches("how many routines are saved"))
        #expect(!RoutineHistoryAsk.matches("how are routines set"))
        #expect(!RoutineHistoryAsk.matches("how many machines are paired"))
        #expect(!RoutineHistoryAsk.matches("how many shelf files are media"))
        #expect(!RoutineHistoryAsk.matches("how many reminders are showing"))
    }
}
