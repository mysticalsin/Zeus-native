import Testing
@testable import ZeusCore

struct OrbitButtonDrawTests {
    private func cards(_ plan: OrbitButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheOrbitButtonSays() {
        let open = OrbitButtonDraw.plan(row: "Ready", pause: "On")
        #expect(cards(open) == ["Orbit", "Row: Ready", "Pause: On"])
        #expect(OrbitButtonAsk.line(row: "Away", pause: "Away") == "The orbit buttons are hidden.")
        #expect(OrbitButtonAsk.line(row: "Ready", pause: "Off") == "The buttons say Orbit left, Orbit right, Zoom in, Zoom out, and Reset view. Pause motion is off.")
        #expect(OrbitButtonAsk.line(row: "Ready", pause: "On") == "The buttons say Orbit left, Orbit right, Zoom in, Zoom out, and Reset view. Pause motion is on.")
        #expect(OrbitButtonAsk.line(row: "Dim", pause: "Off") == "Orbit left, Orbit right, Zoom in, Zoom out, and Reset view are dim. Pause motion is off.")
        #expect(OrbitButtonAsk.line(row: "Dim", pause: "On") == "Orbit left, Orbit right, Zoom in, Zoom out, and Reset view are dim. Pause motion is on.")
        #expect(open.boltCaption(at: 0) == "Orbit")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Pause: On")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(OrbitButtonDraw.plan(row: "Away", pause: "On")) == ["Orbit", "Can't"])
        #expect(OrbitButtonAsk.line(row: "Ready", pause: "Away") == "I can't read the orbit button.")
    }

    @Test func thePromptAndTheRelatedPagesStayOffThisAsk() {
        #expect(OrbitButtonAsk.matches("what does the orbit button say"))
        #expect(OrbitButtonAsk.matches("Hey Zeus, does the orbit button say reset view?"))
        #expect(OrbitButtonAsk.matches("how's the orbit button set"))
        #expect(OrbitButtonAsk.matches("is pause motion on"))
        #expect(OrbitButtonAsk.matches("is the orbit button dim"))
        #expect(!OrbitButtonAsk.matches("what does the scene send button say"))
        #expect(!OrbitButtonAsk.matches("what does the explanation prompt button say"))
        #expect(!OrbitButtonAsk.matches("does the explanation say show an orbit in 3d"))
        #expect(!OrbitButtonAsk.matches("what does the related pages button say"))
        #expect(!OrbitButtonAsk.matches("is the scene send button dim"))
    }
}
