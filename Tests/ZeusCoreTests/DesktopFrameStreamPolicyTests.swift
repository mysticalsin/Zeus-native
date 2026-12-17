import Testing
import ZeusCore

private func plane(width: Int = 64, height: Int = 36, fill: UInt8 = 40, block: (x: Int, y: Int, size: Int, fill: UInt8)? = nil) -> DesktopPixelPlane {
    var bytes = [UInt8](repeating: fill, count: width * height * 4)
    if let block {
        for row in block.y..<min(height, block.y + block.size) {
            for column in block.x..<min(width, block.x + block.size) {
                let index = (row * width + column) * 4
                bytes[index] = block.fill; bytes[index + 1] = block.fill; bytes[index + 2] = block.fill
            }
        }
    }
    return DesktopPixelPlane(width: width, height: height, rgba: bytes)
}

@Suite("Desktop frame stream lifecycle")
struct DesktopFrameStreamLifecycleTests {
    @Test func aRoutedSessionStartsTheStreamAndAnIdleStreamStopsTenSecondsLater() {
        var lifecycle = DesktopFrameStreamLifecycle()
        #expect(lifecycle.handle(.sessionStart, nowMs: 1_000) == .start)
        #expect(lifecycle.isRunning)
        #expect(lifecycle.tick(nowMs: 10_999) == .none)
        #expect(lifecycle.tick(nowMs: 11_000) == .stop)
        #expect(!lifecycle.isRunning)
        #expect(lifecycle.tick(nowMs: 99_000) == .none, "nothing left to stop")
    }

    @Test func aSessionStartWhileTheStreamIsRunningChangesNothingButTheIdleClock() {
        var session = DesktopFrameStreamLifecycle()
        #expect(session.handle(.sessionStart, nowMs: 0) == .start)
        #expect(session.handle(.sessionStart, nowMs: 50) == .none, "already running")
        #expect(session.stopAtMs == 10_050)
    }

