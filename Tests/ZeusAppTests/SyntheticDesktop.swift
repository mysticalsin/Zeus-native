import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZeusCore
@testable import Zeus

/// A fake note app behind the `DesktopHost` seam. The real `DesktopCopilotExecutor` and `DesktopCopilotAgent`
/// run against it with no display, no Accessibility, no posted events and no real waiting. Test support only.
///
/// - Frames: a scripted sequence of synthetic images. The note app "reacts" (moves to the next frame) when an
///   input is posted or an AXPress lands. Every capture really encodes a small JPEG, so encodes are counted.
/// - AX tree: scripted controls, a menu bar (titles, paths, shortcuts, enabled state), a notification source
///   and an Apple Event sink, so later affordance and world-model lanes can be benchmarked on it.
/// - Input: a recording poster. Nothing is ever sent to the system.
/// - Clock: a fake clock. `sleep` advances it and returns at once. Every delay below is SIMULATED.
/// - Transcript and model: a scripted transcript and a scripted streaming model with simulated delays.
@MainActor
final class SyntheticDesktop: DesktopHost {
    /// Delays the fake clock charges. They are simulated, not measured, and the bench labels them so.
    struct SimulatedDelays: Codable, Equatable {
        var transcriptMs = 120
        var captureMs = 17
        var accessibilitySnapshotMs = 40
        var modelFirstLineMs = 300
        var modelRestOfReplyMs = 150
    }

    struct MenuItem: Equatable {
        var title: String
        var path: [String]
        var shortcut: String?
        var enabled: Bool
    }

    enum AXNotification: Equatable {
        case focusedElementChanged(String)
        case valueChanged(String)
        case windowCreated(String)
        case menuOpened(String)
    }

    struct AppleEvent: Equatable {
        var bundleID: String
        var eventClass: String
        var eventID: String
        var parameters: [String: String]
    }

    // MARK: Clock
    private(set) var clockMs: Double = 1_000_000
    private(set) var sleepRequestsMs: [Int] = []
    var fixedSleepMs: Int { sleepRequestsMs.reduce(0, +) }
    var delays = SimulatedDelays()

    // MARK: Frames
    /// One gray level per frame. The image is 640 x 360 by default: larger than the 240 x 108 patch a raw click
    /// compares, so a bench case measures the real path and not a frame that is all patch.
    var frameFillSequence: [UInt8] = [40, 90, 140, 190, 230]
    private(set) var frameIndex = 0
    private(set) var captureCount = 0
    private(set) var jpegEncodeCount = 0
    let displayBounds = DesktopRect(x: 0, y: 0, width: 1440, height: 900)
    /// Every display. The one-shot capture takes the one under the point it is asked about.
    var displays: [DesktopRect] = [DesktopRect(x: 0, y: 0, width: 1440, height: 900)]

