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
    /// The deadline timer of each registered waiter. A timer is cancelled the moment its waiter is answered.
    private var timers: [UInt64: Task<Void, Never>] = [:]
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

    /// True while frames flow: a frame is held and the stream confirmed it recently.
    func isDelivering(nowMs: Double) -> Bool { hasFrame }

    /// Starts a new session. The previous frame is dropped, so nothing captured before a stop (a review card
    /// opening, the idle timeout) can be read after it.
    @discardableResult
    func beginSession(displayBounds: DesktopRect, nowMs: Double) -> Int {
        reset(displayBounds: displayBounds, nowMs: nowMs)
        return lock.withLock { session }
    }

    /// The stream is gone. A dead stream proves nothing: the session moves on, so no mark taken before can match
    /// again, and the frame, its sequence and the change history are dropped with it.
    func endSession() {
        reset(displayBounds: nil, nowMs: 0)
    }

    private func reset(displayBounds: DesktopRect?, nowMs: Double) {
        let (released, stopped): ([Waiter], [Task<Void, Never>]) = lock.withLock {
            session += 1
            sequence = 0
            latestBuffer = nil
            materialized = nil
            latestDirtyRects = []
            history = []
            if let displayBounds { self.displayBounds = displayBounds }
            confirmedAtMs = nowMs
            let pending = waiters
            let pendingTimers = pending.compactMap { timers.removeValue(forKey: $0.id) }
            waiters = []
            return (pending, pendingTimers)
        }
        stopped.forEach { $0.cancel() }
        for waiter in released { waiter.continuation.resume(returning: nil) }
    }

    /// A new image arrived. `dirtyRects` empty means the whole frame (the first frame, or no rectangles given).
    func publish(buffer: CVPixelBuffer, dirtyRects: [DesktopRect], nowMs: Double, session producedBy: Int) {
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rects = dirtyRects.isEmpty
            ? [DesktopRect(x: 0, y: 0, width: Double(width), height: Double(height))]
            : dirtyRects
        let (event, ready, stopped): (DesktopFrameEvent, [Waiter], [Task<Void, Never>]) = lock.withLock {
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
            return (event, satisfied, satisfied.compactMap { timers.removeValue(forKey: $0.id) })
        }
        stopped.forEach { $0.cancel() }
        for waiter in ready { waiter.continuation.resume(returning: event) }
    }

    /// The stream is alive and the screen did not change.
    func confirmUnchanged(nowMs: Double, session producedBy: Int) {
        lock.withLock { confirmedAtMs = nowMs }
    }

    /// The newest frame as an owned image, or `nil` when there is none or it went unconfirmed past `maxAgeMs`.
    /// The pixel copy runs off the calling actor: the main actor only waits for it.
    func latestFrame(maxAgeMs: Double, nowMs: Double) async -> DesktopStreamFrame? {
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
            let source = UncheckedBuffer(buffer)
            guard let owned = await Task.detached(priority: .userInitiated, operation: { Self.ownedImage(from: source.buffer) }).value else { return nil }
            image = owned
            lock.withLock { if session == mark.session, sequence == mark.sequence { materialized = (mark.sequence, owned) } }
        }
        // The stream may have ended while the copy ran: a frame from a dead session is never served.
        guard lock.withLock({ session == mark.session && latestBuffer != nil }) else { return nil }
        return DesktopStreamFrame(
            image: image, mark: mark, capturedAtMs: capturedAtMs, confirmedAtMs: confirmed,
            dirtyRects: rects, displayBounds: bounds
        )
    }

    /// A pixel buffer handed to a background copy. The store never writes to a buffer it holds.
    private struct UncheckedBuffer: @unchecked Sendable {
        let buffer: CVPixelBuffer
        init(_ buffer: CVPixelBuffer) { self.buffer = buffer }
    }

    /// Everything that changed after `mark`. `nil` unless a frame is live in this session and the stream confirmed
    /// it within the freshness limit: a stopped or silent stream must never read as "nothing changed".
    func changes(since mark: DesktopFrameMark, nowMs: Double = DesktopFrameStream.nowMs()) -> DesktopFrameChanges? {
        lock.withLock {
            guard sequence > 0, latestBuffer != nil,
                  DesktopFrameFreshness.isFresh(confirmedAtMs: confirmedAtMs, nowMs: nowMs) else { return nil }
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
    /// Looking at the history and registering the waiter happen in one lock section, so a frame cannot slip in
    /// between and be missed.
    func nextEvent(after mark: DesktopFrameMark, deadlineMs: Double, nowMs: @escaping @Sendable () -> Double) async -> DesktopFrameEvent? {
        #if DEBUG
        testingBeforeWaiterRegistration?()
        #endif
        let waiterID: UInt64 = lock.withLock { nextWaiterID += 1; return nextWaiterID }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<DesktopFrameEvent?, Never>) in
                let ready: DesktopFrameEvent?? = lock.withLock {
                    if let event = history.first(where: { Self.isAfter($0.mark, mark) }) { return .some(event) }
                    // Cancelled before it could register: the cancellation handler already ran and found nothing.
                    if Task.isCancelled { return .some(nil) }
                    waiters.append(Waiter(id: waiterID, after: mark, continuation: continuation))
                    return nil
                }
                if let ready {
                    continuation.resume(returning: ready)
                    return
                }
                startTimer(for: waiterID, waitMs: max(0, deadlineMs - nowMs()))
            }
        } onCancel: { [weak self] in
            self?.expireWaiter(waiterID)
        }
    }

    private func startTimer(for id: UInt64, waitMs: Double) {
        #if DEBUG
        timerStarted()
        #endif
        let timer = Task.detached { [weak self] in
            #if DEBUG
            defer { self?.timerEnded() }
            #endif
            try? await Task.sleep(for: .milliseconds(waitMs))
            guard !Task.isCancelled else { return }
            self?.expireWaiter(id)
        }
        let alreadyAnswered: Bool = lock.withLock {
            guard waiters.contains(where: { $0.id == id }) else { return true }
            timers[id] = timer
            return false
        }
        if alreadyAnswered { timer.cancel() }
    }

    private func expireWaiter(_ id: UInt64) {
        let (found, timer): (Waiter?, Task<Void, Never>?) = lock.withLock {
            guard let index = waiters.firstIndex(where: { $0.id == id }) else { return (nil, nil) }
            return (waiters.remove(at: index), timers.removeValue(forKey: id))
        }
        timer?.cancel()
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
            store.publish(buffer: buffer, dirtyRects: dirty, nowMs: nowMs, session: 0)
        case .idle:
            store.confirmUnchanged(nowMs: nowMs, session: 0)
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("[ZEUS] desktop frame stream stopped: %@", String(describing: error))
        onStopped()
    }
}

