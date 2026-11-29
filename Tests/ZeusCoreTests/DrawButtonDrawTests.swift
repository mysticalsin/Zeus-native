import Testing
@testable import ZeusCore

struct DrawButtonDrawTests {
    private func cards(_ plan: DrawButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDrawnNotchButtonSays() {
        let ready = DrawButtonDraw.plan(face: "Calibrate", adjust: "Hidden")
        #expect(cards(ready) == ["Draw", "Face: Calibrate", "Adjust: Hidden"])
        #expect(DrawButtonAsk.line(face: "Away", adjust: "Away") == "The drawn notch buttons are hidden.")
        #expect(DrawButtonAsk.line(face: "Hidden", adjust: "Hidden") == "Calibrate, Choose displays, Reset, Cancel, and Done are hidden.")
        #expect(DrawButtonAsk.line(face: "Calibrate", adjust: "Hidden") == "The button says Calibrate, and Reset, Cancel, and Done are hidden.")
        #expect(DrawButtonAsk.line(face: "Choose", adjust: "Hidden") == "The button says Choose displays, and Reset, Cancel, and Done are hidden.")
        #expect(DrawButtonAsk.line(face: "Hidden", adjust: "Shown") == "The buttons say Reset, Cancel, and Done, and Calibrate and Choose displays are hidden.")
        #expect(ready.boltCaption(at: 0) == "Draw")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Adjust: Hidden")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DrawButtonDraw.plan(face: "Calibrate", adjust: "Shown")) == ["Draw", "Can't"])
        #expect(DrawButtonAsk.line(face: "Calibrate", adjust: "Shown") == "I can't read the drawn notch button.")
    }

    @Test func theNotchSizeAndTheTodayButtonStayOffThisAsk() {
        #expect(DrawButtonAsk.matches("what does the drawn notch button say"))
        #expect(DrawButtonAsk.matches("Hey Zeus, does the drawn notch button say calibrate?"))
        #expect(DrawButtonAsk.matches("how's the drawn notch button set"))
        #expect(DrawButtonAsk.matches("does the drawn notch button say choose displays"))
        #expect(DrawButtonAsk.matches("is the drawn notch button hidden"))
        #expect(!DrawButtonAsk.matches("how big is the drawn notch"))
        #expect(!DrawButtonAsk.matches("what is the drawn notch"))
        #expect(!DrawButtonAsk.matches("is the drawn notch shown"))
        #expect(!DrawButtonAsk.matches("how is the notchless shape"))
        #expect(!DrawButtonAsk.matches("how is the closed notch set"))
        #expect(!DrawButtonAsk.matches("what does the today button say"))
    }
}
