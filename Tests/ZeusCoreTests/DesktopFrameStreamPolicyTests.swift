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
    @Test func keyDownStartsTheStreamAndAnIdleStreamStopsTenSecondsLater() {
        var lifecycle = DesktopFrameStreamLifecycle()
        #expect(lifecycle.handle(.keyDown, nowMs: 1_000) == .start)
        #expect(lifecycle.isRunning)
        #expect(lifecycle.tick(nowMs: 10_999) == .none)
        #expect(lifecycle.tick(nowMs: 11_000) == .stop)
        #expect(!lifecycle.isRunning)
        #expect(lifecycle.tick(nowMs: 99_000) == .none, "nothing left to stop")
    }

    @Test func wakeAndSessionStartAlsoStartIt() {
        var wake = DesktopFrameStreamLifecycle()
        #expect(wake.handle(.wake, nowMs: 0) == .start)
        var session = DesktopFrameStreamLifecycle()
        #expect(session.handle(.sessionStart, nowMs: 0) == .start)
        #expect(session.handle(.keyDown, nowMs: 50) == .none, "already running")
    }

    @Test func itKeepsRunningDuringARunAndStopsTenSecondsAfterTheRunEnds() {
        var lifecycle = DesktopFrameStreamLifecycle()
        _ = lifecycle.handle(.keyDown, nowMs: 0)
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
        #expect(lifecycle.handle(.keyDown, nowMs: 200) == .none, "no capture while a review card is open")
        #expect(lifecycle.handle(.wake, nowMs: 300) == .none)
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
    private let patchRect = DesktopRect(x: 100, y: 100, width: 240, height: 108)
    private let observed = DesktopFrameMark(session: 3, sequence: 40)

    private func changes(sequence: UInt64, session: Int = 3, rects: [DesktopRect], continuous: Bool = true) -> DesktopFrameChanges {
        DesktopFrameChanges(latest: DesktopFrameMark(session: session, sequence: sequence), dirtyRects: rects,
                            continuous: continuous, pixelWidth: 1920, pixelHeight: 1080)
    }

    @Test func aTargetThatStillLooksAndBelongsTheSameProceeds() {
        let identity = DesktopTargetIdentity(frontmostProcessID: 501, focusedElementIdentity: 77)
        #expect(DesktopClickRecheck.evaluate(observed: identity, current: identity, patch: .unchanged) == .proceed)
        #expect(DesktopClickRecheck.evaluate(observed: identity, current: identity, patch: .compared(.identical)) == .proceed)
        #expect(DesktopClickRecheck.evaluate(observed: identity, current: identity, patch: .compared(.similar)) == .proceed)
    }

    @Test func aChangedPatchRefusesTheStep() {
        let identity = DesktopTargetIdentity(frontmostProcessID: 501, focusedElementIdentity: 77)
        #expect(DesktopClickRecheck.evaluate(observed: identity, current: identity, patch: .compared(.different)) == .refuse(.patchChanged))
    }

    @Test func aDifferentFrontmostAppRefusesEvenWhenThePixelsMatch() {
        let before = DesktopTargetIdentity(frontmostProcessID: 501, focusedElementIdentity: 77)
        let after = DesktopTargetIdentity(frontmostProcessID: 812, focusedElementIdentity: 77)
        #expect(DesktopClickRecheck.evaluate(observed: before, current: after, patch: .unchanged) == .refuse(.frontmostAppChanged))
    }

    @Test func aDifferentFocusedElementRefuses() {
        let before = DesktopTargetIdentity(frontmostProcessID: 501, focusedElementIdentity: 77)
        let after = DesktopTargetIdentity(frontmostProcessID: 501, focusedElementIdentity: 78)
        #expect(DesktopClickRecheck.evaluate(observed: before, current: after, patch: .unchanged) == .refuse(.focusChanged))
    }

    @Test func anUnknownIdentityPartIsNotComparedAndNoFrameRefuses() {
        let known = DesktopTargetIdentity(frontmostProcessID: 501, focusedElementIdentity: 77)
        let unknown = DesktopTargetIdentity()
        #expect(DesktopClickRecheck.evaluate(observed: unknown, current: known, patch: .unchanged) == .proceed)
        #expect(DesktopClickRecheck.evaluate(observed: known, current: unknown, patch: .unchanged) == .proceed)
        #expect(DesktopClickRecheck.evaluate(observed: known, current: known, patch: .noFrame) == .refuse(.noCurrentFrame))
    }

    @Test func theStreamSkipsThePixelCompareOnlyWhenItProvesThePatchUntouched() {
        let outside = DesktopRect(x: 900, y: 600, width: 50, height: 50)
        let inside = DesktopRect(x: 150, y: 120, width: 10, height: 10)
        #expect(!DesktopClickRecheck.needsPixelCompare(since: observed, changes: changes(sequence: 40, rects: []), patch: patchRect), "same frame")
        #expect(!DesktopClickRecheck.needsPixelCompare(since: observed, changes: changes(sequence: 44, rects: [outside]), patch: patchRect))
        #expect(DesktopClickRecheck.needsPixelCompare(since: observed, changes: changes(sequence: 44, rects: [outside, inside]), patch: patchRect))
        #expect(DesktopClickRecheck.needsPixelCompare(since: observed, changes: changes(sequence: 44, rects: [outside], continuous: false), patch: patchRect), "history has a gap")
        #expect(DesktopClickRecheck.needsPixelCompare(since: observed, changes: changes(sequence: 2, session: 4, rects: []), patch: patchRect), "the stream restarted")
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
