import Testing
@testable import ZeusCore

struct ShelfMediaDrawTests {
    private func cards(_ plan: ShelfMediaDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyShelfFilesAreMediaAndHowManyAreOther() {
        let empty = ShelfMediaDraw.plan(media: "0", other: "0")
        #expect(cards(empty) == ["Media", "Media: 0", "Other: 0"])
        #expect(ShelfMediaAsk.line(media: "0", other: "0") == "No shelf files are media, and there are no other files.")
        #expect(empty.boltCaption(at: 0) == "Media")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Other: 0")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ShelfMediaAsk.line(media: "1", other: "0") == "1 shelf file is media, and there are no other files.")
        #expect(ShelfMediaAsk.line(media: "0", other: "1") == "No shelf files are media, and there is 1 other file.")
        #expect(ShelfMediaAsk.line(media: "0", other: "4") == "No shelf files are media, and there are 4 other files.")
        #expect(ShelfMediaAsk.line(media: "3", other: "1") == "3 shelf files are media, and there is 1 other file.")
        #expect(ShelfMediaAsk.line(media: "1", other: "1") == "1 shelf file is media, and there is 1 other file.")
        #expect(ShelfMediaAsk.line(media: "1000", other: "0") == "I can't read the shelf media.")
    }

    @Test func fileNamesStayOffThisAsk() {
        #expect(ShelfMediaAsk.matches("how many shelf files are media"))
        #expect(ShelfMediaAsk.matches("Hey Zeus, can a shelf file be transcribed?"))
        #expect(ShelfMediaAsk.matches("are any shelf files media"))
        #expect(!ShelfMediaAsk.matches("what is on the shelf"))
        #expect(!ShelfMediaAsk.matches("how many files on the shelf"))
        #expect(!ShelfMediaAsk.matches("how many shelf files are verified"))
        #expect(!ShelfMediaAsk.matches("how many reminders are showing"))
        #expect(!ShelfMediaAsk.matches("how many events are on this day"))
    }
}
