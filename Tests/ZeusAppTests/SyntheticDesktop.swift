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
        /// A snapshot served from the world model: a dictionary read, charged at the plan's cached level.
        var cachedAccessibilitySnapshotMs = 1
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
        case windowClosed(String)
        case titleChanged(String)
        case menuOpened(String)
        case appActivated(Int32)
    }

    struct AppleEvent: Equatable {
        var bundleID: String
        var eventClass: String
        var eventID: String
        var parameters: [String: String]
    }

    // MARK: Clock
    private let clockBox = SyntheticClockBox(startMs: 1_000_000)
    var clockMs: Double { clockBox.ms }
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
    /// After the first frame read of a (re)started stream the step goes on this much later, with the stream running
    /// and watching: that time is observed time. A clicked step reviews first, which restarts the stream, so its
    /// recheck read is where this lands. It models no first-frame latency: start-up is `streamStartMs`.
    var watchedAfterRestartMs = 0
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

    // MARK: AX
    var controls: [DesktopRawControl] = [
        DesktopRawControl(id: "save", role: .button, name: "Save", x: 120, y: 120, width: 80, height: 30),
        DesktopRawControl(id: "share", role: .button, name: "Share", x: 220, y: 120, width: 80, height: 30),
    ]
    let windowID = "synthetic-note-window"
    /// Calls to `accessibilitySnapshot()`, cache hits included.
    private(set) var accessibilitySnapshotCount = 0
    /// Snapshots that really walked the scripted tree (the 40 ms cost). The rest came from the world model.
    private(set) var accessibilityWalkCount = 0
    private(set) var pressedControlIDs: [String] = []
    var focusedElementIsSecureValue = false
    /// The live identity recheck. `nil` compares the world's element with the scripted tree, as the real scanner
    /// compares it with the live one (same id, role, name and rectangle). A test sets it to fail the check.
    var identityOverride: (@Sendable (WorldElement) -> Bool)?
    /// Whether the fake app tells the world about changes the way a real one does. Real apps send nothing for an
    /// input Zeus posted that moves a rect (a scroll), so a test turns this off to prove the executor notes it.
    var appEmitsNotificationsOnInput = true
    /// Times the executor noted a synthetic input, and times it cancelled in-flight Accessibility work.
    private(set) var syntheticInputNotes = 0
    private(set) var accessibilityCancelCount = 0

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

    var accessibilityPressSucceeds = true

    // MARK: Input
    /// The recording poster: it applies the same policy as the real one (kill flag, secure input, Drive) and
    /// records every event with its tag instead of sending it.
    let poster = RecordingInputPoster()
    var postedEvents: [DesktopInputEvent] { poster.recorded.map(\.event) }
    /// Runs when an Accessibility press lands.
    var onPress: (@MainActor () -> Void)?
    /// Called after each recorded event. The stop-mid-run case uses it to press Stop at a chosen moment.
    var onPost: ((DesktopInputEvent) -> Void)?
    /// Where the synthetic pointer is. Posted pointer events move it, a case can also set it ("the user moved").
    var pointer = DesktopPoint(x: 700, y: 450)
    /// What the scripted secure-input and Drive probes answer.
    var secureInputEnabled = false { didSet { poster.secureInput = secureInputEnabled } }
    var driveRunning = false { didSet { poster.driveRunning = driveRunning } }
    /// True reads the real monotonic clock from `nowMs()`, for the wall-clock stop measurement. Off by default.
    var useWallClock = false
    /// The scripted stand-ins for the two operating-system taps. Tests call `emit` and `press` where the system would.
    let observer = ScriptedInputObserver()
    let escapeInterceptor = ScriptedEscapeInterceptor()

    // MARK: Transcript and model
    var scriptedTranscript = "synthetic request"
    /// One reply per model call, in order. A reply is streamed as two chunks split at the first newline.
    var modelReplies: [String] = []
    private(set) var modelRequestCount = 0

    // MARK: World model (the real `WorldModel`, coalescer and feed; only the tree walk is scripted)
    nonisolated static let syntheticPID: Int32 = 4242
    let world: WorldModel
    private let runLoop = SyntheticRunLoop()
    private let worldFeed: WorldFeed
    private var needsWorldReset = false

    init() {
        let clock = clockBox
        let model = WorldModel(limits: .init(), nowMs: { clock.ms })
        world = model
        let source = SyntheticWorldNotificationSource()
        worldFeed = WorldFeed(source: source, model: model, schedule: runLoop.schedule)
        worldFeed.observe(pid: Self.syntheticPID)
        subscribeToNotifications { source.deliver($0) }
        worldFeed.setFrontmost(pid: Self.syntheticPID)
        escapeInterceptor.clock = { [unowned self] in nowMs() }
        poster.afterDeliver = { [unowned self] event in
            switch event {
            case .mouseMove(let point):
                // A move shows nothing new in a note app, and the pointer really is where it was sent.
                pointer = point
                if let hoverHighlightRect {
                    for delay in hoverHighlightDelaysMs { pendingRepaints.append((clockMs + Double(delay), hoverHighlightRect, hoverHighlightRect, [])) }
                }
            case .mouseDown(let point), .mouseDragged(let point), .mouseUp(let point), .click(let point, _, _):
                pointer = point
                appReacts()
            default:
                appReacts()
            }
            onPost?(event)
        }
    }

    private func applyPendingWorldReset() async {
        guard needsWorldReset else { return }
        needsWorldReset = false
        await world.invalidate(pid: nil)
    }

    /// One run-loop turn passes: the coalescer flushes, and the model has applied every batch when this returns.
    func runLoopTurn() async {
        runLoop.turn()
        await worldFeed.drain()
    }

    func reset() {
        clockBox.set(1_000_000)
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
        poster.reset()
        pointer = DesktopPoint(x: 700, y: 450)
        emittedNotifications = []
        sentAppleEvents = []
        modelRequestCount = 0
        accessibilityWalkCount = 0
        syntheticInputNotes = 0
        accessibilityCancelCount = 0
        needsWorldReset = true
    }

    func advanceClock(byMs milliseconds: Int) {
        clockBox.advance(byMs: Double(milliseconds))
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
        if appEmitsNotificationsOnInput { emit(.valueChanged("note-body")) }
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
        await runLoopTurn()
        await applyPendingWorldReset()
        let read = await world.read(frontmostPID: Self.syntheticPID) { [self] in await self.walkScriptedTree() }
        if read.source == .cache { advanceClock(byMs: delays.cachedAccessibilitySnapshotMs) }
        return read.snapshot
    }

    /// The scripted stand-in for a real Accessibility walk: this is the simulated 40 ms.
    private func walkScriptedTree() -> WorldWalk {
        accessibilityWalkCount += 1
        advanceClock(byMs: delays.accessibilitySnapshotMs)
        return WorldWalk(
            pid: Self.syntheticPID,
            windowID: windowID,
            windowBounds: displayBounds,
            snapshot: DesktopControlSnapshot(windowID: windowID, controls: controls),
            extraElements: [],
            focus: nil
        )
    }

    /// The dispatch gate the real scanner uses: the world must still hold this id, the identity recheck runs, and a
    /// refusal that came from a change during the walk re-walks once and retries.
    func accessibilityStillMatches(_ target: DesktopControlTarget) async -> Bool {
        await runLoopTurn()
        await applyPendingWorldReset()
        let decision = await world.resolveForDispatch(
            elementID: target.control.id, windowID: target.windowID, checker: identityChecker,
            rewalk: { [self] in await self.walkScriptedTree() }
        )
        if case .allowed = decision { return true }
        return false
    }

    /// The real scanner's press: the model's gate first (`authorizeDispatch`), then the identity recheck, then one
    /// press, then the world is invalidated through the ordered feed.
    func accessibilityPress(_ target: DesktopControlTarget) async -> Bool {
        guard accessibilityPressSucceeds else { return false }
        let decision = await world.resolveForDispatch(
            elementID: target.control.id, windowID: target.windowID, checker: identityChecker,
            rewalk: { [self] in await self.walkScriptedTree() }
        )
        guard case .allowed = decision else { return false }
        // The real host asks the kill flag right before it presses.
        guard !poster.gate.killFlag.isTripped else { return false }
        pressedControlIDs.append(target.control.id)
        onPress?()
        appReacts()
        // The next read of the world applies the reset; the feed keeps it in order with every notification.
        worldFeed.invalidate(pid: nil)
        return true
    }

    private var identityChecker: SyntheticIdentityChecker {
        SyntheticIdentityChecker(override: identityOverride, live: controls)
    }

    func accessibilityInvalidate() { worldFeed.invalidate(pid: nil) }

    func noteSyntheticInput() {
        syntheticInputNotes += 1
        worldFeed.noteSyntheticInput()
    }

    func accessibilityCancelInFlight() { accessibilityCancelCount += 1 }

    func focusedElementIsSecure() -> Bool { focusedElementIsSecureValue }

    var inputPoster: any DesktopInputPoster { poster }

    /// Posts through the recording poster, as the executor does. For tests that script a bare event.
    func post(_ event: DesktopInputEvent) throws {
        var counters = DesktopRunCounters()
        try poster.post(event, counters: &counters)
    }

    func makeInputObserver() -> any DesktopInputObserver { observer }
    func makeEscapeInterceptor() -> any DesktopEscapeInterceptor { escapeInterceptor }

    func pointerLocation() -> DesktopPoint { pointer }
    /// What the host reports as the age of the last key-down from any source. Long ago unless a case sets it.
    var secondsSinceKeyDown: TimeInterval = 1_000
    func secondsSinceLastKeyDown() -> TimeInterval { secondsSinceKeyDown }
    func nowMs() -> Double { useWallClock ? ProcessInfo.processInfo.systemUptime * 1000.0 : clockMs }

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
        clockBox.advance(byMs: Double(blindMs))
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
        clockBox.advance(byMs: Double(streamStartMs))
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
        let image: CGImage
        if let cached = imageCache[frameIndex] {
            image = cached
        } else {
            guard let made = currentImage() else { return nil }
            imageCache[frameIndex] = made
            image = made
        }
        let frame = DesktopStreamFrame(
            image: image, mark: DesktopFrameMark(session: streamSession, sequence: frameSequence),
            capturedAtMs: lastChangeMs, confirmedAtMs: clockMs,
            dirtyRects: eventLog.last?.dirtyRects ?? [], displayBounds: displayBounds
        )
        if firstReadPending {
            // The read is done; the stream keeps watching while the step goes on.
            firstReadPending = false
            advanceClock(byMs: watchedAfterRestartMs)
            applyDueRepaints()
        }
        return frame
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
                if nextDue > clockMs { clockBox.set(nextDue) }
                continue
            }
            if deadlineMs > clockMs { clockBox.set(deadlineMs) }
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