    @Test func itKeepsRunningDuringARunAndStopsTenSecondsAfterTheRunEnds() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.sessionStart, nowMs: 0)
        #expect(lifecycle.handle(.runStarted, nowMs: 500) == .none)
        #expect(lifecycle.tick(nowMs: 60_000) == .none, "a run in progress is never idle")
        #expect(lifecycle.handle(.runEnded, nowMs: 61_000) == .none)
        #expect(lifecycle.stopAtMs == 71_000)
        #expect(lifecycle.tick(nowMs: 70_999) == .none)
        #expect(lifecycle.tick(nowMs: 71_000) == .stop)
    }

    @Test func aNewRunBeforeTheIdleStopCancelsTheStop() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.runStarted, nowMs: 0)
        _ = lifecycle.handle(.runEnded, nowMs: 1_000)
        _ = lifecycle.handle(.runStarted, nowMs: 5_000)
        #expect(lifecycle.stopAtMs == nil)
        #expect(lifecycle.tick(nowMs: 20_000) == .none)
        #expect(lifecycle.isRunning)
    }

    @Test func openingAReviewStopsTheStreamAtOnceAndNothingRestartsItUntilItCloses() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.runStarted, nowMs: 0)
        #expect(lifecycle.handle(.reviewOpened, nowMs: 100) == .stop)
        #expect(!lifecycle.isRunning)
        #expect(lifecycle.handle(.sessionStart, nowMs: 200) == .none, "no capture while a review card is open")
        #expect(lifecycle.handle(.frameNeeded, nowMs: 300) == .none)
        #expect(!lifecycle.isRunning)
        #expect(lifecycle.handle(.reviewClosed, nowMs: 400) == .start)
        #expect(lifecycle.isRunning)
    }

    @Test func aReviewThatClosesAfterTheRunEndedDoesNotRestartAnUnwantedStream() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.runStarted, nowMs: 0)
        _ = lifecycle.handle(.reviewOpened, nowMs: 10)
        _ = lifecycle.handle(.runEnded, nowMs: 20)
        _ = lifecycle.tick(nowMs: 20_000)
        #expect(lifecycle.handle(.reviewClosed, nowMs: 21_000) == .none)
        #expect(!lifecycle.isRunning)
    }

    @Test func aSystemStopLetsTheStreamStartAgainWhileARunStillWantsIt() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.runStarted, nowMs: 0)
        #expect(lifecycle.isRunning)
        #expect(lifecycle.handle(.systemStopped, nowMs: 100) == .none)
        #expect(!lifecycle.isRunning, "ScreenCaptureKit ended it, so it is not running")
        #expect(lifecycle.handle(.frameNeeded, nowMs: 200) == .start, "a read brings it back")
        #expect(lifecycle.isRunning)
    }

    @Test func aReadNeverStartsAStreamNothingWantsAndASystemStopDuringAReviewStaysOff() {
        var idle = DesktopFrameStreamLifecycle()
        #expect(idle.handle(.frameNeeded, nowMs: 0) == .none, "no run and no routed session: nothing starts it")
        #expect(!idle.isRunning)
        var reviewing = DesktopFrameStreamLifecycle()
        _ = reviewing.handle(.runStarted, nowMs: 0)
        _ = reviewing.handle(.reviewOpened, nowMs: 10)
        #expect(reviewing.handle(.systemStopped, nowMs: 20) == .none)
        #expect(reviewing.handle(.frameNeeded, nowMs: 30) == .none, "a review card is open")
        #expect(reviewing.handle(.reviewClosed, nowMs: 40) == .start)
    }

    // MARK: Hold the stream for the whole agent run (re-review 1)

    @Test func aRoutedSessionHoldsTheStreamAcrossRunsAndAModelWaitLongerThanTenSeconds() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.sessionStart, nowMs: 0)
        _ = lifecycle.handle(.runStarted, nowMs: 500)
        _ = lifecycle.handle(.runEnded, nowMs: 1_000)
        #expect(lifecycle.stopAtMs == nil, "the agent is waiting on the model, not finished")
        #expect(lifecycle.tick(nowMs: 40_000) == .none)
        #expect(lifecycle.isRunning)
        _ = lifecycle.handle(.runStarted, nowMs: 41_000)
        _ = lifecycle.handle(.runEnded, nowMs: 42_000)
        #expect(lifecycle.tick(nowMs: 99_000) == .none)
    }

    @Test func theEndOfTheSessionStartsTheTenSecondStopClock() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.sessionStart, nowMs: 0)
        _ = lifecycle.handle(.runStarted, nowMs: 500)
        _ = lifecycle.handle(.runEnded, nowMs: 1_000)
        #expect(lifecycle.handle(.sessionEnd, nowMs: 61_000) == .none)
        #expect(lifecycle.stopAtMs == 71_000)
        #expect(lifecycle.tick(nowMs: 70_999) == .none)
        #expect(lifecycle.tick(nowMs: 71_000) == .stop)
    }

    @Test func aSessionThatEndsInsideARunWaitsForTheRunToo() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.sessionStart, nowMs: 0)
        _ = lifecycle.handle(.runStarted, nowMs: 10)
        _ = lifecycle.handle(.sessionEnd, nowMs: 20)
        #expect(lifecycle.tick(nowMs: 50_000) == .none, "a step is still in flight")
        _ = lifecycle.handle(.runEnded, nowMs: 50_001)
        #expect(lifecycle.stopAtMs == 60_001)
    }

    @Test func endingASessionThatNeverStartedOneWantsNoStream() {
        var lifecycle = DesktopFrameStreamLifecycle()
        #expect(lifecycle.handle(.sessionEnd, nowMs: 0) == .none)
        #expect(lifecycle.stopAtMs == nil)
        #expect(lifecycle.handle(.frameNeeded, nowMs: 1) == .none)
    }

    @Test func aReviewOpenedWithNoStreamRunningIsANoOp() {
        var lifecycle = DesktopFrameStreamLifecycle()
        #expect(lifecycle.handle(.reviewOpened, nowMs: 0) == .none)
        #expect(lifecycle.handle(.reviewClosed, nowMs: 1) == .none)
    }
}

