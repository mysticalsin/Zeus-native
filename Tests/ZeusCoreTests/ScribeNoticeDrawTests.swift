import Testing
@testable import ZeusCore

struct ScribeNoticeDrawTests {
    private func cards(_ plan: ScribeNoticeDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whichScribeNoticeIsShowingAndHowManyAreWaiting() {
        let waiting = ScribeNoticeDraw.plan(front: "Unsaved", more: "2")
        #expect(cards(waiting) == ["Notices", "Front: Unsaved", "More: 2"])
        #expect(ScribeNoticeAsk.line(front: "Unsaved", more: "2") == "Scribe is showing a meeting that is not saved, and 2 more notices are waiting.")
        #expect(waiting.boltCaption(at: 0) == "Notices")
        #expect(waiting.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "More: 2")
        #expect(waiting.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ScribeNoticeAsk.line(front: "Clear", more: "None") == "Scribe has no storage notices.")
        #expect(ScribeNoticeAsk.line(front: "Unsaved", more: "0") == "Scribe is showing a meeting that is not saved.")
        #expect(ScribeNoticeAsk.line(front: "Unsaved", more: "1") == "Scribe is showing a meeting that is not saved, and 1 more notice is waiting.")
        #expect(ScribeNoticeAsk.line(front: "Confirm", more: "0") == "Scribe is asking before it discards an unsaved meeting.")
        #expect(ScribeNoticeAsk.line(front: "Load", more: "0") == "Scribe could not load a meeting.")
        #expect(ScribeNoticeAsk.line(front: "Cleanup", more: "0") == "Scribe could not clean up a recording.")
        #expect(ScribeNoticeAsk.line(front: "Checkpoint", more: "0") == "Scribe could not save a checkpoint.")
        #expect(ScribeNoticeAsk.line(front: "Delete", more: "3") == "Scribe could not delete a meeting, and 3 more notices are waiting.")
        #expect(cards(ScribeNoticeDraw.plan(front: "Clear", more: "1")) == ["Notices", "Can't"])
        #expect(cards(ScribeNoticeDraw.plan(front: "Load", more: "None")) == ["Notices", "Can't"])
        #expect(ScribeNoticeAsk.line(front: "Unsaved", more: "100") == "I can't read the Scribe notices.")
    }

    @Test func aLiveRecordingStaysOffThisAsk() {
        #expect(ScribeNoticeAsk.matches("does scribe have a storage notice"))
        #expect(ScribeNoticeAsk.matches("Hey Zeus, is a scribe meeting unsaved?"))
        #expect(ScribeNoticeAsk.matches("how's the scribe notices set"))
        #expect(ScribeNoticeAsk.matches("is scribe asking before a discard"))
        #expect(!ScribeNoticeAsk.matches("is scribe recording"))
        #expect(!ScribeNoticeAsk.matches("how is scribe set"))
        #expect(!ScribeNoticeAsk.matches("how many meetings are saved"))
        #expect(!ScribeNoticeAsk.matches("how many meeting decisions"))
        #expect(!ScribeNoticeAsk.matches("is the open event all day"))
        #expect(!ScribeNoticeAsk.matches("how many clipboard text items"))
    }
}
