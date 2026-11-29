import Testing
@testable import ZeusCore

struct BandShapeDrawTests {
    private func cards(_ plan: BandShapeDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whichEqualiserPresetIsSaved() {
        let mixed = BandShapeDraw.plan(book: "Ready", face: "Mixed", loud: "Split")
        #expect(cards(mixed) == ["Shape", "Book: Ready", "Face: Mixed", "Loud: Split"])
        #expect(BandShapeAsk.line(book: "Unread", face: "Hidden", loud: "Hidden") == "The saved equaliser shapes could not be read.")
        #expect(BandShapeAsk.line(book: "Empty", face: "Hidden", loud: "Hidden") == "No apps are saved, so there is no equaliser shape.")
        #expect(BandShapeAsk.line(book: "Ready", face: "Flat", loud: "Full") == "Every saved app is flat, and the volume is full.")
        #expect(BandShapeAsk.line(book: "Ready", face: "Bass", loud: "Cut") == "Every saved app is more bass, and the volume is turned down.")
        #expect(BandShapeAsk.line(book: "Ready", face: "Voice", loud: "Full") == "Every saved app is a clear voice, and the volume is full.")
        #expect(BandShapeAsk.line(book: "Ready", face: "Custom", loud: "Full") == "Every saved app has a custom shape, and the volume is full.")
        #expect(BandShapeAsk.line(book: "Ready", face: "Mixed", loud: "Split") == "The saved equaliser shapes are mixed, and the volumes are split.")
        #expect(mixed.boltCaption(at: 0) == "Shape")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Loud: Split")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(BandShapeDraw.plan(book: "Empty", face: "Flat", loud: "Hidden")) == ["Shape", "Can't"])
        #expect(cards(BandShapeDraw.plan(book: "Ready", face: "Hidden", loud: "Full")) == ["Shape", "Can't"])
        #expect(BandShapeAsk.line(book: "Ready", face: "Jazz", loud: "Full") == "I can't read the saved equaliser shapes.")
    }

    @Test func theLiveEqualiserAndTheSwitchStayOffThisAsk() {
        #expect(BandShapeAsk.matches("which equaliser preset is saved"))
        #expect(BandShapeAsk.matches("Hey Zeus, are the saved equaliser volumes full?"))
        #expect(BandShapeAsk.matches("how's the saved equaliser shape set"))
        #expect(BandShapeAsk.matches("is the saved equaliser flat"))
        #expect(!BandShapeAsk.matches("how is the equaliser set"))
        #expect(!BandShapeAsk.matches("what is the equaliser doing"))
        #expect(!BandShapeAsk.matches("is per app sound on"))
        #expect(!BandShapeAsk.matches("is the equaliser running"))
        #expect(!BandShapeAsk.matches("could memory settings be read"))
        #expect(!BandShapeAsk.matches("when do routines run"))
    }
}
