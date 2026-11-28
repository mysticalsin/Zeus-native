import Testing
@testable import ZeusCore

struct MeetingNotesDrawTests {
    private func cards(_ plan: MeetingNotesDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyDecisionsAndActionItemsAreOnTheNotes() {
        let hidden = MeetingNotesDraw.plan(see: "Hidden", decisions: "Hidden", actions: "Hidden")
        #expect(cards(hidden) == ["Notes", "See: Hidden", "Decisions: Hidden", "Actions: Hidden"])
        #expect(MeetingNotesAsk.line(see: "Hidden", decisions: "Hidden", actions: "Hidden") == "No meeting notes are open.")
        #expect(hidden.boltCaption(at: 0) == "Notes")
        #expect(hidden.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Actions: Hidden")
        #expect(hidden.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(MeetingNotesAsk.line(see: "Writing", decisions: "Hidden", actions: "Hidden") == "Meeting notes are still being written.")
        #expect(MeetingNotesAsk.line(see: "Ready", decisions: "0", actions: "0") == "The meeting notes have no decisions and no action items.")
        #expect(MeetingNotesAsk.line(see: "Ready", decisions: "1", actions: "0") == "The meeting notes have 1 decision and no action items.")
        #expect(MeetingNotesAsk.line(see: "Ready", decisions: "0", actions: "1") == "The meeting notes have no decisions and 1 action item.")
        #expect(MeetingNotesAsk.line(see: "Ready", decisions: "3", actions: "2") == "The meeting notes have 3 decisions and 2 action items.")
        #expect(MeetingNotesAsk.line(see: "Ready", decisions: "1", actions: "1") == "The meeting notes have 1 decision and 1 action item.")
        #expect(cards(MeetingNotesDraw.plan(see: "Hidden", decisions: "1", actions: "0")) == ["Notes", "Can't"])
        #expect(MeetingNotesAsk.line(see: "Ready", decisions: "100", actions: "0") == "I can't read the meeting notes.")
    }

    @Test func aSavedMeetingCountStaysOffThisAsk() {
        #expect(MeetingNotesAsk.matches("how many meeting decisions"))
        #expect(MeetingNotesAsk.matches("Hey Zeus, are there meeting action items?"))
        #expect(MeetingNotesAsk.matches("how are the meeting notes set"))
        #expect(!MeetingNotesAsk.matches("how many meetings are saved"))
        #expect(!MeetingNotesAsk.matches("is scribe recording"))
        #expect(!MeetingNotesAsk.matches("how is scribe set"))
        #expect(!MeetingNotesAsk.matches("how far through the track"))
        #expect(!MeetingNotesAsk.matches("is a session reply open"))
    }
}
