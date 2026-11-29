import Testing
@testable import ZeusCore

struct ShelfGroupDrawTests {
    private func cards(_ plan: ShelfGroupDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatAShelfStackSays() {
        let fling = ShelfGroupDraw.plan(face: "Here", send: "On")
        #expect(cards(fling) == ["Group", "Face: Here", "Send: On"])
        #expect(ShelfGroupAsk.line(face: "None", send: "Hidden") == "The shelf has no stack, so Open stack and Ungroup are hidden.")
        #expect(ShelfGroupAsk.line(face: "Here", send: "Off") == "Each stack says Open stack, Save, and Ungroup.")
        #expect(ShelfGroupAsk.line(face: "Here", send: "On") == "Each stack says Open stack, Fling to, Save, and Ungroup.")
        #expect(fling.boltCaption(at: 0) == "Group")
        #expect(fling.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Send: On")
        #expect(fling.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ShelfGroupDraw.plan(face: "None", send: "On")) == ["Group", "Can't"])
        #expect(cards(ShelfGroupDraw.plan(face: "Here", send: "Hidden")) == ["Group", "Can't"])
        #expect(ShelfGroupAsk.line(face: "Here", send: "Maybe") == "I can't read the shelf stack menu.")
    }

    @Test func theLooseFilesAndTheStackCountStayOffThisAsk() {
        #expect(ShelfGroupAsk.matches("what does a shelf stack say"))
        #expect(ShelfGroupAsk.matches("Hey Zeus, is ungroup on a shelf stack?"))
        #expect(ShelfGroupAsk.matches("how's the shelf stack button set"))
        #expect(ShelfGroupAsk.matches("is fling to on a shelf stack"))
        #expect(!ShelfGroupAsk.matches("is fling to on the shelf"))
        #expect(!ShelfGroupAsk.matches("is airdrop on the shelf"))
        #expect(!ShelfGroupAsk.matches("how many shelf stacks are there"))
        #expect(!ShelfGroupAsk.matches("is a shelf stack grouped"))
        #expect(!ShelfGroupAsk.matches("what does the chat pin say"))
        #expect(!ShelfGroupAsk.matches("what does the tiling pause button say"))
    }
}
