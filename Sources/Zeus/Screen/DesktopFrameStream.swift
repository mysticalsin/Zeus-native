import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import VideoToolbox
import ZeusCore

/// One frame from the persistent stream. The pixels stay a `CGImage`: nothing is encoded to JPEG on the action
/// path, and a JPEG is made only when a model needs one.
struct DesktopStreamFrame: @unchecked Sendable {
    let image: CGImage
    let mark: DesktopFrameMark
    /// When the content last changed, on the host's monotonic clock.
    let capturedAtMs: Double
    /// Last time the stream confirmed this image still shows the screen.
    let confirmedAtMs: Double
    /// What changed since the previous frame, in frame pixels.
    let dirtyRects: [DesktopRect]
    /// Where this display sits in Quartz space.
    let displayBounds: DesktopRect
}

/// Thread-safe holder of the newest frame and the recent change history. ScreenCaptureKit writes to it from its
/// own queue; the main actor reads. Only the NEWEST pixel buffer is retained (a pool slot each), and a read
/// materialises an owned copy, so a frame held for seconds never starves the stream.
final class DesktopFrameStore: @unchecked Sendable {
    private struct Waiter {
        let id: UInt64
        let after: DesktopFrameMark
        let continuation: CheckedContinuation<DesktopFrameEvent?, Never>
    }

    private let lock = NSLock()
    private var session = 0
    private var sequence: UInt64 = 0
    private var latestBuffer: CVPixelBuffer?
    private var latestDirtyRects: [DesktopRect] = []
    private var latestCapturedAtMs: Double = 0
    private var confirmedAtMs: Double = 0
    private var displayBounds = DesktopRect(x: 0, y: 0, width: 0, height: 0)
    private var pixelWidth = 0
    private var pixelHeight = 0
    private var history: [DesktopFrameEvent] = []
    private var waiters: [Waiter] = []
    private var nextWaiterID: UInt64 = 0
    private var materialized: (sequence: UInt64, image: CGImage)?
    private static let historyLimit = 128

    #if DEBUG
    /// Test seams, compiled out of release builds. The hook runs where a caller could lose a wake-up; the
    /// counter is how many deadline timers are still sleeping.
    var testingBeforeWaiterRegistration: (@Sendable () -> Void)?
    private let timerLock = NSLock()
    private var activeTimers = 0
    var testingActiveTimers: Int { timerLock.withLock { activeTimers } }
    fileprivate func timerStarted() { timerLock.withLock { activeTimers += 1 } }
    fileprivate func timerEnded() { timerLock.withLock { activeTimers -= 1 } }
    #endif

    var currentMark: DesktopFrameMark {
        lock.withLock { DesktopFrameMark(session: session, sequence: sequence) }
    }

    var hasFrame: Bool { lock.withLock { latestBuffer != nil } }

    /// Starts a new session. The previous frame is dropped, so nothing captured before a stop (a review card
    /// opening, the idle timeout) can be read after it.
    func beginSession(displayBounds: DesktopRect, nowMs: Double) {
        let released: [Waiter] = lock.withLock {
            session += 1
            sequence = 0
            latestBuffer = nil
            materialized = nil
            latestDirtyRects = []
            history = []
            self.displayBounds = displayBounds
            confirmedAtMs = nowMs
            let pending = waiters
            waiters = []
            return pending
        }
        for waiter in released { waiter.continuation.resume(returning: nil) }
    }

    func endSession() {
        let released: [Waiter] = lock.withLock {
            latestBuffer = nil
            materialized = nil
            let pending = waiters
            waiters = []
            return pending
        }
        for waiter in released { waiter.continuation.resume(returning: nil) }
    }

    /// A new image arrived. `dirtyRects` empty means the whole frame (the first frame, or no rectangles given).
    func publish(buffer: CVPixelBuffer, dirtyRects: [DesktopRect], nowMs: Double) {
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rects = dirtyRects.isEmpty
            ? [DesktopRect(x: 0, y: 0, width: Double(width), height: Double(height))]
            : dirtyRects
        let (event, ready): (DesktopFrameEvent, [Waiter]) = lock.withLock {
            sequence += 1
            latestBuffer = buffer
            materialized = nil
            latestDirtyRects = rects
            latestCapturedAtMs = nowMs
            confirmedAtMs = nowMs
            pixelWidth = width
            pixelHeight = height
            let event = DesktopFrameEvent(
                mark: DesktopFrameMark(session: session, sequence: sequence),
                atMs: nowMs, dirtyRects: rects, pixelWidth: width, pixelHeight: height
            )
            history.append(event)
            if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
            let satisfied = waiters.filter { Self.isAfter(event.mark, $0.after) }
            waiters.removeAll { waiter in satisfied.contains { $0.id == waiter.id } }
            return (event, satisfied)
        }
        for waiter in ready { waiter.continuation.resume(returning: event) }
    }

