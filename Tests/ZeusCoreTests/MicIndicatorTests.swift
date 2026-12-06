import Testing
@testable import ZeusCore

@Suite struct MicIndicatorTests {
    @Test func goldAndYellowBarsStayOffInSilenceAndAfterTheListenEnds() {
        var meter = MicIndicator()
        #expect(meter.phase == .off)
        #expect(!meter.showsBars)
        #expect(meter.meter == 0)

        let quiet = meter.sample(listening: true, level: nil)
        #expect(quiet.phase == .off)
        #expect(!quiet.changed)
        #expect(meter.sample(listening: true, level: 0).phase == .off)
        #expect(meter.sample(listening: true, level: MicIndicator.silence).phase == .off)
        #expect(meter.sample(listening: true, level: .nan).phase == .off)
        #expect(meter.sample(listening: true, level: -.infinity).phase == .off)
        #expect(!MicIndicator.showsBars(listening: true, level: 0))
        #expect(!MicIndicator.showsBars(listening: false, level: 0.9))
        #expect(MicIndicator.liveLevel(listening: true, level: 0) == nil)

        let heard = meter.sample(listening: true, level: 0.4)
        #expect(heard.changed)
        #expect(meter.phase == .live(level: 0.4))
        #expect(meter.showsBars)
        #expect(meter.meter == 0.4)
        #expect(MicIndicator.liveLevel(listening: true, level: 1.4) == 1)

        let stopped = meter.sample(listening: false, level: 0.9)
        #expect(stopped.changed)
        #expect(stopped.phase == .off)
        #expect(meter.level == nil)
        #expect(meter.meter == 0)
        #expect(!MicIndicator.showsBars(listening: false, level: 0.9))
        #expect(PostTaskStatusClear.shouldStopMicrophoneFlash(listening: false))
        #expect(!PostTaskStatusClear.shouldStopMicrophoneFlash(listening: true))
    }

    @Test func aRepeatedLevelDoesNotFlashTheGoldOrYellowBars() {
        var meter = MicIndicator()
        #expect(meter.sample(listening: true, level: 0.5).changed)
        let again = meter.sample(listening: true, level: 0.5 + MicIndicator.republishEpsilon * 0.5)
        #expect(!again.changed)
        #expect(meter.phase == .live(level: 0.5))
        #expect(meter.meter == 0.5)

        let louder = meter.sample(listening: true, level: 0.5 + MicIndicator.republishEpsilon)
        #expect(louder.changed)
        #expect(meter.phase == .live(level: 0.5 + MicIndicator.republishEpsilon))
        #expect(meter.showsBars)

        let dropped = meter.sample(listening: true, level: 0)
        #expect(dropped.changed)
        #expect(dropped.phase == .off)
        #expect(meter.meter == 0)

        let stillQuiet = meter.sample(listening: true, level: 0)
        #expect(!stillQuiet.changed)
        #expect(stillQuiet.phase == .off)
    }
}
