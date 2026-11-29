import Testing
@testable import ZeusCore

struct RecordlyScreenDrawTests {
    private func cards(_ plan: RecordlyScreenDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theScreenAndWhetherARecordingIsOpen() {
        let idle = RecordlyScreenDraw.plan(screen: "Capture", reel: "None")
        #expect(cards(idle) == ["Stage", "Screen: Capture", "Reel: None"])
        #expect(RecordlyScreenAsk.line(screen: "Capture", reel: "None") == "Recordly is on the capture screen, and no recording is open.")
        #expect(idle.boltCaption(at: 0) == "Stage")
        #expect(idle.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Reel: None")
        #expect(idle.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(RecordlyScreenAsk.line(screen: "Capture", reel: "Saved") == "Recordly is on the capture screen, and a recording is open.")
        #expect(RecordlyScreenAsk.line(screen: "Editor", reel: "Saved") == "Recordly is in the editor, and a recording is open.")
        #expect(RecordlyScreenAsk.line(screen: "Failed", reel: "None") == "Recordly could not finish, and no recording is open.")
        #expect(RecordlyScreenAsk.line(screen: "Failed", reel: "Saved") == "Recordly could not finish, and a recording is still open.")
        #expect(cards(RecordlyScreenDraw.plan(screen: "Editor", reel: "None")) == ["Stage", "Can't"])
        #expect(RecordlyScreenAsk.line(screen: "Notes", reel: "Saved") == "I can't read the Recordly screen.")
    }

    @Test func aLiveRecordingStaysOffThisAsk() {
        #expect(RecordlyScreenAsk.matches("which recordly screen is open"))
        #expect(RecordlyScreenAsk.matches("Hey Zeus, is the recordly editor open?"))
        #expect(RecordlyScreenAsk.matches("is a recording open in recordly"))
        #expect(!RecordlyScreenAsk.matches("is recordly recording"))
        #expect(!RecordlyScreenAsk.matches("what does recordly capture"))
        #expect(!RecordlyScreenAsk.matches("how is recordly export set"))
        #expect(!RecordlyScreenAsk.matches("is the clipboard search empty"))
    }
}
