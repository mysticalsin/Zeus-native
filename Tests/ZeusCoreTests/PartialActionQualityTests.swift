import Foundation
import Testing
@testable import ZeusCore

@Suite("Partial action quality")
struct PartialActionQualityTests {
    @Test func aSupersededPartialDoesNotCommit() {
        var gate = PartialActionGate()
        gate.observePartial("open slack")
        gate.observePartial("open calculator")
        #expect(gate.answer("open slack") == .refuse)
        #expect(gate.committedPartialKey == nil)
        #expect(gate.mayActOnPartial("open slack") == false)
        #expect(gate.committedPartialKey == nil)
    }

    @Test func anUnobservedPartialRefuses() {
        var gate = PartialActionGate()
        #expect(gate.answer("open slack") == .refuse)
        #expect(gate.committedPartialKey == nil)
    }

    @Test func theSameFinalKeepsTheCommit() {
        var gate = PartialActionGate()
        gate.observePartial("open slack")
        #expect(gate.answer("open slack") == .act)
        gate.finalize("open slack")
        #expect(gate.committedPartialKey == PartialActionGate.key("open slack"))
        #expect(gate.answer("open slack") == .act)
    }

    @Test func spacesCollapseBeforeTheDecision() {
        var gate = PartialActionGate()
        gate.observePartial("Open   Slack")
        #expect(gate.answer("open slack") == .act)
    }

    @Test func theAcceptanceReportRefusesARevisedPartial() {
        let report = OnDeviceSpeechAcceptance.report()
        #expect(report.passed)
        #expect(report.text.contains("partial=0-revised-actions"))
    }
}
