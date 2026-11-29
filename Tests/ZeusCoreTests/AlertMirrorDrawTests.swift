import Testing
@testable import ZeusCore

struct AlertMirrorDrawTests {
    private func cards(_ plan: AlertMirrorDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theMirrorAndTheClearMark() {
        let off = AlertMirrorDraw.plan(show: "Off", cleared: "None")
        #expect(cards(off) == ["Mirror", "Show: Off", "Cleared: None"])
        #expect(AlertMirrorAsk.line(show: "Off", cleared: "None") == "Notch alerts are off, and nothing has been cleared.")
        #expect(off.boltCaption(at: 0) == "Mirror")
        #expect(off.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Cleared: None")
        #expect(off.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(AlertMirrorAsk.line(show: "On", cleared: "None") == "Notch alerts are on, and nothing has been cleared.")
        #expect(AlertMirrorAsk.line(show: "On", cleared: "Marked") == "Notch alerts are on, and older alerts were cleared.")
        #expect(AlertMirrorAsk.line(show: "Off", cleared: "Marked") == "Notch alerts are off, and older alerts were cleared.")
        #expect(cards(AlertMirrorDraw.plan(show: "Maybe", cleared: "None")) == ["Mirror", "Can't"])
        #expect(AlertMirrorAsk.line(show: "On", cleared: "All") == "I can't read the notch alerts.")
    }

    @Test func aWaitingCountStaysOffThisAsk() {
        #expect(AlertMirrorAsk.matches("are notch alerts on"))
        #expect(AlertMirrorAsk.matches("Hey Zeus, have alerts been cleared?"))
        #expect(AlertMirrorAsk.matches("how is the notification mirror set"))
        #expect(!AlertMirrorAsk.matches("how many notifications"))
        #expect(!AlertMirrorAsk.matches("how are system notifications set"))
        #expect(!AlertMirrorAsk.matches("is music keeping the display awake"))
        #expect(!AlertMirrorAsk.matches("what is the equaliser doing"))
    }
}