@Suite("Desktop frame freshness and dirty rectangles")
struct DesktopFrameFreshnessTests {
    @Test func aFrameUnconfirmedForLongerThanTheLimitIsStale() {
        #expect(DesktopFrameFreshness.isFresh(confirmedAtMs: 1_000, nowMs: 1_250))
        #expect(!DesktopFrameFreshness.isFresh(confirmedAtMs: 1_000, nowMs: 1_251))
        #expect(DesktopFrameFreshness.isFresh(confirmedAtMs: 1_000, nowMs: 1_900, maxAgeMs: 1_000))
        #expect(!DesktopFrameFreshness.isFresh(confirmedAtMs: 1_000, nowMs: 2_100, maxAgeMs: 1_000))
    }

    @Test func dirtyRectanglesReportCoverageAndOverlap() {
        let small = DesktopRect(x: 10, y: 10, width: 2, height: 16)
        let big = DesktopRect(x: 0, y: 0, width: 400, height: 300)
        #expect(DesktopDirtyRects.coveredFraction([small], pixelWidth: 1920, pixelHeight: 1080) < DesktopDirtyRects.decisiveFraction)
        #expect(DesktopDirtyRects.coveredFraction([big], pixelWidth: 1920, pixelHeight: 1080) > DesktopDirtyRects.decisiveFraction)
        #expect(DesktopDirtyRects.coveredFraction([big, big, big], pixelWidth: 100, pixelHeight: 100) == 1)
        #expect(DesktopDirtyRects.coveredFraction([big], pixelWidth: 0, pixelHeight: 0) == 0)
        #expect(DesktopDirtyRects.intersects([small], DesktopRect(x: 0, y: 0, width: 11, height: 11)))
        #expect(!DesktopDirtyRects.intersects([small], DesktopRect(x: 12, y: 0, width: 50, height: 50)), "edges that only touch do not overlap")
        #expect(DesktopDirtyRects.bounds([small, DesktopRect(x: 100, y: 50, width: 10, height: 10)], pixelWidth: 200, pixelHeight: 200)
            == DesktopRect(x: 10, y: 10, width: 100, height: 50))
        #expect(DesktopDirtyRects.bounds([], pixelWidth: 10, pixelHeight: 10) == nil)
    }
}

@Suite("Desktop frame stream rules")
struct DesktopFrameStreamRulesTests {
    @Test func aChangeIsDecisiveWhenItTouchesTheClickPatchOrCoversABroadShare() {
        let patch = DesktopRect(x: 100, y: 60, width: 240, height: 108)
        let inPatch = [DesktopRect(x: 110, y: 70, width: 8, height: 8)]
        let away = [DesktopRect(x: 1_000, y: 600, width: 40, height: 20)]
        let broad = [DesktopRect(x: 0, y: 0, width: 1280, height: 720)]
        #expect(DesktopDirtyRects.isDecisive(inPatch, pixelWidth: 1280, pixelHeight: 720, patch: patch))
        #expect(!DesktopDirtyRects.isDecisive(away, pixelWidth: 1280, pixelHeight: 720, patch: patch), "small and elsewhere")
        #expect(DesktopDirtyRects.isDecisive(broad, pixelWidth: 1280, pixelHeight: 720, patch: patch))
        #expect(DesktopDirtyRects.isDecisive(broad, pixelWidth: 1280, pixelHeight: 720, patch: nil), "no click target: broad is enough")
        #expect(!DesktopDirtyRects.isDecisive(inPatch, pixelWidth: 1280, pixelHeight: 720, patch: nil), "no click target: a small change is not")
        #expect(!DesktopDirtyRects.isDecisive([], pixelWidth: 1280, pixelHeight: 720, patch: patch))
    }

