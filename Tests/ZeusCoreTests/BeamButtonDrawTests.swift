import Testing
@testable import ZeusCore

struct BeamButtonDrawTests {
    private func cards(_ plan: BeamButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheBeamerCardButtonSays() {
        let ready = BeamButtonDraw.plan(lead: "Panel", swap: "Shown")
        #expect(cards(ready) == ["Beam", "Lead: Panel", "Swap: Shown"])
        #expect(BeamButtonAsk.line(lead: "Install", swap: "Hidden") == "The Beamer card says Install Beamer.")
        #expect(BeamButtonAsk.line(lead: "Soft", swap: "Hidden") == "The Beamer card says Install Beamer, and it is dim.")
        #expect(BeamButtonAsk.line(lead: "Start", swap: "Hidden") == "The Beamer card says Start Beamer, and Open window is beside it.")
        #expect(BeamButtonAsk.line(lead: "Held", swap: "Hidden") == "The Beamer card says Start Beamer, and Open window is beside it, and both are dim.")
        #expect(BeamButtonAsk.line(lead: "Ask", swap: "Hidden") == "The Beamer card says Machines panel, and Allow is on the page.")
        #expect(BeamButtonAsk.line(lead: "Wait", swap: "Hidden") == "The Beamer card says Machines panel, and it is dim, and Allow is on the page.")
        #expect(BeamButtonAsk.line(lead: "Panel", swap: "Hidden") == "The Beamer card says Machines panel, and Switch to is hidden.")
        #expect(BeamButtonAsk.line(lead: "Panel", swap: "Shown") == "The Beamer card says Machines panel, and Switch to is ready.")
        #expect(BeamButtonAsk.line(lead: "Quiet", swap: "Dim") == "The Beamer card says Machines panel, and it is dim, and Switch to is dim.")
        #expect(BeamButtonAsk.line(lead: "Quiet", swap: "Hidden") == "The Beamer card says Machines panel, and it is dim, and Switch to is hidden.")
        #expect(ready.boltCaption(at: 0) == "Beam")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Swap: Shown")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(BeamButtonDraw.plan(lead: "Panel", swap: "Dim")) == ["Beam", "Can't"])
        #expect(cards(BeamButtonDraw.plan(lead: "Install", swap: "Shown")) == ["Beam", "Can't"])
        #expect(BeamButtonAsk.line(lead: "Ask", swap: "Shown") == "I can't read the Beamer card button.")
    }

    @Test func thePauseButtonAndTheAirDropButtonStayOffThisAsk() {
        #expect(BeamButtonAsk.matches("what does the beamer card button say"))
        #expect(BeamButtonAsk.matches("Hey Zeus, does the beamer card say install beamer?"))
        #expect(BeamButtonAsk.matches("how's the beamer card button set"))
        #expect(BeamButtonAsk.matches("is switch to on the beamer card"))
        #expect(BeamButtonAsk.matches("is the beamer card button dim"))
        #expect(!BeamButtonAsk.matches("what does the beamer pause button say"))
        #expect(!BeamButtonAsk.matches("is the beamer pause button dim"))
        #expect(!BeamButtonAsk.matches("what does the continuity button say"))
        #expect(!BeamButtonAsk.matches("how is beamer set"))
        #expect(!BeamButtonAsk.matches("beamer settings"))
        #expect(!BeamButtonAsk.matches("is beamer running"))
        #expect(!BeamButtonAsk.matches("what does the airdrop button say"))
    }
}