    // MARK: Frame stream (L1)
    /// How long after an input the note app repaints, one entry per repaint. Empty: the input changes nothing.
    var reactionDelaysMs: [Int] = [10]
    /// Where a repaint dirties the frame, in frame pixels. `nil`: the whole frame.
    var reactionDirtyRect: DesktopRect?
    /// With `regionPainting`: where the repaint really changes pixels, when that differs from what the stream
    /// reports as dirty (`nil`: the dirty rectangle). A dirty rectangle that lies is what the click-time recheck
    /// must not trust.
    var reactionPaintedRect: DesktopRect?
    /// More rectangles a reaction reports as dirty, beside `reactionDirtyRect` (one event, several rectangles).
    var reactionExtraDirtyRects: [DesktopRect] = []
    /// On: a repaint is reported as a complete frame with no dirty rectangles (the stream gave none).
    var reactionReportsNoRects = false
    /// Where the app paints a hover highlight when the pointer arrives (5 ms later), in frame pixels. `nil`: none.
    var hoverHighlightRect: DesktopRect?
    /// When the hover highlight repaints after the pointer arrives, one entry per repaint (a fade has several).
    var hoverHighlightDelaysMs: [Int] = [5]
    /// Runs when the executor asks for the Accessibility snapshot, before anything is charged to the clock.
    var onAccessibilitySnapshot: (@MainActor () -> Void)?
    /// On: the fake clock also runs the idle-stop timer, so a long wait (a slow model) can stop the stream.
    var autoTickStream = false
    private(set) var streamStarts = 0
    private(set) var idleStops = 0
    /// Off (default): every repaint changes the whole image. On: a repaint changes only its painted region, so
    /// a change outside a click patch leaves the patch's pixels as they were.
    var regionPainting = false
    /// The first frame read after a stream (re)starts takes this long: ScreenCaptureKit's first frame is slow. A
    /// clicked step reviews first, which restarts the stream, so its recheck read is where this lands.
    var postRestartFirstReadMs = 0
    private var firstReadPending = false
    /// Frame size in pixels. Set before the first read.
    var frameWidth = 640
    var frameHeight = 360
    /// Frames older than the limit are refused when set: the stream stopped confirming them.
    var streamStalled = false
    /// No stream can be had (no permission, ScreenCaptureKit failed): the one-shot capture is the fallback.
    var streamUnavailable = false
    /// Simulated cost of starting the stream, charged to the fake clock.
    var streamStartMs = 25
    /// Who owns the topmost non-Zeus window under the target and which element has focus, for the click-time
    /// recheck. Scripts change them mid-step.
    var targetOwnerPID: Int32? = 501
    var focusedIdentity: Int? = 77
    private(set) var lifecycleNotes: [DesktopFrameStreamLifecycle.Event] = []
    private(set) var latestFrameReads = 0
    private(set) var streamRunning = false
    private var streamSession = 0
    private var frameSequence: UInt64 = 0
    private var lastChangeMs: Double = 0
    private var eventLog: [DesktopFrameEvent] = []
    private var pendingRepaints: [(atMs: Double, rect: DesktopRect?, painted: DesktopRect?, extra: [DesktopRect])] = []
    private var paintedRegions: [(rect: DesktopRect?, fill: UInt8)] = []
    private var lifecycle = DesktopFrameStreamLifecycle()
    private var imageCache: [Int: CGImage] = [:]
    private var idleStopHandler: (@MainActor () -> Void)?
    private var pointer = DesktopPoint(x: 700, y: 450)

    // MARK: AX
    var controls: [DesktopRawControl] = [
        DesktopRawControl(id: "save", role: .button, name: "Save", x: 120, y: 120, width: 80, height: 30),
        DesktopRawControl(id: "share", role: .button, name: "Share", x: 220, y: 120, width: 80, height: 30),
    ]
    let windowID = "synthetic-note-window"
    private(set) var accessibilitySnapshotCount = 0
    private(set) var pressedControlIDs: [String] = []
    var focusedElementIsSecureValue = false

    // MARK: Menu bar, notifications, Apple Events
    var menuBar: [MenuItem] = [
        MenuItem(title: "New Note", path: ["File", "New Note"], shortcut: "cmd+n", enabled: true),
        MenuItem(title: "Save", path: ["File", "Save"], shortcut: "cmd+s", enabled: true),
        MenuItem(title: "Undo", path: ["Edit", "Undo"], shortcut: "cmd+z", enabled: false),
        MenuItem(title: "Copy", path: ["Edit", "Copy"], shortcut: "cmd+c", enabled: true),
    ]
    private var notificationObservers: [(AXNotification) -> Void] = []
    private(set) var emittedNotifications: [AXNotification] = []
    private(set) var sentAppleEvents: [AppleEvent] = []

    // MARK: Input
    private(set) var postedEvents: [DesktopInputEvent] = []
    /// Called after each recorded event. The stop-mid-run case uses it to press Stop at a chosen moment.
    var onPost: ((DesktopInputEvent) -> Void)?

    // MARK: Transcript and model
    var scriptedTranscript = "synthetic request"
    /// One reply per model call, in order. A reply is streamed as two chunks split at the first newline.
    var modelReplies: [String] = []
    private(set) var modelRequestCount = 0