    @Test func theTargetOwnerIsTheTopmostNonZeusWindowUnderThePoint() {
        let zeus: Int32 = 100
        let windows = [
            DesktopWindowInfo(ownerProcessID: zeus, bounds: DesktopRect(x: 0, y: 0, width: 500, height: 200)),
            DesktopWindowInfo(ownerProcessID: 812, bounds: DesktopRect(x: 100, y: 100, width: 400, height: 300)),
            DesktopWindowInfo(ownerProcessID: 501, bounds: DesktopRect(x: 0, y: 0, width: 1440, height: 900)),
        ]
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 150, y: 150), windows: windows, excludingProcessID: zeus) == 812,
                "Zeus is on top at this point but is not in the frame: the window beneath it is the target")
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 50, y: 50), windows: windows, excludingProcessID: zeus) == 501)
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 2_000, y: 50), windows: windows, excludingProcessID: zeus) == nil)
    }

    @Test func invisibleAndDesktopWindowsAreNeverTheTarget() {
        let windows = [
            DesktopWindowInfo(ownerProcessID: 700, bounds: DesktopRect(x: 0, y: 0, width: 1440, height: 900), alpha: 0),
            DesktopWindowInfo(ownerProcessID: 701, bounds: DesktopRect(x: 0, y: 0, width: 1440, height: 900), layer: -2_147_483_623),
            DesktopWindowInfo(ownerProcessID: 501, bounds: DesktopRect(x: 0, y: 0, width: 1440, height: 900)),
        ]
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 10, y: 10), windows: windows, excludingProcessID: 100) == 501)
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 10, y: 10), windows: [], excludingProcessID: 100) == nil)
    }

    // MARK: Hit test (re-review 6)

    @Test func aWindowOnAnotherLayerNeverOwnsThePoint() {
        let windows = [
            DesktopWindowInfo(ownerProcessID: 900, bounds: DesktopRect(x: 0, y: 0, width: 400, height: 400), layer: 25),
            DesktopWindowInfo(ownerProcessID: 501, bounds: DesktopRect(x: 0, y: 0, width: 1440, height: 900)),
        ]
        let display = [DesktopRect(x: 0, y: 0, width: 1440, height: 900)]
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 10, y: 10), windows: windows, excludingProcessID: 100, displayBounds: display) == 501)
    }

    @Test func aWindowCoveringTheWholeDisplayIsNotTheTargetButAnOrdinaryWindowIs() {
        let display = [DesktopRect(x: 0, y: 0, width: 1440, height: 900), DesktopRect(x: 1440, y: 0, width: 1920, height: 1080)]
        let overlay = DesktopWindowInfo(ownerProcessID: 900, bounds: DesktopRect(x: 0, y: 0, width: 1440, height: 900))
        let window = DesktopWindowInfo(ownerProcessID: 501, bounds: DesktopRect(x: 100, y: 100, width: 800, height: 600))
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 200, y: 200), windows: [overlay, window], excludingProcessID: 100, displayBounds: display) == 501,
                "a transparent full-screen overlay from another app owned the point")
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 200, y: 200), windows: [window], excludingProcessID: 100, displayBounds: display) == 501)
        let second = DesktopWindowInfo(ownerProcessID: 700, bounds: DesktopRect(x: 1440, y: 0, width: 1920, height: 1080))
        #expect(DesktopWindowHitTest.topmostOwner(at: DesktopPoint(x: 1500, y: 10), windows: [second], excludingProcessID: 100, displayBounds: display) == nil,
                "it covers the second display, wherever the first one ends")
    }

    @Test func theStreamStartsOnlyWithCopilotOnPermissionAndZeusAmongTheShareableApps() {
        let ok = { (enabled: Bool, permission: Bool, shareable: [Int32]?) in
            DesktopFrameStreamStartRule.refusal(copilotEnabled: enabled, hasScreenPermission: permission, ownProcessID: 100, shareableProcessIDs: shareable)
        }
        #expect(ok(true, true, [1, 100, 2]) == nil)
        #expect(ok(true, true, nil) == nil, "not known yet: decided once the content arrives")
        #expect(ok(false, true, [100]) == .copilotOff)
        #expect(ok(true, false, [100]) == .noScreenPermission)
        #expect(ok(true, true, [1, 2]) == .zeusNotShareable, "Zeus's windows could not be left out of the frame")
        #expect(ok(false, false, []) == .copilotOff, "Copilot off is reported first")
    }
}

