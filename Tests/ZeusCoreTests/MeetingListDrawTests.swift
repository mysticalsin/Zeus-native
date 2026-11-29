import Testing
@testable import ZeusCore

struct MeetingListDrawTests {
    private func cards(_ plan: MeetingListDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyMeetingsAreSavedAndHowManyToday() {
        let empty = MeetingListDraw.plan(saved: "0", today: "0")
        #expect(cards(empty) == ["Meetings", "Saved: 0", "Today: 0"])
        #expect(MeetingListAsk.line(saved: "0", today: "0") == "No meetings are saved.")
        #expect(empty.boltCaption(at: 0) == "Meetings")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Today: 0")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(MeetingListAsk.line(saved: "1", today: "0") == "1 meeting is saved, and none were saved today.")
        #expect(MeetingListAsk.line(saved: "1", today: "1") == "1 meeting is saved, and it was saved today.")
        #expect(MeetingListAsk.line(saved: "4", today: "1") == "4 meetings are saved, and 1 was saved today.")
        #expect(MeetingListAsk.line(saved: "4", today: "4") == "4 meetings are saved, and all were saved today.")
        #expect(cards(MeetingListDraw.plan(saved: "1", today: "2")) == ["Meetings", "Can't"])
        #expect(MeetingListAsk.line(saved: "1000", today: "0") == "I can't read the saved meetings.")
    }

    @Test func aLiveRecordingStaysOffThisAsk() {
        #expect(MeetingListAsk.matches("how many meetings are saved"))
        #expect(MeetingListAsk.matches("Hey Zeus, were any meetings saved today?"))
        #expect(MeetingListAsk.matches("how many scribe meetings are saved"))
        #expect(!MeetingListAsk.matches("is scribe recording"))
        #expect(!MeetingListAsk.matches("how is scribe set"))
        #expect(!MeetingListAsk.matches("how many dictations are saved"))
        #expect(!MeetingListAsk.matches("is the to do line empty"))
    }
}