    init() {}

    func reset() {
        clockMs = 1_000_000
        sleepRequestsMs = []
        frameIndex = 0
        pendingRepaints = []
        paintedRegions = []
        imageCache = [:]
        eventLog = []
        lifecycleNotes = []
        capturedDisplays = []
        streamStarts = 0
        idleStops = 0
        latestFrameReads = 0
        streamRunning = false
        sessionStartMs = nil
        observedCarryMs = 0
        lastStopMs = nil
        frameSequence = 0
        lifecycle = DesktopFrameStreamLifecycle()
        captureCount = 0
        jpegEncodeCount = 0
        accessibilitySnapshotCount = 0
        pressedControlIDs = []
        postedEvents = []
        emittedNotifications = []
        sentAppleEvents = []
        modelRequestCount = 0
    }

    func advanceClock(byMs milliseconds: Int) {
        clockMs += Double(milliseconds)
        if autoTickStream { tickStream() }
    }

    // MARK: Menu bar, notifications, Apple Events

    func subscribeToNotifications(_ observer: @escaping (AXNotification) -> Void) {
        notificationObservers.append(observer)
    }

    func emit(_ notification: AXNotification) {
        emittedNotifications.append(notification)
        for observer in notificationObservers { observer(notification) }
    }

    func sendAppleEvent(_ event: AppleEvent) { sentAppleEvents.append(event) }

    func enabledMenuItem(path: [String]) -> MenuItem? {
        menuBar.first { $0.path == path && $0.enabled }
    }

    // MARK: DesktopHost

    /// The note app repaints after each configured delay. Frames are delivered when the fake clock gets there.
    private func appReacts() {
        for delay in reactionDelaysMs { pendingRepaints.append((clockMs + Double(delay), reactionDirtyRect, reactionPaintedRect ?? reactionDirtyRect, reactionExtraDirtyRects)) }
        emit(.valueChanged("note-body"))
    }

    /// A repaint that lands now (the clock does not move). Test scripts call it from a hook mid-step.
    func injectRepaint(dirtyRect: DesktopRect? = nil, paintedRect: DesktopRect? = nil) {
        pendingRepaints.append((clockMs, dirtyRect, paintedRect ?? dirtyRect, []))
        applyDueRepaints()
    }

    private func applyDueRepaints() {
        pendingRepaints.sort { $0.atMs < $1.atMs }
        while let next = pendingRepaints.first, next.atMs <= clockMs {
            pendingRepaints.removeFirst()
            frameIndex += 1
            paintedRegions.append((next.painted, frameFillSequence[min(frameIndex, frameFillSequence.count - 1)]))
            lastChangeMs = next.atMs
            guard streamRunning, !streamStalled else { continue }
            frameSequence += 1
            eventLog.append(DesktopFrameEvent(
                mark: DesktopFrameMark(session: streamSession, sequence: frameSequence),
                atMs: next.atMs,
                dirtyRects: reactionReportsNoRects ? [] : [next.rect ?? DesktopRect(x: 0, y: 0, width: Double(frameWidth), height: Double(frameHeight))] + next.extra,
                pixelWidth: frameWidth, pixelHeight: frameHeight
            ))
        }
    }

    func captureDisplayFrame(containing point: DesktopPoint) async -> DesktopRawCapture? {
        captureCount += 1
        capturedDisplays.append(display(containing: point))
        advanceClock(byMs: delays.captureMs)
        applyDueRepaints()
        guard let jpeg = currentJPEG() else { return nil }
        jpegEncodeCount += 1
        return DesktopRawCapture(jpegData: jpeg, displayBounds: display(containing: point), jpegEncodes: 1)
    }

    /// Which display each one-shot capture was taken from, in order.
    private(set) var capturedDisplays: [DesktopRect] = []

    private func display(containing point: DesktopPoint) -> DesktopRect {
        displays.first { point.x >= $0.x && point.x < $0.x + $0.width && point.y >= $0.y && point.y < $0.y + $0.height }
            ?? displays.first ?? displayBounds
    }