/// A poster that applies the real policy and sends nothing. `recorded` holds every delivered event and its tag.
@MainActor
final class RecordingInputPoster: DesktopInputPoster {
    struct Recorded: Equatable {
        var event: DesktopInputEvent
        var tag: Int64
    }

    let gate = DesktopInputGate()
    private(set) var recorded: [Recorded] = []
    var afterDeliver: ((DesktopInputEvent) -> Void)?
    var secureInput = false
    var driveRunning = false

    init() {
        gate.isSecureInputEnabled = { [unowned self] in secureInput }
        gate.isDriveRunning = { [unowned self] in driveRunning }
        gate.frontmostPID = { [unowned self] in frontmostPID }
        gate.isZeusActive = { [unowned self] in zeusActive }
        gate.windowOwnerPID = { [unowned self] _ in windowOwnerAtPoint }
    }

    /// The scripted frontmost app (a person's app, not Zeus) and whether Zeus is the active app.
    var frontmostPID: pid_t? = 4242
    var zeusActive = false
    /// The scripted owner of the window under any point; `nil` is bare desktop.
    var windowOwnerAtPoint: pid_t?

    func deliver(_ event: DesktopInputEvent, tag: Int64) throws {
        recorded.append(Recorded(event: event, tag: tag))
        afterDeliver?(event)
    }

