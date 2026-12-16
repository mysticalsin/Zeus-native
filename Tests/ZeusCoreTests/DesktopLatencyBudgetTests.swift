import Testing
import ZeusCore

@Suite("Desktop latency budget")
struct DesktopLatencyBudgetTests {
    @Test func targetsMatchThePlanTable() {
        #expect(DesktopLatencyBudget.keyUpToTranscript == .init(p50Ms: 80, p95Ms: 200))
        #expect(DesktopLatencyBudget.route == .init(p50Ms: 0.3, p95Ms: 1))
        #expect(DesktopLatencyBudget.localTranscriptToAction == .init(p50Ms: 30, p95Ms: 70))
        #expect(DesktopLatencyBudget.localKeyUpToAction == .init(p50Ms: 120, p95Ms: 280))
        #expect(DesktopLatencyBudget.modelKeyUpToFirstAction == .init(p50Ms: 900, p95Ms: 1_500))
        #expect(DesktopLatencyBudget.localDeciderKeyUpToFirstAction == .init(p50Ms: 250, p95Ms: 500))
        #expect(DesktopLatencyBudget.frameRead == .init(p50Ms: 2, p95Ms: 17))
        #expect(DesktopLatencyBudget.axCached == .init(p50Ms: 1, p95Ms: 3))
        #expect(DesktopLatencyBudget.axCold == .init(p50Ms: 40, p95Ms: 120))
        #expect(DesktopLatencyBudget.verifyKeyboard == .init(p50Ms: 60, p95Ms: 250))
        #expect(DesktopLatencyBudget.verifyPointer == .init(p50Ms: 120, p95Ms: 400))
        #expect(DesktopLatencyBudget.stopAck == .init(p50Ms: 4, p95Ms: 10))
        #expect(DesktopLatencyBudget.capturesPerStep == 1)
        #expect(DesktopLatencyBudget.jpegDecodesPerStep == 0)
        #expect(DesktopLatencyBudget.fixedSleepMsPerStep == 0)
    }

    @Test func aTargetIsMetAtOrUnderItsP50() {
        #expect(DesktopLatencyBudget.stopAck.isMet(by: 4))
        #expect(!DesktopLatencyBudget.stopAck.isMet(by: 4.5))
    }

    @Test func runCountersReportTheShareOfFreeStepsAndZeroNetwork() {
        var counters = DesktopRunCounters()
        #expect(counters.steplessShare == 0)
        #expect(counters.zeroNetworkBytes)
        counters.steps = 4
        counters.screenlessSteps = 3
        #expect(counters.steplessShare == 0.75)
        counters.modelCalls = 1
        counters.bytesUploaded = 900
        #expect(counters.steplessShare == 0, "a step that follows a model call is not model-free")
        #expect(!counters.zeroNetworkBytes)
    }
}