    /// Moves the pointer without posting anything, as the user would.
    func placePointer(_ point: DesktopPoint) { pointer = point }

    func accessibilitySnapshot() async -> DesktopControlSnapshot? {
        accessibilitySnapshotCount += 1
        onAccessibilitySnapshot?()
        advanceClock(byMs: delays.accessibilitySnapshotMs)
        return DesktopControlSnapshot(windowID: windowID, controls: controls)
    }

    func accessibilityStillMatches(_ target: DesktopControlTarget) async -> Bool { true }

    func accessibilityPress(_ target: DesktopControlTarget) async -> Bool {
        pressedControlIDs.append(target.control.id)
        appReacts()
        return true
    }

    func focusedElementIsSecure() -> Bool { focusedElementIsSecureValue }

    func post(_ event: DesktopInputEvent) throws {
        postedEvents.append(event)
        if case .mouseMove(let point) = event {
            // A move shows nothing new in a note app, and the pointer really is where it was sent.
            pointer = point
            if let hoverHighlightRect {
                for delay in hoverHighlightDelaysMs { pendingRepaints.append((clockMs + Double(delay), hoverHighlightRect, hoverHighlightRect, [])) }
            }
        } else {
            appReacts()
        }
        onPost?(event)
    }

    func pointerLocation() -> DesktopPoint { pointer }
    func secondsSinceLastKeyDown() -> TimeInterval { 1_000 }
    func nowMs() -> Double { clockMs }

    func sleep(milliseconds: Int) async {
        guard !Task.isCancelled else { return }
        sleepRequestsMs.append(milliseconds)
        advanceClock(byMs: milliseconds)
        await Task.yield()
    }

    func modelProviderOverride() -> BrainProvider? {
        modelReplies.isEmpty ? nil : SyntheticModel(desktop: self)
    }

    /// Runs when the agent asks the model for a reply, before any delay is charged.
    var onModelRequest: (@MainActor () -> Void)?

    fileprivate func nextModelReply() -> String? {
        onModelRequest?()
        defer { modelRequestCount += 1 }
        return modelRequestCount < modelReplies.count ? modelReplies[modelRequestCount] : nil
    }

    // MARK: Frame stream

    var frameStreamDeliversEvents: Bool { streamRunning && !streamUnavailable && !streamStalled && frameSequence > 0 }

    func frameStreamNote(_ event: DesktopFrameStreamLifecycle.Event) {
        lifecycleNotes.append(event)
        switch lifecycle.handle(event, nowMs: clockMs) {
        case .start where !streamUnavailable: beginStream()
        case .stop:
            endObservedSegment()
            streamRunning = false
        default: break
        }
    }

    func setFrameStreamIdleStopHandler(_ handler: (@MainActor () -> Void)?) { idleStopHandler = handler }

    /// Lets the idle-stop clock run: stops the stream when its 10 s are up, as the real stream does.
    func tickStream() {
        if lifecycle.tick(nowMs: clockMs) == .stop {
            endObservedSegment()
            streamRunning = false
            idleStops += 1
            idleStopHandler?()
        }
    }

    /// The stream ends and starts again: a new session, whose first frame covers the whole screen.
    /// A review card closed (`keepingHistory`, the default: the history carries over, as the real store's does on
    /// the same display) or the display changed (the history is gone, and nothing is known of what changed before).
    /// `blindMs`: how long the stream stayed stopped (a review card open) before it came back.
    func restartStream(keepingHistory: Bool = true, blindMs: Int = 0) {
        if keepingHistory {
            endObservedSegment()
        } else {
            lastStopMs = nil
            backgroundNoiseRects = []
        }
        clockMs += Double(blindMs)
        beginStream()
    }

    /// Time the stream really watched the screen: the segments of every session since the history began, not the
    /// time it was stopped in between. Mirrors the real store.
    private var observedCarryMs: Double = 0
    private var sessionStartMs: Double?
    private var lastStopMs: Double?