/// The persistent single-display stream and its lifecycle. Starts only when the agent routes a desktop run (a
/// key press or a wake never starts it), runs while a run is active, stops 10 s after it
/// (`DesktopFrameStreamLifecycle`), and stops the instant a review card opens. Covers the display under the
/// pointer and leaves Zeus's own windows out of every frame. Needs Desktop Copilot switched on and Screen
/// Recording permission, never asks for the permission, and does not start if Zeus's own windows could not be
/// left out (`DesktopFrameStreamStartRule`).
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
    private var lastFailedStartMs: Double = -.infinity
    private(set) var startFailed = false
    /// Called when the idle timeout stops the stream: what was seen before it must not outlive it.
    var onIdleStop: (@MainActor () -> Void)?

    /// Wait for the first frame after a start, at most this long.
    private static let firstFrameTimeoutMs: Double = 800
    /// After a failed start, do not retry for this long.
    private static let retryBackoffMs: Double = 2_000

    /// Tests never open a real capture, whatever permission the developer's Mac has granted.
    nonisolated static let isRunningUnderTests = NSClassFromString("XCTestCase") != nil
        || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private init() {}

    nonisolated static func nowMs() -> Double { ProcessInfo.processInfo.systemUptime * 1000.0 }

    /// True while frames flow, so a caller can wait on change events instead of sleeping.
    var deliversEvents: Bool { stream != nil && store.hasFrame }
    var currentMark: DesktopFrameMark { store.currentMark }

    func latestFrame(maxAgeMs: Double) async -> DesktopStreamFrame? {
        await store.latestFrame(maxAgeMs: maxAgeMs, nowMs: Self.nowMs())
    }

    func nextEvent(after mark: DesktopFrameMark, deadlineMs: Double) async -> DesktopFrameEvent? {
        await store.nextEvent(after: mark, deadlineMs: deadlineMs, nowMs: { Self.nowMs() })
    }

    /// Feeds the lifecycle. The stream starts, stays up or stops accordingly.
    func note(_ event: DesktopFrameStreamLifecycle.Event) {
        apply(lifecycle.handle(event, nowMs: Self.nowMs()))
        armIdleStop()
    }

    /// Makes sure a stream is running on the display under the pointer and has delivered a frame. `false` when
    /// it cannot be had: nothing routed a run that wants it, a review is open, no permission, or ScreenCaptureKit
    /// failed. It never starts a stream nothing asked for.
    func ensureRunning() async -> Bool {
        note(.frameNeeded)
        guard lifecycle.isRunning else { return false }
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
        let ownPID = ProcessInfo.processInfo.processIdentifier
        func refusal(shareable: [Int32]?) -> DesktopFrameStreamStartRule.Refusal? {
            DesktopFrameStreamStartRule.refusal(
                copilotEnabled: DesktopCopilotSettings.shared.enabled,
                hasScreenPermission: CGPreflightScreenCaptureAccess(),
                ownProcessID: ownPID,
                shareableProcessIDs: shareable
            )
        }
        if let refused = refusal(shareable: nil) { return fail("not started: \(refused)") }
        guard let screen = Self.screenUnderPointer(), let displayID = screen.displayID,
              let size = ScreenCaptureSizing.pixelSize(
                  displayWidth: Double(screen.frame.width), displayHeight: Double(screen.frame.height),
                  backingScale: Double(screen.backingScaleFactor)
              ) else { return fail("no display under the pointer") }
        let overlayIDs = GuidanceOverlayRegistry.shared.windowIDs
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                return fail("display \(displayID) is not shareable")
            }
            // Zeus's windows must stay out of every frame. Without Zeus among the shareable applications they could
            // not be left out, so no stream starts and the one-shot capture is used instead.
            if let refused = refusal(shareable: content.applications.map { $0.processID }) { return fail("not started: \(refused)") }
            let ownApps = content.applications.filter { $0.processID == ownPID }
            let exceptedIDs = GuidanceCaptureFilter.exceptedContentWindows(candidates: Array(overlayIDs), overlayIDs: overlayIDs)
            let excepted = content.windows.filter { exceptedIDs.contains(Int($0.windowID)) }
            let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: excepted)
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

    /// ScreenCaptureKit ended the stream by itself. It is not running any more, and a later read may start it again.
    private func streamEnded() {
        guard stream != nil else { return }
        stream = nil
        output = nil
        streamedDisplayID = nil
        store.endSession()
        note(.systemStopped)
    }

    private func armIdleStop() {
        idleStopTask?.cancel()
        guard let stopAtMs = lifecycle.stopAtMs else { return }
        let wait = max(0, stopAtMs - Self.nowMs())
        idleStopTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(wait))
            guard !Task.isCancelled, let self else { return }
            let command = self.lifecycle.tick(nowMs: Self.nowMs())
            self.apply(command)
            if command == .stop { self.onIdleStop?() }
        }
    }

    // MARK: - Displays

    private static func screenUnderPointer() -> NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.screens.first
    }

    private static func displayIDUnderPointer() -> CGDirectDisplayID? { screenUnderPointer()?.displayID }
}
