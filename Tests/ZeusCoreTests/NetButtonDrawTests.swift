import Testing
@testable import ZeusCore

struct NetButtonDrawTests {
    private func cards(_ plan: NetButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheFlingSettingsButtonSays() {
        let both = NetButtonDraw.plan(page: "Shown", mac: "Shown")
        #expect(cards(both) == ["Net", "Page: Shown", "Mac: Shown"])
        #expect(NetButtonAsk.line(page: "Hidden", mac: "Hidden") == "Open System Settings is hidden, and Remove is hidden.")
        #expect(NetButtonAsk.line(page: "Shown", mac: "Hidden") == "The button says Open System Settings, and Remove is hidden.")
        #expect(NetButtonAsk.line(page: "Hidden", mac: "Shown") == "Open System Settings is hidden, and Remove is on a paired Mac.")
        #expect(both.boltCaption(at: 0) == "Net")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Mac: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(NetButtonDraw.plan(page: "Gone", mac: "Hidden")) == ["Net", "Can't"])
        #expect(NetButtonAsk.line(page: "Shown", mac: "Away") == "I can't read the Fling settings buttons.")
    }

    @Test func theStripAndTheDictationTestStayOffThisAsk() {
        #expect(NetButtonAsk.matches("what does the fling settings button say"))
        #expect(NetButtonAsk.matches("Hey Zeus, is open system settings on the fling page?"))
        #expect(NetButtonAsk.matches("how's the fling settings button set"))
        #expect(NetButtonAsk.matches("is remove on a paired mac"))
        #expect(!NetButtonAsk.matches("how is fling set"))
        #expect(!NetButtonAsk.matches("what does the fling strip button say"))
        #expect(!NetButtonAsk.matches("how many macs are paired"))
        #expect(!NetButtonAsk.matches("what does the dictation test button say"))
        #expect(!NetButtonAsk.matches("what does the vocabulary button say"))
    }
}