    private func endObservedSegment() {
        if let sessionStartMs { observedCarryMs += clockMs - sessionStartMs }
        sessionStartMs = nil
        lastStopMs = clockMs
    }

    /// The segment opens at the session's first frame, after the start-up `streamStartMs` the clock was charged.
    func frameObservedMs(atMs: Double) -> DesktopStreamObserved? {
        guard streamRunning, let sessionStartMs else { return nil }
        return DesktopStreamObserved(totalMs: observedCarryMs + (atMs - sessionStartMs), sessionMs: atMs - sessionStartMs)
    }

    private func beginStream() {
        clockMs += Double(streamStartMs)
        streamStarts += 1
        streamSession += 1
        frameSequence = 1
        eventLog = [DesktopFrameEvent(
            mark: DesktopFrameMark(session: streamSession, sequence: 1), atMs: clockMs,
            dirtyRects: [DesktopRect(x: 0, y: 0, width: Double(frameWidth), height: Double(frameHeight))],
            pixelWidth: frameWidth, pixelHeight: frameHeight
        )]
        lastChangeMs = clockMs
        if !(lastStopMs.map { clockMs - $0 <= 60_000 } ?? false) { observedCarryMs = 0 }
        sessionStartMs = clockMs
        lastStopMs = nil
        firstReadPending = true
        streamRunning = true
    }

    /// A read asks for the stream; it comes up only if something routed a run that wants it.
    func ensureFrameStream() async -> Bool {
        if lifecycle.handle(.frameNeeded, nowMs: clockMs) == .start, !streamUnavailable { beginStream() }
        return streamRunning && !streamUnavailable && !lifecycle.isReviewOpen
    }

    func frameStreamMark() -> DesktopFrameMark {
        applyDueRepaints()
        return DesktopFrameMark(session: streamSession, sequence: frameSequence)
    }

    func latestFrame(maxAgeMs: Double) async -> DesktopStreamFrame? {
        applyDueRepaints()
        guard streamRunning, !streamUnavailable, !streamStalled, frameSequence > 0 else { return nil }
        latestFrameReads += 1
        if firstReadPending {
            firstReadPending = false
            advanceClock(byMs: postRestartFirstReadMs)
            applyDueRepaints()
        }
        let image: CGImage
        if let cached = imageCache[frameIndex] {
            image = cached
        } else {
            guard let made = currentImage() else { return nil }
            imageCache[frameIndex] = made
            image = made
        }
        return DesktopStreamFrame(
            image: image, mark: DesktopFrameMark(session: streamSession, sequence: frameSequence),
            capturedAtMs: lastChangeMs, confirmedAtMs: clockMs,
            dirtyRects: eventLog.last?.dirtyRects ?? [], displayBounds: displayBounds
        )
    }

    /// Delivers the next scripted change before the deadline, moving the fake clock to it; otherwise moves the
    /// clock to the deadline and returns `nil`. No real waiting.
    func nextFrameEvent(after mark: DesktopFrameMark, deadlineMs: Double) async -> DesktopFrameEvent? {
        while true {
            applyDueRepaints()
            if let event = eventLog.first(where: { $0.mark.session != mark.session || $0.mark.sequence > mark.sequence }) {
                return event
            }
            let nextDue = pendingRepaints.map(\.atMs).min()
            if let nextDue, nextDue <= deadlineMs {
                if nextDue > clockMs { clockMs = nextDue }
                continue
            }
            if deadlineMs > clockMs { clockMs = deadlineMs }
            return nil
        }
    }

    /// Where the screen was already changing before any input (a video), in frame pixels. Empty: nowhere.
    var backgroundNoiseRects: [DesktopRect] = []

    func recentChangeRegions(beforeMs: Double, withinMs: Double) -> [DesktopRect] {
        backgroundNoiseRects
            + eventLog.filter { $0.mark.sequence > 1 && $0.atMs < beforeMs && $0.atMs >= beforeMs - withinMs }.flatMap(\.dirtyRects)
    }

    /// The whole screen was already changing before the input (a video).
    func markScreenNoisy() {
        backgroundNoiseRects = [DesktopRect(x: 0, y: 0, width: Double(frameWidth), height: Double(frameHeight))]
    }

