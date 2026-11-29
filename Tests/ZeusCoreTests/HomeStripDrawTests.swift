import Testing
@testable import ZeusCore

struct HomeStripDrawTests {
    private func cards(_ plan: HomeStripDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheHomeStripButtonSays() {
        let timed = HomeStripDraw.plan(cup: "Timed", cell: "Low")
        #expect(cards(timed) == ["Strip", "Cup: Timed", "Cell: Low"])
        #expect(HomeStripAsk.line(cup: "Away", cell: "Hidden") == "The Home strip is not up, so Add 15 minutes and End keep-awake are hidden.")
        #expect(HomeStripAsk.line(cup: "Edit", cell: "Hidden") == "Home is being customized, so Add 15 minutes and End keep-awake are hidden.")
        #expect(HomeStripAsk.line(cup: "Quiet", cell: "Charge") == "The Home strip has a charging chip, and the keep-awake buttons are hidden.")
        #expect(HomeStripAsk.line(cup: "Open", cell: "Hidden") == "The Home strip says End keep-awake, and Add 15 minutes is hidden.")
        #expect(HomeStripAsk.line(cup: "Timed", cell: "Low") == "The Home strip says Add 15 minutes and End keep-awake, beside a low battery chip.")
        #expect(timed.boltCaption(at: 0) == "Strip")
        #expect(timed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Cell: Low")
        #expect(timed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HomeStripDraw.plan(cup: "Quiet", cell: "Hidden")) == ["Strip", "Can't"])
        #expect(HomeStripAsk.line(cup: "Timed", cell: "Gone") == "I can't read the Home strip buttons.")
    }

    @Test func theBatteryCardAndTheSessionStayOffThisAsk() {
        #expect(HomeStripAsk.matches("what does the home strip button say"))
        #expect(HomeStripAsk.matches("Hey Zeus, is add 15 minutes on the home strip?"))
        #expect(HomeStripAsk.matches("how's the home strip button set"))
        #expect(HomeStripAsk.matches("is a battery chip on the home strip"))
        #expect(!HomeStripAsk.matches("is keep awake running"))
        #expect(!HomeStripAsk.matches("is the battery card on home"))
        #expect(!HomeStripAsk.matches("what does the battery card say"))
        #expect(!HomeStripAsk.matches("which keep awake chip is on"))
        #expect(!HomeStripAsk.matches("is keep awake open ended"))
        #expect(!HomeStripAsk.matches("is the shuffle button on the music page"))
    }
}