@Suite("Desktop click-time recheck")
struct DesktopClickRecheckTests {
    @Test func aTargetThatStillLooksAndBelongsTheSameProceeds() {
        let identity = DesktopTargetIdentity(targetOwnerProcessID: 501, focusedElementIdentity: 77)
        #expect(DesktopClickRecheck.evaluate(observed: identity, current: identity, patch: .compared(.identical)) == .proceed)
        #expect(DesktopClickRecheck.evaluate(observed: identity, current: identity, patch: .compared(.similar)) == .proceed)
    }

    @Test func aChangedPatchRefusesTheStep() {
        let identity = DesktopTargetIdentity(targetOwnerProcessID: 501, focusedElementIdentity: 77)
        #expect(DesktopClickRecheck.evaluate(observed: identity, current: identity, patch: .compared(.different)) == .refuse(.patchChanged))
    }

    @Test func aDifferentTargetAppRefusesEvenWhenThePixelsMatch() {
        let before = DesktopTargetIdentity(targetOwnerProcessID: 501, focusedElementIdentity: 77)
        let after = DesktopTargetIdentity(targetOwnerProcessID: 812, focusedElementIdentity: 77)
        #expect(DesktopClickRecheck.evaluate(observed: before, current: after, patch: .compared(.identical)) == .refuse(.targetAppChanged))
    }

    @Test func aDifferentFocusedElementRefuses() {
        let before = DesktopTargetIdentity(targetOwnerProcessID: 501, focusedElementIdentity: 77)
        let after = DesktopTargetIdentity(targetOwnerProcessID: 501, focusedElementIdentity: 78)
        #expect(DesktopClickRecheck.evaluate(observed: before, current: after, patch: .compared(.identical)) == .refuse(.focusChanged))
    }

    @Test func anUnknownIdentityPartIsNotComparedAndNoFrameRefuses() {
        let known = DesktopTargetIdentity(targetOwnerProcessID: 501, focusedElementIdentity: 77)
        let unknown = DesktopTargetIdentity()
        #expect(DesktopClickRecheck.evaluate(observed: unknown, current: known, patch: .compared(.identical)) == .proceed)
        #expect(DesktopClickRecheck.evaluate(observed: known, current: unknown, patch: .compared(.identical)) == .proceed)
        #expect(DesktopClickRecheck.evaluate(observed: known, current: known, patch: .noFrame) == .refuse(.noCurrentFrame))
    }
}

@Suite("Desktop frame compare")
struct DesktopFrameCompareTests {
    @Test func identicalRegionsMatchOnTheHashAlone() {
        #expect(DesktopFrameCompare.compare(old: plane(), new: plane()) == .identical)
    }

    @Test func differentSizesAreDifferent() {
        #expect(DesktopFrameCompare.compare(old: plane(width: 64), new: plane(width: 32)) == .different)
    }

    @Test func aBlinkingCaretIsSimilarNotDifferent() {
        let caret = plane(block: (x: 10, y: 10, size: 1, fill: 255))
        #expect(DesktopFrameCompare.compare(old: plane(), new: caret) == .similar)
    }

    @Test func aMovedControlIsDifferent() {
        let moved = plane(width: 64, height: 36, block: (x: 0, y: 0, size: 30, fill: 250))
        #expect(DesktopFrameCompare.compare(old: plane(width: 64, height: 36), new: moved) == .different)
    }

    @Test func theCompareRunsAtFullResolutionSoASmallBlockOnAWideFrameIsSeen() {
        // S8: the old non-click compare shrank the frame to 480 px wide first. A 30 x 30 block on a 1920 x 1080
        // frame (900 px, above the 320 px cap) shrinks to about 56 px there, under the cap, and was waved through.
        let old = plane(width: 1920, height: 1080)
        let new = plane(width: 1920, height: 1080, block: (x: 800, y: 400, size: 30, fill: 250))
        #expect(DesktopFrameCompare.compare(old: old, new: new) == .different)
        let shrunkOld = plane(width: 480, height: 270)
        let shrunkNew = plane(width: 480, height: 270, block: (x: 200, y: 100, size: 8, fill: 250))
        #expect(DesktopFrameCompare.compare(old: shrunkOld, new: shrunkNew) == .similar, "what the 480 px compare could not tell apart")
    }

