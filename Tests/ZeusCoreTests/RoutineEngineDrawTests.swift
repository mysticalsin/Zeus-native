import Testing
@testable import ZeusCore

struct RoutineEngineDrawTests {
    private func cards(_ plan: RoutineEngineDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whichRoutineEngineIsSaved() {
        let cloud = RoutineEngineDraw.plan(file: "Ready", pick: "Cloud", same: "Several")
        #expect(cards(cloud) == ["Engine", "File: Ready", "Pick: Cloud", "Same: Several"])
        #expect(RoutineEngineAsk.line(file: "Unread", pick: "Hidden", same: "Hidden") == "The routine engines could not be read.")
        #expect(RoutineEngineAsk.line(file: "Empty", pick: "Hidden", same: "Hidden") == "No routines are saved, so there is no engine.")
        #expect(RoutineEngineAsk.line(file: "Ready", pick: "Auto", same: "Hidden") == "Every saved routine lets Zeus choose the engine.")
        #expect(RoutineEngineAsk.line(file: "Ready", pick: "Local", same: "One") == "Every saved routine stays on this Mac.")
        #expect(RoutineEngineAsk.line(file: "Ready", pick: "Cloud", same: "One") == "Every saved routine uses the same outside engine.")
        #expect(RoutineEngineAsk.line(file: "Ready", pick: "Cloud", same: "Several") == "The saved routines use outside engines, and they are not all the same.")
        #expect(RoutineEngineAsk.line(file: "Ready", pick: "Mixed", same: "Several") == "The saved routine engines are mixed.")
        #expect(cloud.boltCaption(at: 0) == "Engine")
        #expect(cloud.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Same: Several")
        #expect(cloud.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(RoutineEngineDraw.plan(file: "Ready", pick: "Local", same: "Several")) == ["Engine", "Can't"])
        #expect(cards(RoutineEngineDraw.plan(file: "Ready", pick: "Mixed", same: "One")) == ["Engine", "Can't"])
        #expect(RoutineEngineAsk.line(file: "Ready", pick: "Auto", same: "One") == "I can't read the routine engines.")
    }

    @Test func theScheduleAndTheSavedCountStayOffThisAsk() {
        #expect(RoutineEngineAsk.matches("which routine engine is saved"))
        #expect(RoutineEngineAsk.matches("Hey Zeus, do routines stay on this mac?"))
        #expect(RoutineEngineAsk.matches("how's the routine engine set"))
        #expect(RoutineEngineAsk.matches("does every routine let zeus choose"))
        #expect(!RoutineEngineAsk.matches("how are routines set"))
        #expect(!RoutineEngineAsk.matches("when do routines run"))
        #expect(!RoutineEngineAsk.matches("how is the routine schedule set"))
        #expect(!RoutineEngineAsk.matches("how many routines have run"))
        #expect(!RoutineEngineAsk.matches("what does the notifications button say"))
        #expect(!RoutineEngineAsk.matches("how many memory pages need review"))
    }
}
