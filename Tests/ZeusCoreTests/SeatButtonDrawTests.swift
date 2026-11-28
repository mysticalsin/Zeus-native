import Testing
@testable import ZeusCore

struct SeatButtonDrawTests {
    private func cards(_ plan: SeatButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheLicenseCardButtonSays() {
        let both = SeatButtonDraw.plan(seat: "Again", key: "Ready")
        #expect(cards(both) == ["Seat", "Seat: Again", "Key: Ready"])
        #expect(SeatButtonAsk.line(seat: "Away", key: "Away") == "The license card is not up, so Activate a license and Use another license are hidden.")
        #expect(SeatButtonAsk.line(seat: "Hidden", key: "Ready") == "Use another license is hidden, and the other says Activate a license.")
        #expect(SeatButtonAsk.line(seat: "Hidden", key: "Dim") == "Use another license is hidden, and Activate a license is dim.")
        #expect(SeatButtonAsk.line(seat: "Use", key: "Hidden") == "The button says Use another license, and Activate a license is hidden.")
        #expect(SeatButtonAsk.line(seat: "Soft", key: "Hidden") == "The button says Use another license, and it is dim, and Activate a license is hidden.")
        #expect(SeatButtonAsk.line(seat: "Again", key: "Dim") == "The button says Try again, and Activate a license is dim.")
        #expect(SeatButtonAsk.line(seat: "Wait", key: "Dim") == "The button says Try again, and it is dim, and Activate a license is dim.")
        #expect(SeatButtonAsk.line(seat: "Wait", key: "Hidden") == "The button says Try again, and it is dim, and Activate a license is hidden.")
        #expect(both.boltCaption(at: 0) == "Seat")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Key: Ready")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SeatButtonDraw.plan(seat: "Use", key: "Ready")) == ["Seat", "Can't"])
        #expect(cards(SeatButtonDraw.plan(seat: "Wait", key: "Ready")) == ["Seat", "Can't"])
        #expect(SeatButtonAsk.line(seat: "Hidden", key: "Hidden") == "I can't read the license card button.")
    }

    @Test func theOtherLicensePageAndUndoStayOffThisAsk() {
        #expect(SeatButtonAsk.matches("what does the license card button say"))
        #expect(SeatButtonAsk.matches("Hey Zeus, does the license card say use another license?"))
        #expect(SeatButtonAsk.matches("how's the license card button set"))
        #expect(SeatButtonAsk.matches("does the license card say activate a license"))
        #expect(SeatButtonAsk.matches("is use another license dim"))
        #expect(!SeatButtonAsk.matches("what does the license button say"))
        #expect(!SeatButtonAsk.matches("does the license button say checking"))
        #expect(!SeatButtonAsk.matches("is deactivate on the license page"))
        #expect(!SeatButtonAsk.matches("what does the undo button say"))
        #expect(!SeatButtonAsk.matches("what does the freeze app button say"))
    }
}