    func targetOwnerProcessID(at point: DesktopPoint) -> Int32? { targetOwnerPID }
    func focusedElementIdentity() -> Int? { focusedIdentity }

    // MARK: Images

    private func currentImage() -> CGImage? {
        if regionPainting {
            return Self.makeImage(base: frameFillSequence[0], regions: paintedRegions, width: frameWidth, height: frameHeight)
        }
        return Self.makeImage(fill: frameFillSequence[min(frameIndex, frameFillSequence.count - 1)], width: frameWidth, height: frameHeight)
    }

    private func currentJPEG() -> Data? {
        guard let image = currentImage() else { return nil }
        return Self.encodeJPEG(image)
    }

    /// A base gray with each repainted region painted in its own gray. A `nil` region is the whole frame.
    static func makeImage(base: UInt8, regions: [(rect: DesktopRect?, fill: UInt8)], width: Int, height: Int) -> CGImage? {
        var pixels = [UInt8](repeating: base, count: width * height * 4)
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        for region in regions {
            let rect = region.rect ?? DesktopRect(x: 0, y: 0, width: Double(width), height: Double(height))
            let x0 = max(0, Int(rect.x)), x1 = min(width, Int(rect.x + rect.width))
            let y0 = max(0, Int(rect.y)), y1 = min(height, Int(rect.y + rect.height))
            guard x1 > x0, y1 > y0 else { continue }
            for row in y0..<y1 {
                for column in x0..<x1 {
                    let offset = (row * width + column) * 4
                    pixels[offset] = region.fill; pixels[offset + 1] = region.fill; pixels[offset + 2] = region.fill
                }
            }
        }
        return pixels.withUnsafeMutableBytes { raw in
            CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        }
    }

    // MARK: JPEG

    static func makeImage(fill: UInt8, width: Int = 640, height: Int = 360) -> CGImage? {
        var pixels = [UInt8](repeating: fill, count: width * height * 4)
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        return pixels.withUnsafeMutableBytes { raw in
            CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        }
    }

    static func encodeJPEG(fill: UInt8, width: Int = 640, height: Int = 360) -> Data? {
        guard let image = makeImage(fill: fill, width: width, height: height) else { return nil }
        return encodeJPEG(image)
    }

    static func encodeJPEG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

/// A scripted streaming model. The first chunk ends with a newline, so `model_first_line` is a real stage;
/// the rest arrives after the simulated delay. Delays are charged to the fake clock when the consumer asks for
/// the next piece (pull, not push), so the first line is delivered at its own instant and the consumer can mark
/// it before the rest of the reply is charged. Nothing is ever waited for.
private struct SyntheticModel: BrainProvider, @unchecked Sendable {
    let desktop: SyntheticDesktop
    let id: ProviderID = .anthropicAPI
    let capabilities: ProviderCapabilities = [.images, .streaming]
    func healthCheck() async -> ProviderHealth { .ready(version: "synthetic") }
    func cancel(turn: UUID) async {}

    /// Where one stream is in its script. Touched only from the main actor, inside the unfolding closure.
    private final class Cursor: @unchecked Sendable {
        var reply: String?
        var piece = 0
    }

    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        let cursor = Cursor()
        let desktop = desktop
        return AsyncThrowingStream(unfolding: {
            await MainActor.run { () -> BrainEvent? in
                if cursor.piece == 0 {
                    guard let reply = desktop.nextModelReply() else { return nil }
                    cursor.reply = reply
                }
                defer { cursor.piece += 1 }
                switch cursor.piece {
                case 0:
                    desktop.advanceClock(byMs: desktop.delays.modelFirstLineMs)
                    return .textDelta("{\"answer\":\"\",\n")
                case 1:
                    desktop.advanceClock(byMs: desktop.delays.modelRestOfReplyMs)
                    return .textDelta(cursor.reply ?? "")
                case 2:
                    return .done(nil)
                default:
                    return nil
                }
            }
        })
    }
}
