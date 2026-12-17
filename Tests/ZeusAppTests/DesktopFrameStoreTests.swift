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
        store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs())
        for _ in 0..<frames {
            store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs())
        }
        return store
    }

    // MARK: A stopped stream proves nothing (the click-time recheck must never pass on one)

    @Test func afterTheSessionEndsNoFrameIsServedAndNoChangeIsReported() async {
        let store = liveStore(frames: 3)
        let observed = store.currentMark
        #expect(store.changes(since: observed) != nil, "a live stream reports what changed")
        store.endSession()
        #expect(await store.latestFrame(maxAgeMs: 250, nowMs: DesktopFrameStream.nowMs()) == nil)
        #expect(store.changes(since: observed) == nil, "a dead stream must not say nothing changed")
        #expect(!store.hasFrame)
    }

    @Test func endingTheSessionStartsANewOneSoAnOldMarkCanNeverMatch() {
        let store = liveStore(frames: 2)
        let observed = store.currentMark
        store.endSession()
        #expect(store.currentMark.session != observed.session)
        #expect(store.currentMark.sequence == 0, "the frame count starts over")
        store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs())
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs())
        let changes = store.changes(since: observed)
        #expect(changes?.continuous == false, "nothing can be inferred across a restart")
    }

    @Test func historyDoesNotSurviveASessionEnd() async {
        let store = liveStore(frames: 3)
        store.endSession()
        let next = await store.nextEvent(after: DesktopFrameMark(session: 0, sequence: 0), deadlineMs: DesktopFrameStream.nowMs() + 30, nowMs: { DesktopFrameStream.nowMs() })
        #expect(next == nil, "an event from before the stop must not be replayed")
    }

    @Test func aFrameThatWentUnconfirmedPastTheLimitReportsNoChanges() async {
        let store = DesktopFrameStore()
        store.beginSession(displayBounds: bounds, nowMs: DesktopFrameStream.nowMs() - 2_000)
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs() - 1_000)
        #expect(store.changes(since: store.currentMark) == nil, "unconfirmed for a second: the stream may be dead")
        #expect(await store.latestFrame(maxAgeMs: 250, nowMs: DesktopFrameStream.nowMs()) == nil)
        store.confirmUnchanged(nowMs: DesktopFrameStream.nowMs())
        #expect(store.changes(since: store.currentMark) != nil, "an idle tick proves it is alive again")
    }

    // MARK: Frames

    @MainActor
    @Test func aReadFrameIsAnOwnedCopyWithTheDeliveredPixels() async throws {
        let store = DesktopFrameStore()
        // One fixed instant: the first copy can be slow on a busy machine, and the frame must not age meanwhile.
        let now = DesktopFrameStream.nowMs()
        store.beginSession(displayBounds: bounds, nowMs: now)
        store.publish(buffer: buffer(width: 48, height: 24, gray: 200), dirtyRects: [], nowMs: now)
        let frame = try #require(await store.latestFrame(maxAgeMs: 250, nowMs: now))
        #expect(frame.image.width == 48 && frame.image.height == 24)
        #expect(frame.dirtyRects == [DesktopRect(x: 0, y: 0, width: 48, height: 24)], "no rectangles means the whole frame")
        let plane = try #require(DesktopCopilotExecutor.pixelPlane(of: frame.image, crop: nil))
        #expect(plane.rgba[0] == 200)
        let again = try #require(await store.latestFrame(maxAgeMs: 250, nowMs: now))
        #expect(again.image === frame.image, "the same frame is copied once")
    }

    @Test func changesCarryTheDirtyRectanglesAfterAMark() throws {
        let store = liveStore()
        let observed = store.currentMark
        let patch = DesktopRect(x: 4, y: 4, width: 8, height: 8)
        store.publish(buffer: buffer(), dirtyRects: [patch], nowMs: DesktopFrameStream.nowMs())
        let changes = try #require(store.changes(since: observed))
        #expect(changes.dirtyRects == [patch])
        #expect(changes.continuous)
        #expect(changes.latest.sequence == observed.sequence + 1)
    }

    // MARK: Waiting for the next frame

    @Test func aFramePublishedWhileTheWaiterIsBeingSetUpIsNotMissed() async throws {
        let store = liveStore()
        let mark = store.currentMark
        // The producer delivers a frame at the worst moment: after the caller looked at the history and before
        // it would have started to wait. The wait must see it, not sleep until the deadline.
        store.testingBeforeWaiterRegistration = { [store] in
            store.publish(buffer: DesktopFrameStoreTests.sharedBuffer, dirtyRects: [], nowMs: DesktopFrameStream.nowMs())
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
        store.publish(buffer: buffer(), dirtyRects: [], nowMs: DesktopFrameStream.nowMs())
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
