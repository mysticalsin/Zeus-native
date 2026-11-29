import Testing
@testable import ZeusCore

struct UpNextDrawTests {
    private func cards(_ plan: UpNextDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAMeetingIsWaitingAndThePeopleRowFits() {
        let some = UpNextDraw.plan(see: "Waiting", people: "6", row: "Some")
        #expect(cards(some) == ["Wait", "See: Waiting", "People: 6", "Row: Some"])
        #expect(UpNextAsk.line(see: "Waiting", people: "6", row: "Some") == "A meeting is waiting, with 6 people, and the row has the first 4.")
        #expect(some.boltCaption(at: 0) == "Wait")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Row: Some")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(UpNextAsk.line(see: "Hidden", people: "Hidden", row: "Hidden") == "The up next card is not on screen.")
        #expect(UpNextAsk.line(see: "Ready", people: "Hidden", row: "Hidden") == "Scribe is ready, and no meeting is waiting.")
        #expect(UpNextAsk.line(see: "Waiting", people: "0", row: "None") == "A meeting is waiting, and no people are listed.")
        #expect(UpNextAsk.line(see: "Waiting", people: "1", row: "All") == "A meeting is waiting, with 1 person, and the row has them.")
        #expect(UpNextAsk.line(see: "Waiting", people: "4", row: "All") == "A meeting is waiting, with 4 people, and the row has all of them.")
        #expect(cards(UpNextDraw.plan(see: "Waiting", people: "4", row: "Some")) == ["Wait", "Can't"])
        #expect(cards(UpNextDraw.plan(see: "Waiting", people: "6", row: "All")) == ["Wait", "Can't"])
        #expect(cards(UpNextDraw.plan(see: "Ready", people: "1", row: "All")) == ["Wait", "Can't"])
        #expect(UpNextAsk.line(see: "Waiting", people: "100", row: "Some") == "I can't read the up next card.")
    }

    @Test func aLiveRecordingStaysOffThisAsk() {
        #expect(UpNextAsk.matches("is a meeting waiting on scribe"))
        #expect(UpNextAsk.matches("Hey Zeus, is scribe ready for a meeting?"))
        #expect(UpNextAsk.matches("how's the up next card set"))
        #expect(UpNextAsk.matches("is the people row cut off"))
        #expect(!UpNextAsk.matches("is scribe recording"))
        #expect(!UpNextAsk.matches("does scribe have a storage notice"))
        #expect(!UpNextAsk.matches("how many meeting decisions"))
        #expect(!UpNextAsk.matches("how many forecast days"))
        #expect(!UpNextAsk.matches("what does the play button say"))
        #expect(!UpNextAsk.matches("is today a busy day"))
    }
}