    func reset() {
        recorded = []
        gate.killFlag.reset()
        gate.heldButton = nil
        windowOwnerAtPoint = nil
        secureInput = false
        driveRunning = false
        frontmostPID = 4242
        zeusActive = false
    }
}

/// Stands in for the listen-only event tap. `emit` is what the system would call for a real event.
@MainActor
final class ScriptedInputObserver: DesktopInputObserver {
    private var handler: (@MainActor (DesktopObservedInput, Double?) -> Void)?
    private(set) var startCount = 0
    /// False models "the system would not give a tap" (no Input Monitoring or Accessibility).
    var available = true
    var isRunning: Bool { handler != nil }

    func start(_ handler: @escaping @MainActor (DesktopObservedInput, Double?) -> Void) -> Bool {
        startCount += 1
        guard available else { return false }
        self.handler = handler
        return true
    }

    func stop() { handler = nil }

    /// `atMs` is the event's own time on the host clock, as the real tap reads it from the event.
    func emit(_ input: DesktopObservedInput, atMs: Double? = nil) { handler?(input, atMs) }
}

/// Stands in for the active Escape tap. `press` runs the same pure decision the real tap runs on its own
/// thread, reports to the main actor the way the real one hops, and returns whether the key would be consumed.
@MainActor
final class ScriptedEscapeInterceptor: DesktopEscapeInterceptor {
    private var state: DesktopEscapeState?
    private var killFlag: DesktopKillFlag?
    private var onEscape: (@MainActor (DesktopEscapeReport) -> Void)?
    private var lastPressWasConsumed = false
    /// False models "no Accessibility, so the active tap cannot be created".
    var available = true
    var clock: () -> Double = { 0 }
    var isRunning: Bool { state != nil }

