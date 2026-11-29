import Testing
@testable import ZeusCore

struct NotchShapeDrawTests {
    private func cards(_ plan: NotchShapeDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheNotchIsOpenAndWhichCardIsShowing() {
        let peek = NotchShapeDraw.plan(shape: "Peek", face: "Ask")
        #expect(cards(peek) == ["Notch", "Shape: Peek", "Face: Ask"])
        #expect(NotchShapeAsk.line(shape: "Peek", face: "Ask") == "The notch is peeked, and it is asking you.")
        #expect(peek.boltCaption(at: 0) == "Notch")
        #expect(peek.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Face: Ask")
        #expect(peek.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(NotchShapeAsk.line(shape: "Closed", face: "None") == "The notch is closed.")
        #expect(NotchShapeAsk.line(shape: "Closed", face: "Alert") == "The notch is closed, and an alert is waiting under it.")
        #expect(NotchShapeAsk.line(shape: "Peek", face: "None") == "The notch is peeked, and no card is open.")
        #expect(NotchShapeAsk.line(shape: "Peek", face: "Done") == "The notch is peeked, and an agent just finished.")
        #expect(NotchShapeAsk.line(shape: "Peek", face: "Trouble") == "The notch is peeked, and an agent needs help.")
        #expect(NotchShapeAsk.line(shape: "Peek", face: "Edit") == "The notch is peeked, and a change is waiting.")
        #expect(NotchShapeAsk.line(shape: "Peek", face: "Work") == "The notch is peeked, and work is showing behind.")
        #expect(NotchShapeAsk.line(shape: "Peek", face: "Recap") == "The notch is peeked, and a welcome back is showing.")
        #expect(NotchShapeAsk.line(shape: "Panel", face: "Page") == "The notch is open to a page.")
        #expect(cards(NotchShapeDraw.plan(shape: "Panel", face: "None")) == ["Notch", "Can't"])
        #expect(cards(NotchShapeDraw.plan(shape: "Closed", face: "Ask")) == ["Notch", "Can't"])
        #expect(cards(NotchShapeDraw.plan(shape: "Peek", face: "Page")) == ["Notch", "Can't"])
        #expect(NotchShapeAsk.line(shape: "Panel", face: "Alert") == "I can't read the notch.")
    }

    @Test func theOpenTabStaysOffThisAsk() {
        #expect(NotchShapeAsk.matches("is the notch open"))
        #expect(NotchShapeAsk.matches("Hey Zeus, is the notch closed?"))
        #expect(NotchShapeAsk.matches("how's the notch shape set"))
        #expect(NotchShapeAsk.matches("is a notch card open"))
        #expect(!NotchShapeAsk.matches("how does the notch open"))
        #expect(!NotchShapeAsk.matches("how does the notch close"))
        #expect(!NotchShapeAsk.matches("where is the notch"))
        #expect(!NotchShapeAsk.matches("which tab is open"))
        #expect(!NotchShapeAsk.matches("is the more menu open"))
        #expect(!NotchShapeAsk.matches("how many world clock cities"))
    }
}
