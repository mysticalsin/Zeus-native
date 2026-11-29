import Testing
@testable import ZeusCore

struct EnrollButtonDrawTests {
    private func cards(_ plan: EnrollButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheEnrollButtonSays() {
        let both = EnrollButtonDraw.plan(tap: "Dim", drop: "Shown")
        #expect(cards(both) == ["Enroll", "Tap: Dim", "Drop: Shown"])
        #expect(EnrollButtonAsk.line(tap: "Ready", drop: "Hidden") == "The button says Enroll, and Delete is hidden.")
        #expect(EnrollButtonAsk.line(tap: "Ready", drop: "Shown") == "The button says Enroll, and Delete is on a saved face.")
        #expect(EnrollButtonAsk.line(tap: "Dim", drop: "Hidden") == "Enroll is dim, and Delete is hidden.")
        #expect(both.boltCaption(at: 0) == "Enroll")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(EnrollButtonDraw.plan(tap: "Gone", drop: "Hidden")) == ["Enroll", "Can't"])
        #expect(EnrollButtonAsk.line(tap: "Ready", drop: "Off") == "I can't read the enroll button.")
    }

    @Test func presenceAndPlaybackStayOffThisAsk() {
        #expect(EnrollButtonAsk.matches("what does the enroll button say"))
        #expect(EnrollButtonAsk.matches("Hey Zeus, is the enroll button dim?"))
        #expect(EnrollButtonAsk.matches("how's the enroll button set"))
        #expect(EnrollButtonAsk.matches("is delete on a saved face"))
        #expect(!EnrollButtonAsk.matches("how is face presence set"))
        #expect(!EnrollButtonAsk.matches("is my face present"))
        #expect(!EnrollButtonAsk.matches("how is face presence"))
        #expect(!EnrollButtonAsk.matches("what does the explanation playback button say"))
        #expect(!EnrollButtonAsk.matches("what does the permission button say"))
    }
}
