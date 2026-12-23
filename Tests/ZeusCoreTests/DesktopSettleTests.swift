import Testing
import ZeusCore

/// Settle-by-quiet on a fake clock: the test is the clock, so nothing here waits.
@Suite("Desktop settle")
struct DesktopSettleTests {
    @Test func theProfilesAreThePlanStartingValues() {
        #expect(DesktopSettleProfile.pointer == .init(minMs: 150, quietMs: 320, timeoutMs: 2_800))
        #expect(DesktopSettleProfile.keyboard == .init(minMs: 100, quietMs: 160, timeoutMs: 600))
        #expect(DesktopSettleProfile.profile(for: .click) == .pointer)
        #expect(DesktopSettleProfile.profile(for: .scroll) == .pointer)
        #expect(DesktopSettleProfile.profile(for: .open) == .pointer)
        #expect(DesktopSettleProfile.profile(for: .type) == .keyboard)
        #expect(DesktopSettleProfile.profile(for: .press) == .keyboard)
    }

    @Test func aChangeThenQuietSettlesAtTheEndOfTheQuietWindow() {
        var settle = DesktopSettle(profile: .pointer, startMs: 1_000)
        #expect(settle.decision(nowMs: 1_000) == .waitUntil(1_150))
        settle.recordChange(atMs: 1_040)
        #expect(settle.decision(nowMs: 1_040) == .waitUntil(1_360))
        #expect(settle.decision(nowMs: 1_359) == .waitUntil(1_360))
        #expect(settle.decision(nowMs: 1_360) == .settled(.changedThenQuiet))
    }

    @Test func aLateChangeRestartsTheQuietWindow() {
        var settle = DesktopSettle(profile: .pointer, startMs: 0)
        settle.recordChange(atMs: 40)
        #expect(settle.decision(nowMs: 300) == .waitUntil(360))
        settle.recordChange(atMs: 300)
        #expect(settle.decision(nowMs: 360) == .waitUntil(620), "the first window no longer counts")
        #expect(settle.decision(nowMs: 619) == .waitUntil(620))
        #expect(settle.decision(nowMs: 620) == .settled(.changedThenQuiet))
        #expect(settle.firstChangeMs == 40)
        #expect(settle.lastChangeMs == 300)
    }

    @Test func aScreenThatNeverStopsChangingTimesOut() {
        var settle = DesktopSettle(profile: .keyboard, startMs: 0)
        var time = 0.0
        while time < 600 {
            settle.recordChange(atMs: time)
            #expect(settle.decision(nowMs: time) != .settled(.changedThenQuiet))
            time += 50
        }
        #expect(settle.decision(nowMs: 599) == .waitUntil(600), "never waits past the hard timeout")
        #expect(settle.decision(nowMs: 600) == .settled(.timedOut))
    }

    @Test func noChangeIsCalledAtTheMinimumNotAfterTheQuietWindow() {
        let settle = DesktopSettle(profile: .pointer, startMs: 500)
        #expect(settle.decision(nowMs: 649) == .waitUntil(650))
        #expect(settle.decision(nowMs: 650) == .settled(.noChange))
        #expect(!DesktopSettle.Outcome.noChange.sawChange)
        #expect(DesktopSettle.Outcome.changedThenQuiet.sawChange)
        #expect(DesktopSettle.Outcome.timedOut.sawChange)
    }

    @Test func aFastChangeStillWaitsOutTheMinimum() {
        var settle = DesktopSettle(profile: DesktopSettleProfile(minMs: 150, quietMs: 20, timeoutMs: 1_000), startMs: 0)
        settle.recordChange(atMs: 10)
        #expect(settle.decision(nowMs: 30) == .waitUntil(150), "quiet after 30 ms, but never faster than the minimum")
        #expect(settle.decision(nowMs: 150) == .settled(.changedThenQuiet))
    }

    @Test func aChangeStampedBeforeTheActionIsIgnored() {
        var settle = DesktopSettle(profile: .pointer, startMs: 1_000)
        settle.recordChange(atMs: 999)
        #expect(settle.firstChangeMs == nil)
        #expect(settle.decision(nowMs: 1_150) == .settled(.noChange))
    }

    @Test func theSlowPointerSettingRaisesTheMinimumOnly() {
        let slow = DesktopSettleProfile.pointer.withMinimum(atLeast: 250)
        #expect(slow.minMs == 250)
        #expect(slow.quietMs == 320)
        #expect(slow.timeoutMs == 2_800)
        #expect(DesktopSettleProfile.pointer.withMinimum(atLeast: 50) == .pointer)
    }
}
