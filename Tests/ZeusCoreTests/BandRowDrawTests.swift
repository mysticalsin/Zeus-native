import Testing
@testable import ZeusCore

struct BandRowDrawTests {
    private func cards(_ plan: BandRowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAnEqualiserAppIsPlaying() {
        let mixed = BandRowDraw.plan(book: "Ready", play: "Some", skip: "Some")
        #expect(cards(mixed) == ["Rows", "Book: Ready", "Play: Some", "Skip: Some"])
        #expect(BandRowAsk.line(book: "Away", play: "Hidden", skip: "Hidden") == "Per-app sound has not been checked, so Playing and the shape switch are hidden.")
        #expect(BandRowAsk.line(book: "Empty", play: "Hidden", skip: "Hidden") == "No app is on the equaliser list.")
        #expect(BandRowAsk.line(book: "Ready", play: "None", skip: "None") == "No app is playing, and every app can be shaped.")
        #expect(BandRowAsk.line(book: "Ready", play: "Some", skip: "Some") == "Some apps are playing, and some apps are left out.")
        #expect(BandRowAsk.line(book: "Ready", play: "All", skip: "All") == "Every app is playing, and every app is left out, so the shape switch is hidden.")
        #expect(mixed.boltCaption(at: 0) == "Rows")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Skip: Some")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(BandRowDraw.plan(book: "Away", play: "Some", skip: "Hidden")) == ["Rows", "Can't"])
        #expect(cards(BandRowDraw.plan(book: "Ready", play: "Hidden", skip: "None")) == ["Rows", "Can't"])
        #expect(BandRowAsk.line(book: "Empty", play: "None", skip: "Hidden") == "I can't read the equaliser rows.")
    }

    @Test func theLiveStateAndTheSavedPresetStayOffThisAsk() {
        #expect(BandRowAsk.matches("is an equaliser app playing"))
        #expect(BandRowAsk.matches("Hey Zeus, are any equaliser apps left out?"))
        #expect(BandRowAsk.matches("how's the equaliser row set"))
        #expect(BandRowAsk.matches("is every equaliser app left out"))
        #expect(!BandRowAsk.matches("what is the equaliser doing"))
        #expect(!BandRowAsk.matches("which equaliser preset is saved"))
        #expect(!BandRowAsk.matches("is per app sound on"))
        #expect(!BandRowAsk.matches("how is the equaliser set"))
        #expect(!BandRowAsk.matches("what does a shelf stack say"))
        #expect(!BandRowAsk.matches("what does the chat pin say"))
    }
}