    /// The stream is alive and the screen did not change.
    func confirmUnchanged(nowMs: Double) {
        lock.withLock { confirmedAtMs = nowMs }
    }

    /// The newest frame as an owned image, or `nil` when there is none or it went unconfirmed past `maxAgeMs`.
    func latestFrame(maxAgeMs: Double, nowMs: Double) -> DesktopStreamFrame? {
        let snapshot: (CVPixelBuffer, DesktopFrameMark, [DesktopRect], Double, Double, DesktopRect, CGImage?)? = lock.withLock {
            guard let latestBuffer,
                  DesktopFrameFreshness.isFresh(confirmedAtMs: confirmedAtMs, nowMs: nowMs, maxAgeMs: maxAgeMs) else { return nil }
            let cached = materialized?.sequence == sequence ? materialized?.image : nil
            return (latestBuffer, DesktopFrameMark(session: session, sequence: sequence), latestDirtyRects,
                    latestCapturedAtMs, confirmedAtMs, displayBounds, cached)
        }
        guard let (buffer, mark, rects, capturedAtMs, confirmed, bounds, cached) = snapshot else { return nil }
        let image: CGImage
        if let cached {
            image = cached
        } else {
            guard let owned = Self.ownedImage(from: buffer) else { return nil }
            image = owned
            lock.withLock { if sequence == mark.sequence { materialized = (mark.sequence, owned) } }
        }
        return DesktopStreamFrame(
            image: image, mark: mark, capturedAtMs: capturedAtMs, confirmedAtMs: confirmed,
            dirtyRects: rects, displayBounds: bounds
        )
    }

    /// Everything that changed after `mark`. `nil` when no frame has been delivered in this session.
    func changes(since mark: DesktopFrameMark) -> DesktopFrameChanges? {
        lock.withLock {
            guard sequence > 0 else { return nil }
            let latest = DesktopFrameMark(session: session, sequence: sequence)
            guard mark.session == session else {
                return DesktopFrameChanges(latest: latest, dirtyRects: [], continuous: false, pixelWidth: pixelWidth, pixelHeight: pixelHeight)
            }
            let newer = history.filter { $0.mark.sequence > mark.sequence }
            let oldestKept = history.first?.mark.sequence ?? sequence
            let continuous = mark.sequence + 1 >= oldestKept
            return DesktopFrameChanges(
                latest: latest, dirtyRects: newer.flatMap(\.dirtyRects), continuous: continuous,
                pixelWidth: pixelWidth, pixelHeight: pixelHeight
            )
        }
    }

    /// The next frame after `mark`, or `nil` at `deadlineMs` (or when the stream ends or the task is cancelled).
    /// It always waits for the deadline: it never returns early without an event, so a caller can loop on it.
    func nextEvent(after mark: DesktopFrameMark, deadlineMs: Double, nowMs: @escaping @Sendable () -> Double) async -> DesktopFrameEvent? {
        if let ready = lock.withLock({ history.first { Self.isAfter($0.mark, mark) } }) { return ready }
        #if DEBUG
        testingBeforeWaiterRegistration?()
        #endif
        let waiterID: UInt64 = lock.withLock { nextWaiterID += 1; return nextWaiterID }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<DesktopFrameEvent?, Never>) in
                lock.withLock { waiters.append(Waiter(id: waiterID, after: mark, continuation: continuation)) }
                let wait = max(0, deadlineMs - nowMs())
                #if DEBUG
                timerStarted()
                #endif
                Task.detached { [weak self] in
                    try? await Task.sleep(for: .milliseconds(wait))
                    self?.expireWaiter(waiterID)
                    #if DEBUG
                    self?.timerEnded()
                    #endif
                }
            }
        } onCancel: { [weak self] in
            self?.expireWaiter(waiterID)
        }
    }

    private func expireWaiter(_ id: UInt64) {
        let found: Waiter? = lock.withLock {
            guard let index = waiters.firstIndex(where: { $0.id == id }) else { return nil }
            return waiters.remove(at: index)
        }
        found?.continuation.resume(returning: nil)
    }

    private static func isAfter(_ event: DesktopFrameMark, _ mark: DesktopFrameMark) -> Bool {
        event.session != mark.session || event.sequence > mark.sequence
    }

    /// Copies the pixels out of the pool-owned buffer into an image that owns its bytes.
    private static func ownedImage(from buffer: CVPixelBuffer) -> CGImage? {
        var wrapped: CGImage?
        VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &wrapped)
        guard let wrapped,
              let context = CGContext(
                  data: nil, width: wrapped.width, height: wrapped.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
              ) else { return nil }
        context.draw(wrapped, in: CGRect(x: 0, y: 0, width: wrapped.width, height: wrapped.height))
        return context.makeImage()
    }
}

