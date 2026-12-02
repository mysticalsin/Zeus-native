import Foundation
import Testing
@testable import ZeusCore

@Suite("Finish chime gate")
struct FinishChimeGateTests {
    @Test func oneReplyPlaysOneFinishChimeAndSecondStaysSilent() {
        var gate = FinishChimeGate()
        let reply = UUID()
        gate.beginReply(reply)

        let firstHit = gate.consumeFinish(for: reply)
        let secondHit = gate.consumeFinish(for: reply)
        let thirdHit = gate.consumeFinish(for: reply)
        #expect(firstHit)
        #expect(!secondHit)
        #expect(!thirdHit)
    }

    @Test func aNewReplyAllowsOneFreshFinishChimeAndSilencesOlderOnes() {
        var gate = FinishChimeGate()
        let first = UUID()
        let second = UUID()

        gate.beginReply(first)
        gate.beginReply(second)

        let staleHit = gate.consumeFinish(for: first)
        let freshHit = gate.consumeFinish(for: second)
        let dupHit = gate.consumeFinish(for: second)
        #expect(!staleHit)
        #expect(freshHit)
        #expect(!dupHit)
    }

    @Test func cancellingAReplySilencesLateFinishEvents() {
        var gate = FinishChimeGate()
        let reply = UUID()
        gate.beginReply(reply)
        gate.cancelReply(reply)

        let lateHit = gate.consumeFinish(for: reply)
        #expect(!lateHit)
    }

    @Test func unknownReplyBeforeBeginStaysSilent() {
        var gate = FinishChimeGate()
        let unknownHit = gate.consumeFinish(for: UUID())
        #expect(!unknownHit)
    }
}
