import Foundation
import Testing
@testable import ZeusCore

@Suite("Finish chime gate")
struct FinishChimeGateTests {
    @Test func oneReplyPlaysOneFinishChimeAndSecondStaysSilent() {
        var gate = FinishChimeGate()
        let reply = UUID()
        gate.beginReply(reply)

        #expect(gate.consumeFinish(for: reply))
        #expect(!gate.consumeFinish(for: reply))
        #expect(!gate.consumeFinish(for: reply))
    }

    @Test func aNewReplyAllowsOneFreshFinishChimeAndSilencesOlderOnes() {
        var gate = FinishChimeGate()
        let first = UUID()
        let second = UUID()

        gate.beginReply(first)
        gate.beginReply(second)

        #expect(!gate.consumeFinish(for: first))
        #expect(gate.consumeFinish(for: second))
        #expect(!gate.consumeFinish(for: second))
    }

    @Test func cancellingAReplySilencesLateFinishEvents() {
        var gate = FinishChimeGate()
        let reply = UUID()
        gate.beginReply(reply)
        gate.cancelReply(reply)

        #expect(!gate.consumeFinish(for: reply))
    }

    @Test func unknownReplyBeforeBeginStaysSilent() {
        var gate = FinishChimeGate()
        #expect(!gate.consumeFinish(for: UUID()))
    }
}
