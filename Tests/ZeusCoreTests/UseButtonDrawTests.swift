import Testing
@testable import ZeusCore

struct UseButtonDrawTests {
    private func cards(_ plan: UseButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheUseVoiceButtonSays() {
        let ready = UseButtonDraw.plan(use: "Ready", hear: "Stop")
        #expect(cards(ready) == ["Use", "Use: Ready", "Hear: Stop"])
        #expect(UseButtonAsk.line(use: "Away", hear: "Away") == "The use voice button is hidden.")
        #expect(UseButtonAsk.line(use: "Hidden", hear: "Hidden") == "Use is hidden, and Play is hidden.")
        #expect(UseButtonAsk.line(use: "Ready", hear: "Play") == "The button says Use, and Play is on a preview.")
        #expect(UseButtonAsk.line(use: "Ready", hear: "Stop") == "The button says Use, and Stop is on a preview.")
        #expect(UseButtonAsk.line(use: "Dim", hear: "Play") == "Use is dim, and Play is on a preview.")
        #expect(UseButtonAsk.line(use: "Dim", hear: "Stop") == "Use is dim, and Stop is on a preview.")
        #expect(ready.boltCaption(at: 0) == "Use")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Hear: Stop")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(UseButtonDraw.plan(use: "Ready", hear: "Hidden")) == ["Use", "Can't"])
        #expect(UseButtonAsk.line(use: "Hidden", hear: "Play") == "I can't read the use voice button.")
    }

    @Test func theVoiceDesignAndTheAddRoutineStayOffThisAsk() {
        #expect(UseButtonAsk.matches("what does the use voice button say"))
        #expect(UseButtonAsk.matches("Hey Zeus, does the use voice button say use?"))
        #expect(UseButtonAsk.matches("how's the use voice button set"))
        #expect(UseButtonAsk.matches("is use dim on a voice preview"))
        #expect(UseButtonAsk.matches("is the use voice button hidden"))
        #expect(!UseButtonAsk.matches("what does the voice design button say"))
        #expect(!UseButtonAsk.matches("is play on a voice preview"))
        #expect(!UseButtonAsk.matches("is the voice design button working"))
        #expect(!UseButtonAsk.matches("what does the add routine button say"))
    }
}
