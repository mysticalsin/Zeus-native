import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// The frame stream, settle and click-time recheck, driven through the real executor against `SyntheticDesktop`
/// (scripted frames on a fake clock, a recording input poster). No display, capture, Accessibility or event is
/// real, and nothing here asks for a permission.
///
/// Nested in the Desktop Copilot suite on purpose: these drive the shared executor singleton, and a serialized
/// parent keeps its children from running beside each other.
extension DesktopCopilotAppTests {
@MainActor
@Suite("Desktop frame stream and click-time recheck", .serialized)
struct DesktopFrameStreamAppTests {
    // MARK: Rig

    /// Runs `body` with the executor pointed at a fresh synthetic desktop and everything restored afterwards.
    private func withDesk(
        configure: (SyntheticDesktop) -> Void = { _ in },
        body: (SyntheticDesktop, DesktopCopilotExecutor) async throws -> Void
    ) async throws {
        let desk = SyntheticDesktop()
        configure(desk)
        let executor = DesktopCopilotExecutor.shared
        let review = DesktopActionReviewController.shared
        let priorHost = executor.host
        executor.resetSession()
        executor.testingInstallHost(desk)
        executor.accessibilityTrustedOverride = { true }
        executor.screenPermissionOverride = { true }
        executor.physicalPointerEnabledOverride = { true }
        executor.counters = DesktopRunCounters()
        review.testingDeclinesWithoutOverride = true
        review.approvalOverride = { _ in true }
        defer {
            executor.cancel()
            executor.testingInstallHost(priorHost)
            executor.accessibilityTrustedOverride = nil
            executor.screenPermissionOverride = nil
            executor.physicalPointerEnabledOverride = nil
            executor.onParkWindowIfCovering = nil
            review.approvalOverride = nil
            review.testingDeclinesWithoutOverride = false
            DesktopOverlayMarksController.shared.clear()
        }
        try await body(desk, executor)
    }

    private func observe(_ executor: DesktopCopilotExecutor) async {
        let frame = await executor.capturePrimaryFrame()
        _ = await executor.observe(frame: frame, shareHints: false)
    }

    /// A click on the synthetic Save button's centre: pressed through Accessibility, never the raw pointer.
    private func saveButtonClick(_ desk: SyntheticDesktop) throws -> DesktopActionStep {
        let mapped = DesktopControlMap.build(
            snapshot: DesktopControlSnapshot(windowID: desk.windowID, controls: desk.controls), bounds: desk.displayBounds
        )
        let save = try #require(mapped.first { $0.name == "Save" })
        return DesktopActionStep(action: .click, x: Double(save.x), y: Double(save.y))
    }

    /// A click on empty note area: no control is hit, so it takes the raw pointer path.
    private let emptyAreaClick = DesktopActionStep(action: .click, x: 100, y: 100)
    private let scroll = DesktopActionStep(action: .scroll, dy: 300)

    private func elapsedMs(_ desk: SyntheticDesktop, _ body: () async throws -> Void) async rethrows -> Double {
        let start = desk.nowMs()
        try await body()
        return desk.nowMs() - start
    }

    // MARK: Stream lifecycle

    @Test func aRunStartsTheStreamAndItsEndStartsTheTenSecondStopClock() async throws {
        try await withDesk { desk, executor in
            // The agent routes a desktop run: that is the only thing that asks for the stream.
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            #expect(desk.streamRunning, "an observation brings the stream up")
            _ = try await executor.execute(steps: [scroll])
            #expect(desk.lifecycleNotes.first == .sessionStart)
            let runNotes = desk.lifecycleNotes.filter { $0 == .runStarted || $0 == .runEnded }
            #expect(runNotes == [.runStarted, .runEnded])
            #expect(desk.streamRunning, "still up for the next round of the run")
            executor.finishRun()
            desk.advanceClock(byMs: 9_999)
            desk.tickStream()
            #expect(desk.streamRunning)
            desk.advanceClock(byMs: 1)
            desk.tickStream()
            #expect(!desk.streamRunning, "stopped 10 s after the run ended")
        }
    }

    @Test func anObservationOutsideARoutedRunStartsNoStreamAndUsesTheOneShotCapture() async throws {
        try await withDesk { desk, executor in
            let frame = try #require(await executor.capturePrimaryFrame())
            #expect(frame.mark == .none, "a one-shot frame, not a stream frame")
            #expect(desk.lifecycleNotes.isEmpty, "nothing asked for a stream")
            #expect(!desk.streamRunning)
            #expect(desk.captureCount == 1)
        }
    }

    @Test func aTypedOrVoiceDesktopRunStartsTheStreamAndALocalCommandNeverDoes() async throws {
        let local = try await DesktopBench.run(.localPhrasebook)
        #expect(local.streamNotes.isEmpty, "a local command needs no capture")
        let routed = try await DesktopBench.run(.modelThreeStep)
        #expect(routed.streamNotes.first == "sessionStart", "the agent asks for the stream when it routes a desktop run")
        #expect(routed.streamNotes.filter { $0 == "sessionStart" }.count == 1)
    }

    @Test func theIdleStopForgetsTheObservedFrame() async throws {
        try await withDesk { desk, executor in
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            _ = try await executor.execute(steps: [scroll])
            #expect(executor.hasObservationState, "kept for the next round of the run")
            // The session ends at the host only: the executor's own end-of-run reset is not what forgets here.
            desk.frameStreamNote(.sessionEnd)
            desk.advanceClock(byMs: 10_000)
            desk.tickStream()
            #expect(!desk.streamRunning)
            #expect(!executor.hasObservationState, "pixels of a screen seen ten seconds ago are not kept")
        }
    }

