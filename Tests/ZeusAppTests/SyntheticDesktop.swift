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
    /// One gray level per frame. The image is 160 x 90, so each capture costs a real but small JPEG encode.
    var frameFillSequence: [UInt8] = [40, 90, 140, 190, 230]
    private(set) var frameIndex = 0
    private(set) var captureCount = 0
    private(set) var jpegEncodeCount = 0
    let displayBounds = DesktopRect(x: 0, y: 0, width: 1440, height: 900)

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
            case .mouseMove(let point), .mouseDown(let point), .mouseDragged(let point), .mouseUp(let point):
                pointer = point
            case .click(let point, _, _):
                pointer = point
            default:
                break
            }
            appReacts()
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

    func advanceClock(byMs milliseconds: Int) { clockBox.advance(byMs: Double(milliseconds)) }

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

    private func appReacts() {
        if frameIndex < frameFillSequence.count - 1 { frameIndex += 1 }
        if appEmitsNotificationsOnInput { emit(.valueChanged("note-body")) }
    }

    func captureDisplayFrame() async -> DesktopRawCapture? {
        captureCount += 1
        advanceClock(byMs: delays.captureMs)
        let fill = frameFillSequence[min(frameIndex, frameFillSequence.count - 1)]
        guard let jpeg = Self.encodeJPEG(fill: fill) else { return nil }
        jpegEncodeCount += 1
        return DesktopRawCapture(jpegData: jpeg, displayBounds: displayBounds, jpegEncodes: 1)
    }

    func accessibilitySnapshot() async -> DesktopControlSnapshot? {
        accessibilitySnapshotCount += 1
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
        pressedControlIDs.append(target.control.id)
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

    fileprivate func nextModelReply() -> String? {
        defer { modelRequestCount += 1 }
        return modelRequestCount < modelReplies.count ? modelReplies[modelRequestCount] : nil
    }

    // MARK: JPEG

    static func encodeJPEG(fill: UInt8, width: Int = 160, height: Int = 90) -> Data? {
        var pixels = [UInt8](repeating: fill, count: width * height * 4)
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        let image: CGImage? = pixels.withUnsafeMutableBytes { raw in
            CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        }
        guard let image else { return nil }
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
    }

    /// The scripted frontmost app (a person's app, not Zeus) and whether Zeus is the active app.
    var frontmostPID: pid_t? = 4242
    var zeusActive = false

    func deliver(_ event: DesktopInputEvent, tag: Int64) throws {
        recorded.append(Recorded(event: event, tag: tag))
        afterDeliver?(event)
    }

    func reset() {
        recorded = []
        gate.killFlag.reset()
        gate.heldButton = nil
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
