import Testing
@testable import ZeusCore

struct ShelfSendDrawTests {
    private func cards(_ plan: ShelfSendDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAirdropIsOnTheShelf() {
        let fling = ShelfSendDraw.plan(face: "Files", send: "Fling", hear: "On")
        #expect(cards(fling) == ["Send", "Face: Files", "Send: Fling", "Hear: On"])
        #expect(ShelfSendAsk.line(face: "Empty", send: "Hidden", hear: "Hidden") == "The shelf is empty, so send and transcribe are hidden.")
        #expect(ShelfSendAsk.line(face: "Stacks", send: "Hidden", hear: "Hidden") == "The shelf is only stacks, so send and transcribe are not on a file.")
        #expect(ShelfSendAsk.line(face: "Files", send: "Air", hear: "Off") == "Each file has AirDrop, and Transcribe is hidden.")
        #expect(ShelfSendAsk.line(face: "Files", send: "Air", hear: "On") == "Each file has AirDrop, and Transcribe is on a media file.")
        #expect(ShelfSendAsk.line(face: "Files", send: "Fling", hear: "Off") == "Each file has Fling to, with AirDrop inside it, and Transcribe is hidden.")
        #expect(ShelfSendAsk.line(face: "Files", send: "Fling", hear: "On") == "Each file has Fling to, with AirDrop inside it, and Transcribe is on a media file.")
        #expect(fling.boltCaption(at: 0) == "Send")
        #expect(fling.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Hear: On")
        #expect(fling.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ShelfSendDraw.plan(face: "Empty", send: "Air", hear: "Hidden")) == ["Send", "Can't"])
        #expect(cards(ShelfSendDraw.plan(face: "Files", send: "Hidden", hear: "On")) == ["Send", "Can't"])
        #expect(ShelfSendAsk.line(face: "Stacks", send: "Fling", hear: "Hidden") == "I can't read the shelf send buttons.")
    }

    @Test func theMediaCountAndTheDropWellStayOffThisAsk() {
        #expect(ShelfSendAsk.matches("is airdrop on the shelf"))
        #expect(ShelfSendAsk.matches("Hey Zeus, is fling to on the shelf?"))
        #expect(ShelfSendAsk.matches("how's the shelf send button set"))
        #expect(ShelfSendAsk.matches("is transcribe on a shelf file"))
        #expect(!ShelfSendAsk.matches("how many shelf files are media"))
        #expect(!ShelfSendAsk.matches("can a shelf file be transcribed"))
        #expect(!ShelfSendAsk.matches("is a file over the shelf"))
        #expect(!ShelfSendAsk.matches("how is the shelf grid set"))
        #expect(!ShelfSendAsk.matches("what does the open music button say"))
        #expect(!ShelfSendAsk.matches("is a speaker name waiting to be confirmed"))
    }
}