    @Test func aLocalOnlyStepNeverTouchesTheStream() async throws {
        try await withDesk { desk, executor in
            _ = try await executor.execute(steps: [scroll], localOnly: true)
            #expect(desk.lifecycleNotes.isEmpty)
            #expect(!desk.streamRunning)
            #expect(executor.counters.screenshots == 0)
        }
    }

    @Test func aReviewCardStopsTheStreamAtOnceAndNothingIsReadWhileItIsOpen() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            var runningWhileOpen: [Bool] = []
            var readsWhileOpen: [Int] = []
            var frameWhileOpen: [Bool] = []
            DesktopActionReviewController.shared.approvalOverride = { _ in
                runningWhileOpen.append(desk.streamRunning)
                readsWhileOpen.append(desk.latestFrameReads)
                frameWhileOpen.append(await desk.latestFrame(maxAgeMs: 250) != nil)
                return true
            }
            let readsBefore = desk.latestFrameReads
            _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            #expect(runningWhileOpen == [false])
            #expect(frameWhileOpen == [false], "a frame from before the card is not served while it is open")
            #expect(readsWhileOpen == [readsBefore])
            let notes = desk.lifecycleNotes
            let opened = try #require(notes.firstIndex(of: .reviewOpened))
            let closed = try #require(notes.firstIndex(of: .reviewClosed))
            #expect(opened < closed)
            #expect(desk.streamRunning, "back after the card closed, for the recheck")
        }
    }

    // MARK: Stale frames

    @Test func aStaleStreamFrameFallsBackToAOneShotCaptureAndTheStepProceeds() async throws {
        try await withDesk { desk, executor in
            desk.streamStalled = true
            await observe(executor)
            #expect(desk.captureCount == 1, "a stale stream does not leave the agent blind: one capture through the host")
            #expect(executor.cachedObservation?.frame.mark == DesktopFrameMark.none)
            _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            #expect(desk.pressedControlIDs == ["save"], "the recheck compared a fresh one-shot frame and found the target unchanged")
            #expect(desk.captureCount >= 2)
        }
    }

    @Test func aStreamThatCannotComeBackAfterReviewSendsTheRecheckStraightToAOneShotCapture() async throws {
        try await withDesk { desk, executor in
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            var streamReadsWhenItDied = 0
            DesktopActionReviewController.shared.approvalOverride = { _ in
                streamReadsWhenItDied = desk.latestFrameReads
                desk.streamUnavailable = true
                return true
            }
            _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            #expect(desk.pressedControlIDs == ["save"])
            #expect(desk.latestFrameReads == streamReadsWhenItDied, "nothing waited on a stream that was gone")
            #expect(desk.captureCount == 2, "the recheck, then the verification, each read one frame through the host")
            #expect(executor.counters.actionPathFrameReads == 2)
            #expect(desk.lifecycleNotes.filter { $0 == .sessionStart }.count == 1, "the recheck did not ask for a stream again")
        }
    }

    @Test func aStreamThatDiedDuringReviewStillRefusesAChangedPatch() async throws {
        try await withDesk { desk, executor in
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            DesktopActionReviewController.shared.approvalOverride = { _ in
                desk.streamUnavailable = true
                desk.injectRepaint()
                return true
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            }
            #expect(desk.pressedControlIDs.isEmpty)
        }
    }

    @Test func aStaleStreamStillRefusesAChangedPatchThroughTheOneShotCapture() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            DesktopActionReviewController.shared.approvalOverride = { _ in
                desk.streamStalled = true
                desk.injectRepaint()
                return true
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            }
            #expect(desk.pressedControlIDs.isEmpty)
            #expect(executor.cachedObservation == nil)
        }
    }

    @Test func whenNoStreamCanBeStartedTheOneShotCaptureIsTheFallback() async throws {
        try await withDesk(configure: { $0.streamUnavailable = true }) { desk, executor in
            let frame = try #require(await executor.capturePrimaryFrame())
            #expect(frame.mark == .none)
            #expect(desk.captureCount == 1)
            #expect(executor.counters.jpegDecodes == 1)
        }
    }

    // MARK: Click-time recheck (G5)

    @Test func aPatchThatChangedDuringReviewRefusesTheStepAndForgetsTheObservation() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            DesktopActionReviewController.shared.approvalOverride = { _ in
                desk.injectRepaint()
                return true
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            }
            #expect(desk.pressedControlIDs.isEmpty, "nothing was pressed")
            #expect(executor.cachedObservation == nil, "the agent must look again")
        }
    }

    @Test func aDifferentTargetAppAtApprovalTimeRefusesEvenWithMatchingPixels() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            DesktopActionReviewController.shared.approvalOverride = { _ in
                desk.targetOwnerPID = 812
                return true
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            }
            #expect(desk.pressedControlIDs.isEmpty)
        }
    }

    @Test func aDifferentFocusedElementRefusesTheStep() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            DesktopActionReviewController.shared.approvalOverride = { _ in
                desk.focusedIdentity = 78
                return true
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            }
            #expect(desk.pressedControlIDs.isEmpty)
        }
    }

    @Test func aTargetThatStillMatchesIsPressed() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            #expect(desk.pressedControlIDs == ["save"])
        }
    }

    @Test func theRawClickRechecksJustBeforeItPostsAndRefusesAChangedPatch() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            // The pointer has moved and the bar parks: a repaint lands in the patch right before the click.
            executor.onParkWindowIfCovering = { _ in
                desk.injectRepaint()
                return false
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [emptyAreaClick])
            }
            #expect(!desk.postedEvents.contains { if case .click = $0 { true } else { false } }, "no click went out")
        }
    }

    @Test func theRawClickRefusesWhenTheTargetAppChangedAfterTheApprovalCheck() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            executor.onParkWindowIfCovering = { _ in
                desk.targetOwnerPID = 812
                return false
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [emptyAreaClick])
            }
            #expect(!desk.postedEvents.contains { if case .click = $0 { true } else { false } })
        }
    }

    @Test func aChangeOutsideThePatchStillComparesThePatchAtClickTimeAndProceeds() async throws {
        try await withDesk(configure: { $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true }) { desk, executor in
            await observe(executor)
            executor.onParkWindowIfCovering = { _ in
                // Bottom-right corner: far from a click near the top-left.
                desk.injectRepaint(dirtyRect: DesktopRect(x: 1_000, y: 600, width: 50, height: 50))
                return false
            }
            _ = try await executor.execute(steps: [emptyAreaClick])
            #expect(desk.postedEvents.contains { if case .click = $0 { true } else { false } })
            #expect(executor.counters.actionPathFrameReads == 4, "the recheck, the baseline once the pointer arrived, the recheck right before the click, and the verification compare")
        }
    }

    @Test func aDirtyRectangleThatMissesThePatchDoesNotExcuseAChangedPatch() async throws {
        try await withDesk(configure: { $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true }) { desk, executor in
            await observe(executor)
            executor.onParkWindowIfCovering = { _ in
                // The stream says the corner changed; the pixels in the click patch changed too. Pixels decide.
                desk.injectRepaint(
                    dirtyRect: DesktopRect(x: 1_000, y: 600, width: 50, height: 50),
                    paintedRect: DesktopRect(x: 100, y: 60, width: 100, height: 50)
                )
                return false
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [emptyAreaClick])
            }
            #expect(!desk.postedEvents.contains { if case .click = $0 { true } else { false } }, "no click went out")
            #expect(executor.cachedObservation == nil)
        }
    }

    @Test func aRawClickWithNothingChangingComparesAFrameAtEachRecheck() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            _ = try await executor.execute(steps: [emptyAreaClick])
            #expect(desk.postedEvents.contains { if case .click = $0 { true } else { false } })
            #expect(executor.counters.actionPathFrameReads == 4, "after the observation: the recheck, the baseline once the pointer arrived, the one right before the click, and the verification compare")
        }
    }

    // MARK: Full-resolution compare (S8)

    private static func snapshot(width: Int, height: Int, block: (x: Int, y: Int, size: Int)? = nil) -> DesktopCopilotExecutor.FrameSnapshot {
        var pixels = [UInt8](repeating: 40, count: width * height * 4)
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        if let block {
            for row in block.y..<(block.y + block.size) {
                for column in block.x..<(block.x + block.size) {
                    let index = (row * width + column) * 4
                    pixels[index] = 250; pixels[index + 1] = 250; pixels[index + 2] = 250
                }
            }
        }
        let image: CGImage = pixels.withUnsafeMutableBytes { raw in
            CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!.makeImage()!
        }
        return DesktopCopilotExecutor.FrameSnapshot(
            jpegData: Data([1]), cgImage: image, width: width, height: height,
            capturedAtMs: 0, displayBounds: DesktopRect(x: 0, y: 0, width: 1440, height: 900)
        )
    }

    @Test func aSmallBlockOnAWideFrameIsSeenByTheKeyboardStepCompare() {
        // The old compare shrank the frame to 480 px wide: this 30 x 30 block became about 56 changed pixels, under
        // the 320 pixel allowance, and was waved through.
        let old = Self.snapshot(width: 1920, height: 1080)
        let changed = Self.snapshot(width: 1920, height: 1080, block: (x: 800, y: 400, size: 30))
        let keyboardStep = DesktopActionStep(action: .press, text: "tab")
        #expect(DesktopCopilotExecutor.patchCompare(old: old, current: changed, step: keyboardStep) == .different)
        #expect(!DesktopCopilotExecutor.patchMatches(old: old, current: changed, step: keyboardStep))
        #expect(DesktopCopilotExecutor.patchCompare(old: old, current: Self.snapshot(width: 1920, height: 1080), step: keyboardStep) == .identical)
    }

    @Test func theClickPatchIsComparedAtFullResolutionToo() {
        let old = Self.snapshot(width: 1920, height: 1080)
        let swapped = Self.snapshot(width: 1920, height: 1080, block: (x: 940, y: 520, size: 40))
        let click = DesktopActionStep(action: .click, x: 500, y: 500)
        #expect(DesktopCopilotExecutor.patchCompare(old: old, current: swapped, step: click) == .different)
        let farAway = Self.snapshot(width: 1920, height: 1080, block: (x: 100, y: 100, size: 40))
        #expect(DesktopCopilotExecutor.patchCompare(old: old, current: farAway, step: click) == .identical, "outside the patch")
    }

    // MARK: Settle

    @Test func aStepThatChangesNothingIsCalledAtTheMinimumWithNoSleepAndNoFrameRead() async throws {
        try await withDesk(configure: { $0.reactionDelaysMs = [] }) { desk, executor in
            await observe(executor)
            let readsBefore = executor.counters.screenshots
            var output: DesktopCopilotExecutor.ExecutionOutput?
            let waited = try await elapsedMs(desk) { output = try await executor.execute(steps: [scroll]) }
            #expect(output?.unverified == true, "no visible change is reported")
            #expect(waited >= 150 && waited < 200, "pointer minimum, then done: \(waited) ms")
            #expect(desk.fixedSleepMs == 0)
            #expect(executor.counters.screenshots == readsBefore, "settle and verify read no frame")
        }
    }

    @Test func aChangeIsVerifiedOnlyOnceTheScreenHasGoneQuietAndNeverBySleeping() async throws {
        try await withDesk(configure: { $0.reactionDelaysMs = [10, 250] }) { desk, executor in
            await observe(executor)
            // The screen was already changing (a video): no early exit, so the full quiet window is what is measured.
            desk.markScreenNoisy()
            var output: DesktopCopilotExecutor.ExecutionOutput?
            let waited = try await elapsedMs(desk) { output = try await executor.execute(steps: [scroll]) }
            #expect(output?.unverified == false)
            #expect(waited >= 570 && waited < 640, "second change at 250 ms, then 320 ms quiet: \(waited) ms")
            #expect(desk.fixedSleepMs == 0)
        }
    }

    @Test func theQuietWindowHoldsBackTheNextInput() async throws {
        try await withDesk(configure: { $0.reactionDelaysMs = [10, 250] }) { desk, executor in
            await observe(executor)
            // The screen was already changing (a video): no early exit, so the full quiet window is what is measured.
            desk.markScreenNoisy()
            var postTimes: [Double] = []
            desk.onPost = { _ in postTimes.append(desk.nowMs()) }
            _ = try await executor.execute(steps: [scroll, scroll])
            #expect(postTimes.count == 2)
            let gap = (postTimes.last ?? 0) - (postTimes.first ?? 0)
            #expect(gap >= 570 && gap < 640, "the second input waited for the first one's screen to go quiet: \(gap) ms")
        }
    }

    @Test func aScreenThatNeverStopsChangingIsHeldToThePointerTimeout() async throws {
        try await withDesk(configure: { $0.reactionDelaysMs = Array(stride(from: 10, through: 3_500, by: 100)) }) { desk, executor in
            await observe(executor)
            // The screen was already changing (a video): no early exit, so the full quiet window is what is measured.
            desk.markScreenNoisy()
            let stepMs = try await elapsedMs(desk) { _ = try await executor.execute(steps: [scroll]) }
            #expect(stepMs >= 2_800 && stepMs < 2_900, "hard timeout: \(stepMs) ms")
            #expect(desk.fixedSleepMs == 0)
        }
    }

    @Test func aKeyboardStepUsesTheShorterQuietWindow() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            // The screen was already changing (a video): no early exit, so the full quiet window is what is measured.
            desk.markScreenNoisy()
            let stepMs = try await elapsedMs(desk) {
                _ = try await executor.execute(steps: [DesktopActionStep(action: .press, text: "tab")])
            }
            #expect(stepMs >= 160 && stepMs < 200, "change at 10 ms, then 160 ms quiet: \(stepMs) ms")
        }
    }

    @Test func aChangeThatLandsDuringTheInputItselfIsStillCounted() async throws {
        try await withDesk { desk, executor in
            await observe(executor)
            // Posting the input takes a while (a slow Accessibility call): the app repaints 10 ms after the input
            // went out, long before verification starts. Settling from the verify time would never see it.
            desk.onPost = { _ in
                desk.onPost = nil
                desk.advanceClock(byMs: 400)
            }
            let output = try await executor.execute(steps: [scroll])
            #expect(output.unverified == false, "the screen did change after the input")
        }
    }

    @Test func aChangeInsideTheClickPatchIsConfirmedAfterTheQuietWindowNotAtOnce() async throws {
        try await withDesk(configure: {
            $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true
            $0.reactionDirtyRect = DesktopRect(x: 100, y: 60, width: 40, height: 20)
        }) { desk, executor in
            await observe(executor)
            let waited = try await elapsedMs(desk) { _ = try await executor.execute(steps: [emptyAreaClick]) }
            #expect(waited >= 300, "touching the click patch is not enough to be done: \(waited) ms")
        }
    }

    // MARK: Early settle exit

    private func configureOutsideTheClickPatch(_ desk: SyntheticDesktop) {
        desk.frameWidth = 1280; desk.frameHeight = 720; desk.regionPainting = true
        desk.reactionDirtyRect = DesktopRect(x: 1_000, y: 600, width: 40, height: 20)
        // The click's review restarts the stream; its first frame read is slow, so the new session has watched a while.
        desk.watchedAfterRestartMs = 200
    }

    @Test func aStableChangeOutsideThePressedControlEndsTheSettleEarly() async throws {
        try await withDesk(configure: { configureOutsideTheClickPatch($0) }) { desk, executor in
            await observeInARoutedRun(executor, desk)
            var output: DesktopCopilotExecutor.ExecutionOutput?
            var clickPostedAtMs = 0.0
            desk.onPost = { event in if case .click = event { clickPostedAtMs = desk.nowMs() } }
            _ = try await elapsedMs(desk) { output = try await executor.execute(steps: [emptyAreaClick]) }
            let verifyMs = desk.nowMs() - clickPostedAtMs
            #expect(output?.unverified == false)
            #expect(verifyMs < 100, "change at 10 ms and a second frame 50 ms later, not the 320 ms quiet window: \(verifyMs) ms")
            #expect(executor.counters.actionPathFrameReads <= 4, "the confirming frame is the one read verification needs anyway")
        }
    }

    @Test func aChangeOnlyInsideThePressedControlKeepsTheFullQuietWindow() async throws {
        try await withDesk(configure: {
            $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true
            $0.reactionDirtyRect = DesktopRect(x: 100, y: 60, width: 40, height: 20)
        }) { desk, executor in
            await observe(executor)
            let waited = try await elapsedMs(desk) { _ = try await executor.execute(steps: [emptyAreaClick]) }
            #expect(waited >= 300, "a press flash is inside the control and may still go back: \(waited) ms")
        }
    }

    @Test func aChangeInARegionThatWasAlreadyChangingKeepsTheFullQuietWindow() async throws {
        try await withDesk(configure: { configureOutsideTheClickPatch($0) }) { desk, executor in
            await observe(executor)
            desk.markScreenNoisy()
            let waited = try await elapsedMs(desk) { _ = try await executor.execute(steps: [emptyAreaClick]) }
            #expect(waited >= 300, "the screen was already changing there, so a change says nothing yet: \(waited) ms")
        }
    }

    @Test func aFlashOutsideTheControlThatGoesBackIsNotAnEarlyExit() async throws {
        try await withDesk(configure: {
            configureOutsideTheClickPatch($0)
            $0.frameFillSequence = [40, 90, 40, 40]
            $0.reactionDelaysMs = [10, 30]
        }) { desk, executor in
            await observe(executor)
            var output: DesktopCopilotExecutor.ExecutionOutput?
            let waited = try await elapsedMs(desk) { output = try await executor.execute(steps: [emptyAreaClick]) }
            #expect(waited >= 300, "the second frame showed the screen back as it was, so it kept waiting: \(waited) ms")
            #expect(output?.unverified == true, "the flash went back: nothing changed")
        }
    }

    // MARK: Re-review 3

    /// A routed run that has been going for a while: the stream is up from the first look, and the model's turn
    /// sits between that look and the first input.
    private func observeInARoutedRun(_ executor: DesktopCopilotExecutor, _ desk: SyntheticDesktop) async {
        executor.noteFrameStream(.sessionStart)
        await observe(executor)
        desk.advanceClock(byMs: 600)
    }

    private final class OnceFlag: @unchecked Sendable { var fired = false }

    /// Cancels the run once, from inside the first whole-frame compare: the suspension where an epoch is lost.
    private func cancelDuringTheNextCompare() {
        let flag = OnceFlag()
        DesktopCopilotExecutor.testingAfterCompare = {
            guard !flag.fired else { return }
            flag.fired = true
            await MainActor.run { DesktopCopilotExecutor.shared.cancel() }
        }
    }

    @Test func aRunCancelledDuringTheVerifyCompareLeavesTheGuardUntouched() async throws {
        defer { DesktopCopilotExecutor.testingAfterCompare = nil }
        // The flash lies inside the pressed control, so there is no early exit: the one compare is the verdict's.
        try await withDesk(configure: {
            $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true
            $0.reactionDirtyRect = DesktopRect(x: 100, y: 60, width: 40, height: 20)
            $0.frameFillSequence = [40, 90, 40, 40]
            $0.reactionDelaysMs = [10, 30]
        }) { desk, executor in
            await observe(executor)
            cancelDuringTheNextCompare()
            _ = try? await executor.execute(steps: [emptyAreaClick])
            #expect(executor.guardState == DesktopActionGuardState(), "a cancelled run wrote its verdict into the guard")
            #expect(!executor.hasObservationState)
        }
    }

    @Test func aRunCancelledDuringTheOneShotCompareLeavesNoFrameBehind() async throws {
        defer { DesktopCopilotExecutor.testingAfterCompare = nil }
        try await withDesk(configure: { $0.streamUnavailable = true }) { desk, executor in
            await observe(executor)
            cancelDuringTheNextCompare()
            _ = try? await executor.execute(steps: [emptyAreaClick])
            #expect(!executor.hasObservationState, "a cancelled run wrote a frame into the cache after cancel()")
            #expect(executor.guardState == DesktopActionGuardState())
        }
    }

    @Test func aClickAfterADisplayChangeLeavesNoHistoryAndDoesNotExitEarly() async throws {
        try await withDesk(configure: { configureOutsideTheClickPatch($0) }) { desk, executor in
            await observeInARoutedRun(executor, desk)
            desk.markScreenNoisy()
            // The display changed: a new stream whose history knows nothing of the video.
            desk.restartStream(keepingHistory: false)
            let waited = try await elapsedMs(desk) { _ = try await executor.execute(steps: [emptyAreaClick]) }
            #expect(waited >= 300, "no history to tell noise from a reaction, yet the wait ended after \(waited) ms")
        }
    }

    @Test func aReviewRestartKeepsTheNoiseItHadSeenSoAVideoStillReadsAsNoise() async throws {
        try await withDesk(configure: { configureOutsideTheClickPatch($0) }) { desk, executor in
            await observeInARoutedRun(executor, desk)
            desk.markScreenNoisy()
            // A review card closed: the stream is a new session, and the rectangles it saw before are kept.
            desk.restartStream()
            let waited = try await elapsedMs(desk) { _ = try await executor.execute(steps: [emptyAreaClick]) }
            #expect(waited >= 300, "a change where a video was playing ended the wait after \(waited) ms")
        }
    }

    @Test func aReviewRestartAfterAShortStreamDoesNotExitEarly() async throws {
        try await withDesk(configure: { configureOutsideTheClickPatch($0); $0.watchedAfterRestartMs = 160 }) { desk, executor in
            // A short stream, a 2 s blind review card, then 160 ms watched: the new session is old enough (150 ms)
            // but the watched total is still under 500 ms, so only the total holds the full wait.
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            desk.restartStream(blindMs: 2_000)
            var clickAt = 0.0
            var observed: DesktopStreamObserved?
            desk.onPost = { event in
                guard case .click = event else { return }
                clickAt = desk.nowMs()
                observed = desk.frameObservedMs(atMs: clickAt)
            }
            _ = try await executor.execute(steps: [emptyAreaClick])
            let watched = try #require(observed)
            #expect(watched.totalMs < 500 && watched.sessionMs >= 150,
                    "precondition: watched \(watched.totalMs) ms in all, \(watched.sessionMs) ms in this session")
            let verifyMs = desk.nowMs() - clickAt
            #expect(verifyMs >= 300, "the review time counted as watched: the wait ended after \(verifyMs) ms")
        }
    }

    @Test func aReviewRestartAfterALongStreamOnAQuietScreenStillExitsEarly() async throws {
        try await withDesk(configure: { configureOutsideTheClickPatch($0) }) { desk, executor in
            await observeInARoutedRun(executor, desk)
            desk.restartStream(blindMs: 2_000)
            var clickAt = 0.0
            desk.onPost = { event in if case .click = event { clickAt = desk.nowMs() } }
            _ = try await executor.execute(steps: [emptyAreaClick])
            let verifyMs = desk.nowMs() - clickAt
            #expect(verifyMs < 100, "a reviewed click on a quiet screen took \(verifyMs) ms to verify")
        }
    }

    @Test func twoReportedRectanglesAreConfirmedEachOnItsOwnNotOverTheirUnion() async throws {
        // Confirm finding 3 (REG-1642): the app repainted something that was not reported between two reported
        // rectangles; those two went back. Over their union the frame differs, over each of them it does not.
        try await withDesk(configure: {
            $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true
            $0.watchedAfterRestartMs = 200
            $0.reactionDirtyRect = DesktopRect(x: 1_000, y: 600, width: 40, height: 20)
            $0.reactionExtraDirtyRects = [DesktopRect(x: 1_200, y: 600, width: 40, height: 20)]
            $0.reactionPaintedRect = DesktopRect(x: 1_100, y: 600, width: 40, height: 20)
        }) { desk, executor in
            await observeInARoutedRun(executor, desk)
            var clickAt = 0.0
            desk.onPost = { event in if case .click = event { clickAt = desk.nowMs() } }
            _ = try await executor.execute(steps: [emptyAreaClick])
            let verifyMs = desk.nowMs() - clickAt
            #expect(verifyMs >= 300, "the confirming compare spanned the unreported change between the rectangles: \(verifyMs) ms")
        }
    }

    @Test func aFocusRingOnAScaledFrameIsStillTheControl() async throws {
        // Confirm finding 3 (REG-1643): a 1.5x frame grows the 8 point pad to 12 pixels; the ring repaints 10
        // pixels outside the Save button's frame.
        try await withDesk(configure: {
            $0.frameWidth = 2_160; $0.frameHeight = 1_350; $0.regionPainting = true
            $0.watchedAfterRestartMs = 200
            // Save is 80 x 30 points at (120, 120): 120 x 45 pixels at (180, 180).
            $0.reactionDirtyRect = DesktopRect(x: 170, y: 170, width: 140, height: 65)
        }) { desk, executor in
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            desk.advanceClock(byMs: 600)
            let save = try saveButtonClick(desk)
            // Measured from the press, not from the start of the step: the slow first read comes before it.
            var pressedAt = 0.0
            desk.onPress = { pressedAt = desk.nowMs() }
            _ = try await executor.execute(steps: [save])
            let waited = desk.nowMs() - pressedAt
            #expect(desk.pressedControlIDs == ["save"])
            #expect(waited >= 300, "the focus ring, 10 pixels outside the button on a 1.5x frame, ended the wait after \(waited) ms")
        }
    }

    /// Posts of the first click and of the step after it, on the fake clock.
    private func gapBetweenTheClickAndTheNextStep(_ desk: SyntheticDesktop, _ executor: DesktopCopilotExecutor) async throws -> Double {
        var clickAt: Double?
        var nextAt: Double?
        desk.onPost = { event in
            switch event {
            case .click where clickAt == nil: clickAt = desk.nowMs()
            case .scroll where nextAt == nil: nextAt = desk.nowMs()
            default: break
            }
        }
        _ = try await executor.execute(steps: [emptyAreaClick, scroll])
        return try #require(nextAt) - #require(clickAt)
    }

    @Test func aTwoPhaseTransitionWithAGapIsNotCutOffBetweenItsPhases() async throws {
        try await withDesk(configure: {
            configureOutsideTheClickPatch($0)
            $0.reactionDelaysMs = [10, 80]
        }) { desk, executor in
            await observeInARoutedRun(executor, desk)
            let gap = try await gapBetweenTheClickAndTheNextStep(desk, executor)
            #expect(gap >= 180, "the second phase landed at 80 ms; the next step must start 100 ms after it, not \(gap) ms after the click")
        }
    }

    @Test func aSteppedSpinnerOutsideTheControlDoesNotEndTheWaitWhileMoreStepsFollow() async throws {
        try await withDesk(configure: {
            configureOutsideTheClickPatch($0)
            $0.reactionDelaysMs = [10, 80, 150, 220]
        }) { desk, executor in
            await observeInARoutedRun(executor, desk)
            let gap = try await gapBetweenTheClickAndTheNextStep(desk, executor)
            #expect(gap >= 320, "the last step of the spinner drew at 220 ms; the next step started \(gap) ms after the click")
        }
    }

    // MARK: Frame reads and JPEGs

    @Test func aStepReadsOneFrameToConfirmAChangeAndAReviewedClickReadsAnotherForTheRecheck() async throws {
        try await withDesk { desk, executor in
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            _ = try await executor.execute(steps: [scroll])
            #expect(executor.counters.actionPathFrameReads == 1, "the pixel compare that confirms the change")
            await observe(executor)
            _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            #expect(executor.counters.actionPathFrameReads == 3, "plus the recheck after review and the confirming compare")
            #expect(executor.counters.jpegDecodes == 0)
        }
    }

    @Test func aJPEGIsEncodedOnlyWhenAModelUploadAsksForOne() async throws {
        try await withDesk { desk, executor in
            executor.noteFrameStream(.sessionStart)
            let frame = try #require(await executor.capturePrimaryFrame())
            _ = await executor.observe(frame: frame, shareHints: false)
            _ = try await executor.execute(steps: [try saveButtonClick(desk)])
            #expect(executor.counters.jpegEncodes == 0, "no JPEG round trip on the action path")
            let upload = try #require(await executor.capturePrimaryFrame())
            _ = await executor.observe(frame: upload, shareHints: false, prepareJPEG: true)
            #expect(executor.counters.jpegEncodes == 1, "encoded during the Accessibility walk")
            let jpeg = upload.jpegData
            #expect(jpeg.starts(with: [0xFF, 0xD8]))
            #expect(upload.jpegData == jpeg)
            #expect(executor.counters.jpegEncodes == 1, "asked twice, encoded once")
        }
    }

    // MARK: Re-review findings

    /// A scroll step in a run whose model takes longer than the 10 s idle stop to answer.
    @Test func aModelWaitLongerThanTenSecondsKeepsTheStreamAndTheObservationForTheWholeRun() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            desk.autoTickStream = true
            desk.delays.modelFirstLineMs = 12_000
            desk.modelReplies = DesktopBench.threeScrollsThenDone
            var postsSeen = 0
            var streamUpAtEachPost: [Bool] = []
            var observationAtEachPost: [Bool] = []
            desk.onPost = { _ in
                postsSeen += 1
                streamUpAtEachPost.append(desk.streamRunning)
                observationAtEachPost.append(DesktopCopilotExecutor.shared.cachedObservation != nil)
            }
            _ = await DesktopCopilotAgent.shared.run("scroll the synthetic note", fromVoice: false)
            #expect(postsSeen == 3)
            #expect(streamUpAtEachPost == [true, true, true], "the stream went idle while the agent waited for the model")
            #expect(observationAtEachPost == [true, true, true], "the observation was dropped during the model wait")
            #expect(desk.idleStops == 0)
            #expect(desk.streamStarts == 1, "it was stopped and started again")
        }
    }

    @Test func finishingTheRunEndsTheSessionSoTheStopClockStarts() async throws {
        try await withDesk { desk, executor in
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            _ = try await executor.execute(steps: [scroll])
            desk.advanceClock(byMs: 30_000)
            desk.tickStream()
            #expect(desk.streamRunning, "the session is still open")
            executor.finishRun()
            #expect(desk.lifecycleNotes.last == .sessionEnd)
            desk.advanceClock(byMs: 9_999)
            desk.tickStream()
            #expect(desk.streamRunning)
            desk.advanceClock(byMs: 1)
            desk.tickStream()
            #expect(!desk.streamRunning)
        }
    }

    @Test func cancellingTheRunEndsTheSessionToo() async throws {
        try await withDesk { desk, executor in
            executor.noteFrameStream(.sessionStart)
            await observe(executor)
            executor.cancel()
            #expect(desk.lifecycleNotes.last == .sessionEnd, "a stopped run must not hold the stream open")
        }
    }

    @Test func aStreamThatRestartsBetweenTheInputAndTheVerdictIsNotAChange() async throws {
        try await withDesk(configure: { $0.reactionDelaysMs = [] }) { desk, executor in
            await observe(executor)
            // The app does nothing, but the stream restarts after the input: its first frame covers the screen.
            desk.onPost = { _ in desk.onPost = nil; desk.restartStream() }
            let output = try await executor.execute(steps: [scroll])
            #expect(output.unverified == true, "a restart's whole-frame first frame read as a decisive change")
        }
    }

    @Test func aCompleteFrameWithNoRectanglesIsNotDecisiveAndThePixelsDecide() async throws {
        try await withDesk(configure: {
            $0.reactionReportsNoRects = true
            $0.frameFillSequence = [40, 40, 40, 40, 40]
        }) { desk, executor in
            await observe(executor)
            let output = try await executor.execute(steps: [scroll])
            #expect(output.unverified == true, "the frame repainted the same pixels and said nothing about where")
        }
    }

    @Test func aCompleteFrameWithNoRectanglesStillCountsWhenThePixelsReallyChanged() async throws {
        try await withDesk(configure: { $0.reactionReportsNoRects = true }) { desk, executor in
            await observe(executor)
            let output = try await executor.execute(steps: [scroll])
            #expect(output.unverified == false)
        }
    }

    @Test func aPressFlashThatRevertsIsNotDone() async throws {
        try await withDesk(configure: {
            $0.frameFillSequence = [40, 90, 40, 40]
            $0.reactionDelaysMs = [10, 60]
        }) { desk, executor in
            await observe(executor)
            let output = try await executor.execute(steps: [scroll])
            #expect(output.unverified == true, "the first repaint touched the screen, but it was back as it was")
        }
    }

    @Test func aPersistentChangeIsDoneOnlyAfterTheQuietWindowAndAPixelCompare() async throws {
        try await withDesk(configure: { $0.reactionDelaysMs = [10, 60] }) { desk, executor in
            await observe(executor)
            // The screen was already changing (a video): no early exit, so the full quiet window is what is measured.
            desk.markScreenNoisy()
            var output: DesktopCopilotExecutor.ExecutionOutput?
            let waited = try await elapsedMs(desk) { output = try await executor.execute(steps: [scroll]) }
            #expect(output?.unverified == false)
            #expect(waited >= 380, "second change at 60 ms, then the 320 ms quiet window: \(waited) ms")
            #expect(executor.counters.actionPathFrameReads == 1, "one frame compared against the baseline")
        }
    }

    @Test func aHoverHighlightFromTheMovingPointerDoesNotFailTheClickTimeRecheck() async throws {
        try await withDesk(configure: {
            $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true
            $0.hoverHighlightRect = DesktopRect(x: 110, y: 60, width: 60, height: 30)
        }) { desk, executor in
            await observe(executor)
            _ = try await executor.execute(steps: [emptyAreaClick])
            #expect(desk.postedEvents.contains { if case .click = $0 { true } else { false } }, "the hover highlight read as a changed target")
        }
    }

    @Test func aChangeThatLandsAfterThePointerArrivedStillRefusesTheClick() async throws {
        try await withDesk(configure: {
            $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true
            $0.hoverHighlightRect = DesktopRect(x: 110, y: 60, width: 60, height: 30)
        }) { desk, executor in
            await observe(executor)
            executor.onParkWindowIfCovering = { _ in
                desk.injectRepaint(dirtyRect: DesktopRect(x: 120, y: 70, width: 100, height: 40))
                return false
            }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [emptyAreaClick])
            }
        }
    }

    @Test func theOneShotFallbackCapturesTheDisplayUnderThePointer() async throws {
        let second = DesktopRect(x: 1_440, y: 0, width: 1_920, height: 1_080)
        try await withDesk(configure: {
            $0.streamUnavailable = true
            $0.displays = [DesktopRect(x: 0, y: 0, width: 1_440, height: 900), second]
        }) { desk, executor in
            desk.placePointer(DesktopPoint(x: 2_000, y: 300))
            let frame = try #require(await executor.capturePrimaryFrame())
            #expect(desk.capturedDisplays == [second], "the primary display was captured while the pointer was on another")
            #expect(frame.displayBounds == second)
        }
    }

    // MARK: Re-review 2

    @Test func aStopWhileTheRunWaitsInTheLocalRouteOpensNoSessionAfterwards() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            let agent = DesktopCopilotAgent.shared
            desk.modelReplies = DesktopBench.threeScrollsThenDone
            // "point to ..." asks Accessibility and finds nothing, so the run goes on to the model after this read.
            // The run tries the local route twice: once before its task exists and once inside it. The stop lands
            // on the second, while the task is waiting there.
            var snapshots = 0
            desk.onAccessibilitySnapshot = {
                snapshots += 1
                if snapshots == 2 { agent.stop() }
            }
            _ = await agent.run("point to the Nonexistent button", fromVoice: false)
            #expect(!desk.lifecycleNotes.contains(.sessionStart), "the dead task opened a session nothing will end")
            #expect(!desk.streamRunning)
        }
    }

    @Test func aChainedStepWithNoObservationComparesAgainstTheFrameAtTheInput() async throws {
        try await withDesk(configure: {
            $0.frameFillSequence = [40, 90, 140, 90, 90]
            $0.reactionDelaysMs = [10]
        }) { desk, executor in
            await observe(executor)
            var posts = 0
            desk.onPost = { _ in
                posts += 1
                // The second scroll flashes and goes back to how it was at the input.
                if posts == 1 { desk.reactionDelaysMs = [10, 60] }
            }
            let output = try await executor.execute(steps: [scroll, scroll])
            #expect(posts == 2)
            #expect(output.unverified == true, "the second step's flash went back, but with no baseline it read as a change")
        }
    }

    @Test func theBaselineAfterThePointerMovesWaitsForAFadingHoverToGoQuiet() async throws {
        try await withDesk(configure: {
            $0.frameWidth = 1280; $0.frameHeight = 720; $0.regionPainting = true
            $0.hoverHighlightRect = DesktopRect(x: 110, y: 60, width: 60, height: 30)
            $0.hoverHighlightDelaysMs = [5, 40, 60]
        }) { desk, executor in
            await observe(executor)
            // The bar parks 35 ms after the baseline, long enough for the rest of the fade to land.
            executor.onParkWindowIfCovering = { _ in true }
            _ = try await executor.execute(steps: [emptyAreaClick])
            #expect(desk.postedEvents.contains { if case .click = $0 { true } else { false } }, "a hover caught mid-fade read as a changed target")
        }
    }

    @Test func aWholeFrameCompareNeverRunsOnTheMainActor() async throws {
        try await withDesk { desk, executor in
            #if DEBUG
            DesktopCopilotExecutor.testingCompareThreads = (0, 0)
            #endif
            await observe(executor)
            _ = try await executor.execute(steps: [scroll])
            #if DEBUG
            let threads = DesktopCopilotExecutor.testingCompareThreads
            #expect(threads.offMain >= 1, "the verification compare never ran")
            #expect(threads.onMain == 0, "two full-resolution frames were copied and walked on the main actor")
            #endif
        }
    }

    @Test func aStalledStreamIsNotTrustedToSayNothingChanged() async throws {
        try await withDesk(configure: { $0.reactionDelaysMs = [10] }) { desk, executor in
            await observe(executor)
            // The stream stops delivering at the input, but is not stopped: the app really repaints.
            desk.onPost = { _ in desk.onPost = nil; desk.streamStalled = true }
            let captures = desk.captureCount
            let output = try await executor.execute(steps: [scroll])
            #expect(output.unverified == false, "silence from a stalled stream read as no change")
            #expect(desk.captureCount == captures + 1, "a stale stream falls back to one capture")
        }
    }
}
}
