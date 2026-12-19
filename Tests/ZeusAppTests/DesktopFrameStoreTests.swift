import CoreGraphics
import CoreVideo
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// The frame store behind the persistent stream, driven with synthetic pixel buffers. No capture, no display and
/// no permission: ScreenCaptureKit is only the producer, and these tests play the producer.
@Suite("Desktop frame store", .serialized)
struct DesktopFrameStoreTests {
    private let bounds = DesktopRect(x: 0, y: 0, width: 1440, height: 900)

    /// A BGRA buffer filled with one gray level.
    private func buffer(width: Int = 64, height: Int = 36, gray: UInt8 = 40) -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &made)
        let pixels = made!
        CVPixelBufferLockBaseAddress(pixels, [])
        let base = CVPixelBufferGetBaseAddress(pixels)!.assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(pixels)
        for row in 0..<height {
            for column in 0..<width {
                let offset = row * rowBytes + column * 4
                base[offset] = gray; base[offset + 1] = gray; base[offset + 2] = gray; base[offset + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        return pixels
    }

    private func liveStore(frames: Int = 1) -> DesktopFrameStore {
        let store = DesktopFrameStore()
        let session = store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs())
        for _ in 0..<frames {
            store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: session)
        }
        return store
    }

    // MARK: A stopped stream proves nothing (the click-time recheck must never pass on one)

    @Test func afterTheSessionEndsNoFrameIsServedAndNoChangeIsReported() async {
        let store = liveStore(frames: 3)
        #expect(store.hasFrame, "a live stream holds a frame")
        store.endSession()
        #expect(await store.latestFrame(maxAgeMs: 250, nowMs: DesktopFrameStream.nowMs()) == nil)
        #expect(!store.hasFrame)
        #expect(store.currentMark.sequence == 0, "a dead stream keeps no frame count to compare against")
    }

    @Test func endingTheSessionStartsANewOneSoAnOldMarkCanNeverMatch() {
        let store = liveStore(frames: 2)
        let observed = store.currentMark
        store.endSession()
        #expect(store.currentMark.session != observed.session)
        #expect(store.currentMark.sequence == 0, "the frame count starts over")
        let next = store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs())
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: next)
        #expect(store.currentMark.session != observed.session, "nothing can be inferred across a restart")
    }

    @Test func historyDoesNotSurviveASessionEnd() async {
        let store = liveStore(frames: 3)
        store.endSession()
        let next = await store.nextEvent(after: DesktopFrameMark(session: 0, sequence: 0), deadlineMs: DesktopFrameStream.nowMs() + 30, nowMs: { DesktopFrameStream.nowMs() })
        #expect(next == nil, "an event from before the stop must not be replayed")
    }

    @Test func aFrameThatWentUnconfirmedPastTheLimitIsNotServedAndIsNotDelivering() async {
        let store = DesktopFrameStore()
        let session = store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs() - 2_000)
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs() - 1_000, session: session)
        #expect(!store.isDelivering(nowMs: DesktopFrameStream.nowMs()), "unconfirmed for a second: stalled, so silence proves nothing")
        #expect(await store.latestFrame(maxAgeMs: 250, nowMs: DesktopFrameStream.nowMs()) == nil)
        store.confirmUnchanged(nowMs: DesktopFrameStream.nowMs(), session: session)
        #expect(store.isDelivering(nowMs: DesktopFrameStream.nowMs()), "an idle tick proves it is alive again")
    }

    // MARK: A stream that is still stopping must not feed the store (re-review 2)

    @Test func aLateFrameFromAStoppedStreamIsDroppedAndNotRetained() async {
        let store = DesktopFrameStore()
        let session = store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs())
        store.endSession()
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: session)
        #expect(!store.hasFrame, "a frame that arrived after the stop was kept")
        #expect(store.currentMark.sequence == 0)
        #expect(await store.latestFrame(maxAgeMs: 250, nowMs: DesktopFrameStream.nowMs()) == nil)
    }

    // MARK: A review restart keeps where the screen was changing (rectangles only)

    /// A restarted stream whose first frame arrives `startUpMs` after the session began.
    @discardableResult
    private func openSession(
        _ store: DesktopFrameStore, at nowMs: Double, startUpMs: Double = 0,
        displayBounds: DesktopRect? = nil, displayKey: String = ""
    ) -> Int {
        let session = store.beginSession(displayBounds: displayBounds ?? bounds, nowMs: nowMs, displayKey: displayKey)
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: nowMs + startUpMs, session: session)
        return session
    }

    private let video = DesktopRect(x: 10, y: 5, width: 30, height: 20)

    /// A stream that ran for `ranMs` and showed a video, then stopped at `stoppedAtMs`.
    private func storeThatSawAVideo(startedAtMs: Double, stoppedAtMs: Double) -> DesktopFrameStore {
        let store = DesktopFrameStore()
        let session = store.beginSession(displayBounds: bounds, nowMs: startedAtMs)
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: startedAtMs, session: session)
        store.publish(buffer: buffer(gray: 90), dirtyRects: [video], nowMs: stoppedAtMs - 100, session: session)
        store.endSession(nowMs: stoppedAtMs)
        return store
    }

    @Test func aRestartOnTheSameDisplayKeepsTheRectanglesAndTheWatchedTime() {
        let store = storeThatSawAVideo(startedAtMs: 1_000, stoppedAtMs: 3_000)
        openSession(store, at: 9_000)
        #expect(store.carriedNoiseRects(beforeMs: 9_100) == [video], "a review card closed and the video it covered was forgotten")
        #expect(store.observedMs(atMs: 9_100) == DesktopStreamObserved(totalMs: 2_100, sessionMs: 100), "2 s watched before the stop and 100 ms after it")
        #expect(store.recentDirtyRects(beforeMs: 10_000, withinMs: 1_500).isEmpty, "no frame of the old session is served")
    }

    @Test func aShortStreamBeforeALongReviewHasWatchedOnlyItsOwnTime() {
        // Re-review 4: route, 100 ms of stream, 2 s of review card, click: the blind 2 s are not observation.
        let store = storeThatSawAVideo(startedAtMs: 1_000, stoppedAtMs: 1_100)
        openSession(store, at: 3_100)
        let observed = store.observedMs(atMs: 3_125)
        #expect(observed == DesktopStreamObserved(totalMs: 125, sessionMs: 25), "observed \(String(describing: observed)); the review time counted as watched")
        #expect(DesktopEarlySettle.historyCoversNoise(observed) == false)
    }

    @Test func repeatedRestartsWithSlowStartUpDoNotPassTheFloorOnFewFrames() {
        // Confirm finding 1: the watched segment opens at the first frame, not when ScreenCaptureKit is asked to
        // start. Five restarts, each 400 ms of start-up and 50 ms of frames, have watched 250 ms, not 2.2 s.
        let store = DesktopFrameStore()
        for index in 0..<5 {
            let start = 1_000 + Double(index) * 3_000
            let session = openSession(store, at: start, startUpMs: 400)
            store.publish(buffer: buffer(gray: 90), dirtyRects: [video], nowMs: start + 440, session: session)
            store.endSession(nowMs: start + 450)
        }
        let start = 1_000 + 5 * 3_000.0
        openSession(store, at: start, startUpMs: 400)
        let observed = store.observedMs(atMs: start + 420)
        #expect(observed == DesktopStreamObserved(totalMs: 270, sessionMs: 20), "\(String(describing: observed))")
        #expect(DesktopEarlySettle.historyCoversNoise(observed) == false)
    }

    @Test func theRunningSessionsOwnWatchedTimeIsReportedApartFromTheCarriedTime() {
        // Confirm finding 2.
        let store = storeThatSawAVideo(startedAtMs: 1_000, stoppedAtMs: 3_000)
        openSession(store, at: 9_000)
        #expect(store.observedMs(atMs: 9_050)?.sessionMs == 50)
        #expect(store.observedMs(atMs: 9_050)?.totalMs == 2_050)
    }

    @Test func aRestartOnAnotherDisplayOrMuchLaterStartsTheHistoryOver() {
        let moved = storeThatSawAVideo(startedAtMs: 1_000, stoppedAtMs: 3_000)
        openSession(moved, at: 9_000, displayBounds: DesktopRect(x: 1440, y: 0, width: 1920, height: 1080))
        #expect(moved.carriedNoiseRects(beforeMs: 9_100).isEmpty, "rectangles of another display mean nothing here")
        #expect(moved.observedMs(atMs: 9_000) == DesktopStreamObserved(totalMs: 0, sessionMs: 0))
        let late = storeThatSawAVideo(startedAtMs: 1_000, stoppedAtMs: 3_000)
        openSession(late, at: 3_000 + 61_000)
        #expect(late.carriedNoiseRects(beforeMs: 64_100).isEmpty)
        #expect(late.observedMs(atMs: 64_000) == DesktopStreamObserved(totalMs: 0, sessionMs: 0))
    }

    @Test func aChangedScaleOrDisplayOnTheSameBoundsIsNotTheSameStream() {
        // Re-review 4: the same bounds with another display id or pixel size (a Space switch, a scale change).
        let store = DesktopFrameStore()
        let first = store.beginSession(displayBounds: bounds, nowMs: 1_000, displayKey: "1-2880x1800")
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: 1_005, session: first)
        store.publish(buffer: buffer(gray: 90), dirtyRects: [video], nowMs: 2_900, session: first)
        store.endSession(nowMs: 3_000)
        openSession(store, at: 5_000, displayKey: "1-1440x900")
        #expect(store.carriedNoiseRects(beforeMs: 5_100).isEmpty, "rectangles in 2880 x 1800 pixels mean nothing at 1440 x 900")
        #expect(store.observedMs(atMs: 5_000) == DesktopStreamObserved(totalMs: 0, sessionMs: 0))
    }

    @Test func carriedRectanglesAreReplacedNotAccumulatedAndExpireWithTheNoiseWindow() {
        // Re-review 4.
        let other = DesktopRect(x: 40, y: 20, width: 10, height: 10)
        let store = DesktopFrameStore()
        var session = store.beginSession(displayBounds: bounds, nowMs: 1_000)
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: 1_005, session: session)
        store.publish(buffer: buffer(gray: 90), dirtyRects: [video], nowMs: 1_900, session: session)
        store.endSession(nowMs: 2_000)
        session = store.beginSession(displayBounds: bounds, nowMs: 4_000)
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: 4_005, session: session)
        store.publish(buffer: buffer(gray: 90), dirtyRects: [other], nowMs: 4_900, session: session)
        store.endSession(nowMs: 5_000)
        openSession(store, at: 7_000)
        #expect(store.carriedNoiseRects(beforeMs: 7_100) == [other], "an older stop's rectangles piled up")
        #expect(store.carriedNoiseRects(beforeMs: 7_000 + DesktopEarlySettle.noisyWindowMs + 1).isEmpty, "the new session's own history covers the window by now")
    }

    @Test func aLateFrameFromTheOldSessionIsNeverTheNewSessionsFirstFrame() {
        let store = DesktopFrameStore()
        let oldSession = store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs())
        store.endSession()
        let secondDisplay = DesktopRect(x: 1440, y: 0, width: 1920, height: 1080)
        let newSession = store.beginSession(displayBounds: secondDisplay, nowMs: DesktopFrameStream.nowMs())
        store.publish(buffer: buffer(gray: 10), dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: oldSession)
        #expect(!store.hasFrame, "the old display's frame became the new session's frame")
        store.publish(buffer: buffer(gray: 200), dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: newSession)
        #expect(store.currentMark == DesktopFrameMark(session: newSession, sequence: 1), "the new session's own frame is its first")
    }

    @Test func aLateIdleTickFromAStoppedStreamDoesNotConfirmTheNewSessionsFrame() async {
        let store = DesktopFrameStore()
        let oldSession = store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs() - 3_000)
        let newSession = store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs() - 2_000)
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs() - 1_000, session: newSession)
        store.confirmUnchanged(nowMs: DesktopFrameStream.nowMs(), session: oldSession)
        #expect(!store.isDelivering(nowMs: DesktopFrameStream.nowMs()), "an old stream vouched for the new one")
    }

    // MARK: Dirty rectangles (re-review 4)

    @Test func onlyTheFirstFrameOfASessionIsWholeFrame() async throws {
        let store = DesktopFrameStore()
        let session = store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs())
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: session)
        let first = try #require(await store.nextEvent(after: DesktopFrameMark(session: session, sequence: 0), deadlineMs: DesktopFrameStream.nowMs() + 50, nowMs: { DesktopFrameStream.nowMs() }))
        #expect(first.dirtyRects == [DesktopRect(x: 0, y: 0, width: 64, height: 36)])
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: session)
        let second = try #require(await store.nextEvent(after: first.mark, deadlineMs: DesktopFrameStream.nowMs() + 50, nowMs: { DesktopFrameStream.nowMs() }))
        #expect(second.dirtyRects.isEmpty, "a later complete frame with no rectangles is unknown, not the whole frame")
    }

    // MARK: Frames

    @MainActor
    @Test func aReadFrameIsAnOwnedCopyWithTheDeliveredPixels() async throws {
        let store = DesktopFrameStore()
        // One fixed instant: the first copy can be slow on a busy machine, and the frame must not age meanwhile.
        let now = DesktopFrameStream.nowMs()
        let session = store.beginSession(displayBounds: bounds, nowMs: now)
        store.publish(buffer: buffer(width: 48, height: 24, gray: 200), dirtyRects: [], nowMs: now, session: session)
        let frame = try #require(await store.latestFrame(maxAgeMs: 250, nowMs: now))
        #expect(frame.image.width == 48 && frame.image.height == 24)
        #expect(frame.dirtyRects == [DesktopRect(x: 0, y: 0, width: 48, height: 24)], "no rectangles means the whole frame")
        let plane = try #require(DesktopCopilotExecutor.pixelPlane(of: frame.image, crop: nil))
        #expect(plane.rgba[0] == 200)
        let again = try #require(await store.latestFrame(maxAgeMs: 250, nowMs: now))
        #expect(again.image === frame.image, "the same frame is copied once")
    }

    // MARK: Waiting for the next frame

    @Test func aFramePublishedWhileTheWaiterIsBeingSetUpIsNotMissed() async throws {
        let store = liveStore()
        let mark = store.currentMark
        // The producer delivers a frame at the worst moment: after the caller looked at the history and before
        // it would have started to wait. The wait must see it, not sleep until the deadline.
        store.testingBeforeWaiterRegistration = { [store] in
            store.publish(buffer: DesktopFrameStoreTests.sharedBuffer, dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: mark.session)
            store.testingBeforeWaiterRegistration = nil
        }
        let started = DesktopFrameStream.nowMs()
        let event = await store.nextEvent(after: mark, deadlineMs: started + 3_000, nowMs: { DesktopFrameStream.nowMs() })
        #expect(event != nil, "the frame that landed during setup was lost")
        #expect(DesktopFrameStream.nowMs() - started < 1_000, "it slept to the deadline instead")
    }

    @Test func aWaitThatIsAnsweredLeavesNoTimerSleeping() async throws {
        let store = liveStore()
        let mark = store.currentMark
        async let waiting = store.nextEvent(after: mark, deadlineMs: DesktopFrameStream.nowMs() + 5_000, nowMs: { DesktopFrameStream.nowMs() })
        try await Task.sleep(for: .milliseconds(40))
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs(), session: mark.session)
        #expect(await waiting != nil)
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.testingActiveTimers == 0, "the answered wait left its deadline timer running")
    }

    @Test func aCancelledWaitReturnsAtOnceAndLeavesNoTimerSleeping() async throws {
        let store = liveStore()
        let mark = store.currentMark
        let task = Task { await store.nextEvent(after: mark, deadlineMs: DesktopFrameStream.nowMs() + 5_000, nowMs: { DesktopFrameStream.nowMs() }) }
        try await Task.sleep(for: .milliseconds(40))
        task.cancel()
        let started = DesktopFrameStream.nowMs()
        #expect(await task.value == nil)
        #expect(DesktopFrameStream.nowMs() - started < 500)
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.testingActiveTimers == 0)
    }

    @Test func endingTheSessionReleasesAWaiterWithNothing() async throws {
        let store = liveStore()
        let mark = store.currentMark
        async let waiting = store.nextEvent(after: mark, deadlineMs: DesktopFrameStream.nowMs() + 5_000, nowMs: { DesktopFrameStream.nowMs() })
        try await Task.sleep(for: .milliseconds(40))
        store.endSession()
        #expect(await waiting == nil)
    }

    @Test func aWaitReturnsAnEventAlreadyInTheHistoryAtOnce() async {
        let store = liveStore(frames: 2)
        let event = await store.nextEvent(after: DesktopFrameMark(session: store.currentMark.session, sequence: 1), deadlineMs: DesktopFrameStream.nowMs() + 5_000, nowMs: { DesktopFrameStream.nowMs() })
        #expect(event?.mark.sequence == 2)
    }

    /// A buffer the seam can publish without capturing `self`.
    nonisolated(unsafe) private static let sharedBuffer: CVPixelBuffer = {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 64, 36, kCVPixelFormatType_32BGRA, nil, &made)
        return made!
    }()
}