    @Test func theHashSeesASingleChangedByte() {
        let base = plane()
        var bytes = base.rgba
        bytes[bytes.count - 2] = 41
        #expect(DesktopFrameCompare.regionHash(base) != DesktopFrameCompare.regionHash(DesktopPixelPlane(width: base.width, height: base.height, rgba: bytes)))
        #expect(DesktopFrameCompare.regionHash(base) == DesktopFrameCompare.regionHash(plane()))
    }
}


@Suite("Desktop change verdict")
struct DesktopChangeVerdictTests {
    @Test func aFlashThatRevertsIsNotAChange() {
        #expect(!DesktopChangeVerdict.screenChanged(sawChange: true, compare: .identical), "a press flash that went back")
        #expect(!DesktopChangeVerdict.screenChanged(sawChange: true, compare: .similar), "a caret, a clock")
    }

    @Test func aPersistentChangeIsAChange() {
        #expect(DesktopChangeVerdict.screenChanged(sawChange: true, compare: .different))
    }

    @Test func noChangeEventsIsNoChangeWhateverThePixelsSay() {
        #expect(!DesktopChangeVerdict.screenChanged(sawChange: false, compare: .different))
        #expect(!DesktopChangeVerdict.screenChanged(sawChange: false, compare: nil))
    }

    @Test func withNothingToCompareTheStreamsReportStands() {
        #expect(DesktopChangeVerdict.screenChanged(sawChange: true, compare: nil))
    }

    private func event(session: Int, sequence: UInt64, rects: [DesktopRect]) -> DesktopFrameEvent {
        DesktopFrameEvent(mark: DesktopFrameMark(session: session, sequence: sequence), atMs: 0, dirtyRects: rects, pixelWidth: 1280, pixelHeight: 720)
    }

    @Test func theCompareRegionIsWhatTheStreamSaidChanged() {
        let events = [
            event(session: 4, sequence: 8, rects: [DesktopRect(x: 100, y: 60, width: 40, height: 20)]),
            event(session: 4, sequence: 9, rects: [DesktopRect(x: 200, y: 100, width: 10, height: 10)]),
        ]
        #expect(DesktopChangeVerdict.compareRegion(events: events, inputSession: 4) == DesktopRect(x: 100, y: 60, width: 110, height: 50))
    }

    @Test func aFrameWithNoRectanglesOrFromAnotherSessionMeansComparingTheWholeFrame() {
        let known = event(session: 4, sequence: 8, rects: [DesktopRect(x: 100, y: 60, width: 40, height: 20)])
        let unknown = event(session: 4, sequence: 9, rects: [])
        let restarted = event(session: 5, sequence: 1, rects: [DesktopRect(x: 0, y: 0, width: 1280, height: 720)])
        #expect(DesktopChangeVerdict.compareRegion(events: [known, unknown], inputSession: 4) == nil, "unknown, not decisive")
        #expect(DesktopChangeVerdict.compareRegion(events: [restarted], inputSession: 4) == nil, "another session proves nothing")
    }
}


@Suite("Desktop display choice")
struct DesktopDisplayChoiceTests {
    private let displays = [DesktopRect(x: 0, y: 0, width: 1440, height: 900), DesktopRect(x: 1440, y: -180, width: 1920, height: 1080)]

    @Test func aPointPicksTheDisplayItIsOn() {
        #expect(DesktopDisplayChoice.index(containing: DesktopPoint(x: 700, y: 450), in: displays) == 0)
        #expect(DesktopDisplayChoice.index(containing: DesktopPoint(x: 2_000, y: -100), in: displays) == 1)
    }

    @Test func aPointOnNoDisplayPicksNone() {
        #expect(DesktopDisplayChoice.index(containing: DesktopPoint(x: -5, y: 10), in: displays) == nil)
        #expect(DesktopDisplayChoice.index(containing: DesktopPoint(x: 10, y: 10), in: []) == nil)
    }
}