/// Receives ScreenCaptureKit frames on its own queue and forwards them to the store.
private final class DesktopFrameStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let store: DesktopFrameStore
    private let onStopped: @Sendable () -> Void

    init(store: DesktopFrameStore, onStopped: @escaping @Sendable () -> Void) {
        self.store = store
        self.onStopped = onStopped
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        let nowMs = ProcessInfo.processInfo.systemUptime * 1000.0
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        guard let info = attachments?.first,
              let statusRaw = info[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusRaw) else { return }
        switch status {
        case .complete:
            guard let buffer = sampleBuffer.imageBuffer else { return }
            let dirty = (info[.dirtyRects] as? [Any])?.compactMap { element -> DesktopRect? in
                guard let dictionary = element as? NSDictionary,
                      let rect = CGRect(dictionaryRepresentation: dictionary as CFDictionary) else { return nil }
                return DesktopRect(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
            } ?? []
            store.publish(buffer: buffer, dirtyRects: dirty, nowMs: nowMs)
        case .idle:
            store.confirmUnchanged(nowMs: nowMs)
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("[ZEUS] desktop frame stream stopped: %@", String(describing: error))
        onStopped()
    }
}

/// The persistent single-display stream and its lifecycle. Starts at key-down, wake or session start, runs
/// while a run is active, stops 10 s after it (`DesktopFrameStreamLifecycle`), and stops the instant a review
/// card opens. Covers the display under the pointer and leaves Zeus's own windows out of every frame.
/// Needs Screen Recording permission and never asks for it: without it, it simply does not start.
@MainActor
final class DesktopFrameStream {
    static let shared = DesktopFrameStream()

    private let store = DesktopFrameStore()
    private var lifecycle = DesktopFrameStreamLifecycle()
    private var stream: SCStream?
    private var output: DesktopFrameStreamOutput?
    private var streamedDisplayID: CGDirectDisplayID?
    private var startTask: Task<Bool, Never>?
    private var idleStopTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var lastFailedStartMs: Double = -.infinity
    private(set) var startFailed = false

    /// Wait for the first frame after a start, at most this long.
    private static let firstFrameTimeoutMs: Double = 800
    /// After a failed start, do not retry for this long.
    private static let retryBackoffMs: Double = 2_000

    /// Tests never open a real capture, whatever permission the developer's Mac has granted.
    nonisolated static let isRunningUnderTests = NSClassFromString("XCTestCase") != nil
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private init() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard DesktopCopilotSettings.shared.enabled, !Self.isRunningUnderTests else { return }
                self?.note(.wake)
            }
        }
    }

    /// The push-to-talk key went down. Starts the stream only when Desktop Copilot is on, so a Mac that never
    /// turned it on never opens a capture session.
    static func noteKeyDownIfCopilotEnabled() {
        guard DesktopCopilotSettings.shared.enabled else { return }
        DesktopCopilotExecutor.shared.host.frameStreamNote(.keyDown)
    }

    nonisolated static func nowMs() -> Double { ProcessInfo.processInfo.systemUptime * 1000.0 }

    /// True while frames flow, so a caller can wait on change events instead of sleeping.
    var deliversEvents: Bool { stream != nil && store.hasFrame }
    var currentMark: DesktopFrameMark { store.currentMark }

    func latestFrame(maxAgeMs: Double) -> DesktopStreamFrame? {
        store.latestFrame(maxAgeMs: maxAgeMs, nowMs: Self.nowMs())
    }

    func changes(since mark: DesktopFrameMark) -> DesktopFrameChanges? { store.changes(since: mark) }

    func nextEvent(after mark: DesktopFrameMark, deadlineMs: Double) async -> DesktopFrameEvent? {
        await store.nextEvent(after: mark, deadlineMs: deadlineMs, nowMs: { Self.nowMs() })
    }

    /// Feeds the lifecycle. The stream starts, stays up or stops accordingly.
    func note(_ event: DesktopFrameStreamLifecycle.Event) {
        apply(lifecycle.handle(event, nowMs: Self.nowMs()))
        armIdleStop()
    }

    /// Makes sure a stream is running on the display under the pointer and has delivered a frame. `false` when
    /// it cannot be had (a review is open, no permission, ScreenCaptureKit failed).
    func ensureRunning() async -> Bool {
        note(.sessionStart)
        guard !lifecycle.isReviewOpen else { return false }
        if stream != nil, let wanted = Self.displayIDUnderPointer(), wanted != streamedDisplayID {
            // The pointer moved to another display: follow it. The lifecycle still wants a stream, so start again.
            stopCapture()
            apply(.start)
        }
        if stream == nil, startTask == nil, !startFailedRecently() { apply(.start) }
        if let startTask { _ = await startTask.value }
        guard stream != nil else { return false }
        if store.hasFrame { return true }
        let deadline = Self.nowMs() + Self.firstFrameTimeoutMs
        _ = await store.nextEvent(after: store.currentMark, deadlineMs: deadline, nowMs: { Self.nowMs() })
        return store.hasFrame
    }

    // MARK: - Start and stop

    private func apply(_ command: DesktopFrameStreamLifecycle.Command) {
        switch command {
        case .none: break
        case .stop: stopCapture()
        case .start:
            guard startTask == nil, stream == nil else { return }
            startTask = Task { [weak self] in
                guard let self else { return false }
                let started = await self.startCapture()
                self.startTask = nil
                return started
            }
        }
    }

    private func startFailedRecently() -> Bool {
        startFailed && Self.nowMs() - lastFailedStartMs < Self.retryBackoffMs
    }

    private func startCapture() async -> Bool {
        guard CGPreflightScreenCaptureAccess() else { return fail("Screen Recording is not allowed") }
        guard let screen = Self.screenUnderPointer(), let displayID = screen.displayID,
              let size = ScreenCaptureSizing.pixelSize(
                  displayWidth: Double(screen.frame.width), displayHeight: Double(screen.frame.height),
                  backingScale: Double(screen.backingScaleFactor)
              ) else { return fail("no display under the pointer") }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let overlayIDs = GuidanceOverlayRegistry.shared.windowIDs
        let ownWindowIDs = Set((NSApp?.windows ?? []).map(\.windowNumber)).union(overlayIDs)
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                return fail("display \(displayID) is not shareable")
            }
            let ownApps = content.applications.filter { $0.processID == ownPID }
            let filter: SCContentFilter
            if !ownApps.isEmpty {
                let exceptedIDs = GuidanceCaptureFilter.exceptedContentWindows(candidates: Array(overlayIDs), overlayIDs: overlayIDs)
                let excepted = content.windows.filter { exceptedIDs.contains(Int($0.windowID)) }
                filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: excepted)
            } else {
                let ownWindows = content.windows.filter {
                    $0.owningApplication?.processID == ownPID || ownWindowIDs.contains(Int($0.windowID))
                }
                filter = SCContentFilter(display: display, excludingWindows: ownWindows)
            }
            let configuration = SCStreamConfiguration()
            configuration.width = size.width
            configuration.height = size.height
            configuration.showsCursor = false
            configuration.scalesToFit = true
            configuration.captureResolution = .best
            configuration.colorSpaceName = CGColorSpace.sRGB
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            configuration.queueDepth = 5

            // A lifecycle stop (a review opening) can land while ScreenCaptureKit is still answering.
            guard lifecycle.isRunning else { return false }
            store.beginSession(displayBounds: DesktopCopilotExecutor.quartzBounds(for: screen.frame), nowMs: Self.nowMs())
            let newOutput = DesktopFrameStreamOutput(store: store) { [weak self] in
                Task { @MainActor in self?.streamEnded() }
            }
            let newStream = SCStream(filter: filter, configuration: configuration, delegate: newOutput)
            try newStream.addStreamOutput(newOutput, type: .screen, sampleHandlerQueue: DispatchQueue(label: "com.zeus.desktop-frame-stream", qos: .userInitiated))
            try await newStream.startCapture()
            guard lifecycle.isRunning else {
                try? await newStream.stopCapture()
                store.endSession()
                return false
            }
            stream = newStream
            output = newOutput
            streamedDisplayID = displayID
            startFailed = false
            return true
        } catch {
            return fail(String(describing: error))
        }
    }

    private func fail(_ reason: String) -> Bool {
        NSLog("[ZEUS] desktop frame stream did not start: %@", reason)
        startFailed = true
        lastFailedStartMs = Self.nowMs()
        return false
    }

    private func stopCapture() {
        let stopping = stream
        stream = nil
        output = nil
        streamedDisplayID = nil
        store.endSession()
        if let stopping { Task { try? await stopping.stopCapture() } }
    }

    private func streamEnded() {
        guard stream != nil else { return }
        stream = nil
        output = nil
        streamedDisplayID = nil
        store.endSession()
    }

    private func armIdleStop() {
        idleStopTask?.cancel()
        guard let stopAtMs = lifecycle.stopAtMs else { return }
        let wait = max(0, stopAtMs - Self.nowMs())
        idleStopTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.apply(self.lifecycle.tick(nowMs: Self.nowMs()))
        }
    }

    // MARK: - Displays

    private static func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.screens.first
    }

    private static func displayIDUnderPointer() -> CGDirectDisplayID? { screenUnderPointer()?.displayID }
}
