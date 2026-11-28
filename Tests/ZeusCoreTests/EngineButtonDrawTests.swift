import Testing
@testable import ZeusCore

struct EngineButtonDrawTests {
    private func cards(_ plan: EngineButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheEngineButtonSays() {
        let mixed = EngineButtonDraw.plan(mac: "Down", cloud: "Key")
        #expect(cards(mixed) == ["Engine", "Mac: Down", "Cloud: Key"])
        #expect(EngineButtonAsk.line(mac: "Away", cloud: "Away") == "The engine buttons are hidden.")
        #expect(EngineButtonAsk.line(mac: "Down", cloud: "Key") == "On this Mac says Download, and Cloud says Add key.")
        #expect(EngineButtonAsk.line(mac: "Quiet", cloud: "Use") == "On this Mac has no engine button, and Cloud says Use.")
        #expect(EngineButtonAsk.line(mac: "Mixed", cloud: "Setup") == "On this Mac buttons are mixed, and Cloud says Set up.")
        #expect(mixed.boltCaption(at: 0) == "Engine")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Cloud: Key")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(EngineButtonDraw.plan(mac: "Away", cloud: "Use")) == ["Engine", "Can't"])
        #expect(EngineButtonAsk.line(mac: "Down", cloud: "Away") == "I can't read the engine button.")
    }

    @Test func theSpeechKeyAndTheAboutPageStayOffThisAsk() {
        #expect(EngineButtonAsk.matches("what does the engine button say"))
        #expect(EngineButtonAsk.matches("Hey Zeus, does the engine button say download?"))
        #expect(EngineButtonAsk.matches("how's the engine button set"))
        #expect(EngineButtonAsk.matches("does the engine button say add key"))
        #expect(EngineButtonAsk.matches("is the engine button hidden"))
        #expect(!EngineButtonAsk.matches("what does the speech key button say"))
        #expect(!EngineButtonAsk.matches("does the speech key button say cancel"))
        #expect(!EngineButtonAsk.matches("is the elevenlabs speech key open"))
        #expect(!EngineButtonAsk.matches("what does the about page button say"))
    }
}
