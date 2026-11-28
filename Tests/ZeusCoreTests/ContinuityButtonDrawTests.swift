import Testing
@testable import ZeusCore

struct ContinuityButtonDrawTests {
    private func cards(_ plan: ContinuityButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheContinuityButtonSays() {
        let home = ContinuityButtonDraw.plan(app: "Ready", hold: "Pause", home: "Shown")
        #expect(cards(home) == ["Buttons", "App: Ready", "Hold: Pause", "Home: Shown"])
        #expect(ContinuityButtonAsk.line(app: "Missing", hold: "Hidden", home: "Hidden") == "The Continuity button says Install Beamer.")
        #expect(ContinuityButtonAsk.line(app: "Stopped", hold: "Hidden", home: "Hidden") == "The Continuity button says Start Beamer.")
        #expect(ContinuityButtonAsk.line(app: "Access", hold: "Hidden", home: "Hidden") == "The Continuity button says Open Beamer.")
        #expect(ContinuityButtonAsk.line(app: "Ready", hold: "Pause", home: "Hidden") == "Continuity can open Beamer, and the other button says Pause.")
        #expect(ContinuityButtonAsk.line(app: "Ready", hold: "Resume", home: "Hidden") == "Continuity can open Beamer, and the other button says Resume.")
        #expect(ContinuityButtonAsk.line(app: "Ready", hold: "Pause", home: "Shown") == "Continuity can open Beamer, the other button says Pause, and Bring input home is on the page.")
        #expect(ContinuityButtonAsk.line(app: "Ready", hold: "Resume", home: "Shown") == "Continuity can open Beamer, the other button says Resume, and Bring input home is on the page.")
        #expect(home.boltCaption(at: 0) == "Buttons")
        #expect(home.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Home: Shown")
        #expect(home.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ContinuityButtonDraw.plan(app: "Missing", hold: "Pause", home: "Hidden")) == ["Buttons", "Can't"])
        #expect(cards(ContinuityButtonDraw.plan(app: "Ready", hold: "Hidden", home: "Shown")) == ["Buttons", "Can't"])
        #expect(ContinuityButtonAsk.line(app: "Gone", hold: "Hidden", home: "Hidden") == "I can't read the Continuity buttons.")
    }

    @Test func whereTheKeyboardIsStaysOffThisAsk() {
        #expect(ContinuityButtonAsk.matches("what does the continuity button say"))
        #expect(ContinuityButtonAsk.matches("Hey Zeus, is bring input home on the continuity page?"))
        #expect(ContinuityButtonAsk.matches("how's the continuity button set"))
        #expect(ContinuityButtonAsk.matches("does continuity say resume"))
        #expect(!ContinuityButtonAsk.matches("where is my keyboard"))
        #expect(!ContinuityButtonAsk.matches("how is beamer"))
        #expect(!ContinuityButtonAsk.matches("beamer"))
        #expect(!ContinuityButtonAsk.matches("how many machines are paired"))
        #expect(!ContinuityButtonAsk.matches("which equaliser preset is saved"))
        #expect(!ContinuityButtonAsk.matches("could memory settings be read"))
    }
}
