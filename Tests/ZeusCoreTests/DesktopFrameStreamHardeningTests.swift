import Foundation
import Testing
@testable import ZeusCore

@Suite("Desktop frame stream hardening")
struct DesktopFrameStreamHardeningTests {
    private struct SplitMix64 {
        private var state: UInt64
        init(seed: UInt64) { self.state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return z ^ (z >> 31)
        }
    }

    @Test func desktopSettleFuzz200SeedsRespectsBoundsAndHonestOutcomes() {
        // Explicit floor > timeoutMs and NaN floor tests.
        let boosted = DesktopSettleProfile.keyboard.withMinimum(atLeast: 900)
        #expect(boosted.minMs == 900)
        #expect(boosted.timeoutMs >= boosted.minMs)
        let nanFloor = DesktopSettleProfile.pointer.withMinimum(atLeast: .nan)
        #expect(nanFloor == .pointer)

        // Late timer wake with no changes must honestly report .noChange (sawChange == false), not .timedOut.
        let silent = DesktopSettle(profile: .pointer, startMs: 1_000)
        #expect(silent.decision(nowMs: 10_000) == .settled(.noChange))

        // Late timer wake after a quiet window finished must report .changedThenQuiet, not .timedOut.
        var quiet = DesktopSettle(profile: .keyboard, startMs: 1_000)
        quiet.recordChange(atMs: 1_100)
        quiet.recordChange(atMs: .nan)
        quiet.recordChange(atMs: .infinity)
        #expect(quiet.lastChangeMs == 1_100)
        #expect(quiet.decision(nowMs: 5_000) == .settled(.changedThenQuiet))
        #expect(quiet.decision(nowMs: .nan) == .settled(.timedOut))

        // 200-seed SplitMix64 fuzzing of settle invariants.
        for seed in UInt64(1)...UInt64(200) {
            var rng = SplitMix64(seed: seed)
            let minMs = Double(rng.next() % 500) + 10
            let quietMs = Double(rng.next() % 400) + 10
            let timeoutMs = minMs + Double(rng.next() % 2_000)
            let profile = DesktopSettleProfile(minMs: minMs, quietMs: quietMs, timeoutMs: timeoutMs)
            let startMs = Double(rng.next() % 10_000)
            var settle = DesktopSettle(profile: profile, startMs: startMs)

            let eventCount = Int(rng.next() % 8)
            var cursor = startMs
            for _ in 0..<eventCount {
                cursor += Double(rng.next() % 250)
                settle.recordChange(atMs: cursor)
            }
            for _ in 0..<12 {
                let probe = startMs + Double(rng.next() % 4_000)
                let decision = settle.decision(nowMs: probe)
                switch decision {
                case .waitUntil(let wake):
                    #expect(wake.isFinite && wake > probe && wake <= startMs + timeoutMs)
                case .settled(.noChange):
                    #expect(settle.lastChangeMs == nil)
                    #expect(probe >= startMs + minMs)
                case .settled(.changedThenQuiet):
                    if let last = settle.lastChangeMs {
                        #expect(probe >= max(last + quietMs, startMs + minMs))
                    } else {
                        Issue.record("seed \(seed): changedThenQuiet without a recorded change")
                    }
                case .settled(.timedOut):
                    #expect(probe >= startMs + timeoutMs)
                }
            }
        }
    }

