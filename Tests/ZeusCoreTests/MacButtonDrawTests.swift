import Testing
@testable import ZeusCore

struct MacButtonDrawTests {
    private func cards(_ plan: MacButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheLocalModelButtonSays() {
        let open = MacButtonDraw.plan(ollama: "Start", studio: "Install")
        #expect(cards(open) == ["Mac", "Ollama: Start", "Studio: Install"])
        #expect(MacButtonAsk.line(ollama: "Away", studio: "Away") == "The local model buttons are hidden.")
        #expect(MacButtonAsk.line(ollama: "Start", studio: "Install") == "The Ollama button says Start, and the LM Studio button says Install. Check again is beside each.")
        #expect(MacButtonAsk.line(ollama: "Live", studio: "Busy") == "The Ollama button is hidden, and the LM Studio button is working. Check again is beside each.")
        #expect(MacButtonAsk.line(ollama: "Busy", studio: "Start") == "The Ollama button is working, and the LM Studio button says Start. Check again is beside each.")
        #expect(open.boltCaption(at: 0) == "Mac")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Studio: Install")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MacButtonDraw.plan(ollama: "Away", studio: "Start")) == ["Mac", "Can't"])
        #expect(MacButtonAsk.line(ollama: "Start", studio: "Away") == "I can't read the local model button.")
    }

    @Test func theAppRowAndThePolyglotBannerStayOffThisAsk() {
        #expect(MacButtonAsk.matches("what does the local model button say"))
        #expect(MacButtonAsk.matches("Hey Zeus, does the ollama button say start?"))
        #expect(MacButtonAsk.matches("how's the local model button set"))
        #expect(MacButtonAsk.matches("does the lm studio button say install"))
        #expect(MacButtonAsk.matches("is the local model button working"))
        #expect(!MacButtonAsk.matches("what does the app row button say"))
        #expect(!MacButtonAsk.matches("what does the agent connect button say"))
        #expect(!MacButtonAsk.matches("what does the polyglot banner button say"))
        #expect(!MacButtonAsk.matches("what does the install row button say"))
    }
}