    func start(state: DesktopEscapeState, killFlag: DesktopKillFlag, onEscape: @escaping @MainActor (DesktopEscapeReport) -> Void) -> Bool {
        guard available else { return false }
        self.state = state
        self.killFlag = killFlag
        self.onEscape = onEscape
        return true
    }

    func stop() {
        state = nil
        killFlag = nil
        onEscape = nil
    }

    func press(atMs timestampMs: Double) -> Bool {
        guard let state, let killFlag else { return false }
        let decision = DesktopEscapeTapLogic.resolve(state: state, killFlag: killFlag, atMs: timestampMs, ackClock: clock)
        if let report = decision.report { onEscape?(report) }
        return decision.consume
    }
}

/// A clock the world model can read from any thread while the desk advances it on the main actor.
final class SyntheticClockBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double
    init(startMs: Double) { value = startMs }
    var ms: Double { lock.withLock { value } }
    func set(_ newValue: Double) { lock.withLock { value = newValue } }
    func advance(byMs delta: Double) { lock.withLock { value += delta } }
}

/// "The next run-loop turn" on demand, so notification coalescing is deterministic.
final class SyntheticRunLoop: @unchecked Sendable {
    private let lock = NSLock()
    private var queued: [@Sendable () -> Void] = []
    func schedule(_ work: @escaping @Sendable () -> Void) { lock.withLock { queued.append(work) } }
    func turn() {
        let work = lock.withLock { () -> [@Sendable () -> Void] in
            let taken = queued
            queued = []
            return taken
        }
        for item in work { item() }
    }
}

/// Adapts the desk's scripted AX notifications to the world model's notification source.
final class SyntheticWorldNotificationSource: WorldNotificationSource, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (WorldNotification) -> Void)?
    func setHandler(_ handler: (@Sendable (WorldNotification) -> Void)?) { lock.withLock { self.handler = handler } }
    func startObserving(pid: Int32) -> Bool { true }
    func stopObserving(pid: Int32) {}

    func deliver(_ notification: SyntheticDesktop.AXNotification) {
        let pid = SyntheticDesktop.syntheticPID
        let mapped: WorldNotification
        switch notification {
        case .focusedElementChanged: mapped = WorldNotification(kind: .focusedElementChanged, pid: pid)
        case .valueChanged: mapped = WorldNotification(kind: .valueChanged, pid: pid)
        case .windowCreated: mapped = WorldNotification(kind: .windowCreated, pid: pid)
        case .windowClosed: mapped = WorldNotification(kind: .windowDestroyed, pid: pid)
        case .titleChanged: mapped = WorldNotification(kind: .titleChanged, pid: pid)
        case .menuOpened: mapped = WorldNotification(kind: .menuOpened, pid: pid)
        case .appActivated(let activated): mapped = WorldNotification(kind: .appActivated, pid: activated)
        }
        let current = lock.withLock { handler }
        current?(mapped)
    }
}

/// The fake's live recheck. By default it compares the world's element with the scripted tree the way the real
/// scanner compares it with the live element; `override` lets a test fail it.
struct SyntheticIdentityChecker: WorldIdentityChecker {
    var override: (@Sendable (WorldElement) -> Bool)?
    var live: [DesktopRawControl] = []

    func isSameElement(_ element: WorldElement, windowID: String) async -> Bool {
        if let override { return override(element) }
        guard let current = live.first(where: { $0.id == element.id }) else { return false }
        return current.name == element.name && current.role.rawValue == element.role
            && current.x == element.x && current.y == element.y
            && current.width == element.width && current.height == element.height
    }
}
