import Testing
@testable import ZeusCore

struct ReceiptButtonDrawTests {
    private func cards(_ plan: ReceiptButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheActionReceiptButtonSays() {
        let held = ReceiptButtonDraw.plan(place: "Held", kind: "Copy")
        #expect(cards(held) == ["Receipt", "Place: Held", "Kind: Copy"])
        #expect(ReceiptButtonAsk.line(place: "Away", kind: "Hidden") == "There is no action receipt, so Undo is hidden.")
        #expect(ReceiptButtonAsk.line(place: "Page", kind: "Note") == "The page says Note saved, and the button says Undo.")
        #expect(ReceiptButtonAsk.line(place: "Wing", kind: "Said") == "The closed wing says Dictated, and the button says Undo.")
        #expect(ReceiptButtonAsk.line(place: "Held", kind: "Copy") == "A Copied receipt is waiting, and Undo is not on screen.")
        #expect(held.boltCaption(at: 0) == "Receipt")
        #expect(held.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Kind: Copy")
        #expect(held.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ReceiptButtonDraw.plan(place: "Away", kind: "Note")) == ["Receipt", "Can't"])
        #expect(ReceiptButtonAsk.line(place: "Page", kind: "Gone") == "I can't read the action receipt button.")
    }

    @Test func theClosedWingsAndTheHomeStripStayOffThisAsk() {
        #expect(ReceiptButtonAsk.matches("what does the action receipt button say"))
        #expect(ReceiptButtonAsk.matches("Hey Zeus, is undo on the action receipt?"))
        #expect(ReceiptButtonAsk.matches("how's the action receipt button set"))
        #expect(ReceiptButtonAsk.matches("is a copied receipt waiting"))
        #expect(!ReceiptButtonAsk.matches("what are the closed wings showing"))
        #expect(!ReceiptButtonAsk.matches("are the closed wings empty"))
        #expect(!ReceiptButtonAsk.matches("what does the home strip button say"))
        #expect(!ReceiptButtonAsk.matches("is add 15 minutes on the home strip"))
        #expect(!ReceiptButtonAsk.matches("is the shuffle button on the music page"))
    }
}