    @Test func desktopFrameStreamLifecycleFuzz200SeedsPreservesReviewAndIdleInvariants() {
        // Explicit: closing a review AFTER stopAtMs expired without tick() must never restart the stream.
        var lc = DesktopFrameStreamLifecycle()
        #expect(lc.handle(.runStarted, nowMs: 0) == .start)
        #expect(lc.handle(.reviewOpened, nowMs: 100) == .stop)
        #expect(lc.handle(.runEnded, nowMs: 200) == .none)
        #expect(lc.stopAtMs == 10_200)
        #expect(lc.handle(.reviewClosed, nowMs: 15_000) == .none)
        #expect(!lc.isRunning)
        #expect(!lc.isWanted)

        // Explicit: expireIdle reports expired == true even when stream was already stopped by review/systemStopped.
        var paused = DesktopFrameStreamLifecycle()
        _ = paused.handle(.runStarted, nowMs: 0)
        _ = paused.handle(.reviewOpened, nowMs: 50)
        _ = paused.handle(.runEnded, nowMs: 100)
        let expired = paused.expireIdle(nowMs: 10_100)
        #expect(expired.command == .none)
        #expect(expired.expired == true)
        #expect(!paused.isWanted)

        // 200-seed SplitMix64 fuzzing of all lifecycle transitions.
        let events: [DesktopFrameStreamLifecycle.Event] = [
            .sessionStart, .sessionEnd, .runStarted, .runEnded,
            .reviewOpened, .reviewClosed, .systemStopped, .frameNeeded,
        ]
        for seed in UInt64(1)...UInt64(200) {
            var rng = SplitMix64(seed: seed)
            var machine = DesktopFrameStreamLifecycle()
            var clockMs: Double = 0
            for _ in 0..<40 {
                clockMs += Double(rng.next() % 6_000)
                if rng.next() % 5 == 0 {
                    let (cmd, didExpire) = machine.expireIdle(nowMs: clockMs)
                    if didExpire { #expect(!machine.isWanted && !machine.isRunning && machine.stopAtMs == nil) }
                    if cmd == .stop { #expect(!machine.isRunning) }
                } else {
                    let ev = events[Int(rng.next() % UInt64(events.count))]
                    let cmd = machine.handle(ev, nowMs: clockMs)
                    if cmd == .start { #expect(machine.isRunning && !machine.isReviewOpen) }
                    if cmd == .stop { #expect(!machine.isRunning) }
                }
                // Core safety invariant: stream is NEVER running while a review card is open.
                if machine.isReviewOpen {
                    #expect(!machine.isRunning, "seed \(seed): stream ran while review card was open")
                }
                // Core idle invariant: stopAtMs is non-nil only when wanted with no active run or session.
                if machine.stopAtMs != nil {
                    #expect(machine.isWanted && !machine.isRunActive && !machine.isSessionActive)
                }
            }
        }
    }

    @Test func desktopFrameCompareAndPatchCompareRejectOverflowZeroDimensionsAndCatchDarkModeSwaps() {
        // Overflowing dimensions must return false/.different cleanly without trapping.
        let hugeWidth = Int.max / 2
        #expect(!DesktopPatchCompare.matches(oldRGBA: [], newRGBA: [], width: hugeWidth, height: 8))
        #expect(!DesktopPatchCompare.matches(oldRGBA: [], newRGBA: [], width: 0, height: 0))
        let zeroPlane = DesktopPixelPlane(width: 0, height: 0, rgba: [])
        #expect(DesktopFrameCompare.compare(old: zeroPlane, new: zeroPlane) == .different)
        let truncated = DesktopPixelPlane(width: 10, height: 10, rgba: [1, 2, 3, 4])
        #expect(DesktopFrameCompare.compare(old: truncated, new: truncated) == .different)
        // Negative dimensions in regionHash must not trap on UInt64 conversion.
        _ = DesktopFrameCompare.regionHash(DesktopPixelPlane(width: -4, height: -4, rgba: []))

        // Dark Mode UI selection swap (#121212 -> #262626: Manhattan diff = 60 > darkModePixelDiffThreshold 42).
        let w = 20, h = 20
        let darkBase = [UInt8](repeating: 18, count: w * h * 4)
        var darkHover = darkBase
        for p in 0..<40 {
            let idx = p * 4
            darkHover[idx] = 38; darkHover[idx + 1] = 38; darkHover[idx + 2] = 38
        }
        #expect(!DesktopPatchCompare.matches(oldRGBA: darkBase, newRGBA: darkHover, width: w, height: h))
        #expect(DesktopFrameCompare.compare(
            old: DesktopPixelPlane(width: w, height: h, rgba: darkBase),
            new: DesktopPixelPlane(width: w, height: h, rgba: darkHover)
        ) == .different)

        // Light/mid-tone minor noise (100 -> 120, diff 20 <= 84) remains tolerated.
        let midBase = [UInt8](repeating: 100, count: w * h * 4)
        var midNoise = midBase
        midNoise[0] = 120
        #expect(DesktopPatchCompare.matches(oldRGBA: midBase, newRGBA: midNoise, width: w, height: h))
    }

    @Test func desktopFrameFreshnessDirtyRectsAndCompareRegionRejectNonFiniteAndResolutionShift() {
        #expect(!DesktopFrameFreshness.isFresh(confirmedAtMs: .nan, nowMs: 1_000))
        #expect(!DesktopFrameFreshness.isFresh(confirmedAtMs: 1_000, nowMs: .infinity))
        #expect(!DesktopFrameFreshness.isFresh(confirmedAtMs: 1_000, nowMs: 1_000, maxAgeMs: -1))
        #expect(!DesktopFrameFreshness.isFresh(confirmedAtMs: 50_000, nowMs: 1_000))

        let valid = DesktopRect(x: 10, y: 20, width: 30, height: 40)
        let badNaN = DesktopRect(x: .nan, y: 0, width: 10, height: 10)
        let badInf = DesktopRect(x: 0, y: 0, width: .infinity, height: 10)
        let badZero = DesktopRect(x: 5, y: 5, width: 0, height: 10)
        #expect(DesktopDirtyRects.bounds([badNaN, badInf, badZero, valid], pixelWidth: 200, pixelHeight: 200) == valid)
        #expect(DesktopDirtyRects.bounds([badNaN, badZero], pixelWidth: 200, pixelHeight: 200) == nil)
        #expect(!DesktopDirtyRects.overlaps(badInf, valid))

        // Mid-window display resolution shift forces whole-frame comparison (compareRegion == nil).
        let ev1 = DesktopFrameEvent(
            mark: DesktopFrameMark(session: 1, sequence: 2), atMs: 100,
            dirtyRects: [valid], pixelWidth: 1920, pixelHeight: 1080
        )
        let ev2 = DesktopFrameEvent(
            mark: DesktopFrameMark(session: 1, sequence: 3), atMs: 120,
            dirtyRects: [valid], pixelWidth: 2560, pixelHeight: 1440
        )
        #expect(DesktopChangeVerdict.compareRegion(events: [ev1, ev2], inputSession: 1) == nil)
    }
}
