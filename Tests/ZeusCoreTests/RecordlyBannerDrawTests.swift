import Testing
@testable import ZeusCore

struct RecordlyBannerDrawTests {
    private func cards(_ plan: RecordlyBannerDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherRecordlyHasANotice() {
        let retry = RecordlyBannerDraw.plan(permit: "Off", note: "Retry")
        #expect(cards(retry) == ["Banner", "Permit: Off", "Note: Retry"])
        #expect(RecordlyBannerAsk.line(permit: "On", note: "None") == "Screen Recording is on, and Recordly has no notice.")
        #expect(RecordlyBannerAsk.line(permit: "Off", note: "None") == "Screen Recording is off, and Recordly has no notice.")
        #expect(RecordlyBannerAsk.line(permit: "On", note: "Notice") == "Screen Recording is on, and Recordly has a notice.")
        #expect(RecordlyBannerAsk.line(permit: "Off", note: "Notice") == "Screen Recording is off, and Recordly has a notice.")
        #expect(RecordlyBannerAsk.line(permit: "On", note: "Retry") == "Screen Recording is on, and Recordly is offering to try again.")
        #expect(RecordlyBannerAsk.line(permit: "Off", note: "Retry") == "Screen Recording is off, and Recordly is offering to try again.")
        #expect(retry.boltCaption(at: 0) == "Banner")
        #expect(retry.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Note: Retry")
        #expect(retry.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RecordlyBannerDraw.plan(permit: "Maybe", note: "None")) == ["Banner", "Can't"])
        #expect(RecordlyBannerAsk.line(permit: "On", note: "Error") == "I can't read the Recordly notices.")
    }

    @Test func aLiveRecordingStaysOffThisAsk() {
        #expect(RecordlyBannerAsk.matches("does recordly have a notice"))
        #expect(RecordlyBannerAsk.matches("Hey Zeus, is recordly offering to try again?"))
        #expect(RecordlyBannerAsk.matches("how's the recordly notice set"))
        #expect(RecordlyBannerAsk.matches("is screen recording off for recordly"))
        #expect(!RecordlyBannerAsk.matches("is screen recording on"))
        #expect(!RecordlyBannerAsk.matches("can you see the screen"))
        #expect(!RecordlyBannerAsk.matches("is recordly recording"))
        #expect(!RecordlyBannerAsk.matches("what does the recordly clock say"))
        #expect(!RecordlyBannerAsk.matches("is recordly on the closed wings"))
        #expect(!RecordlyBannerAsk.matches("what stage is scribe on"))
    }
}
