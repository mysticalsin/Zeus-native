import AppKit
import ZeusCore

struct PointingDisplay: Equatable, Sendable {
    var id: UInt32
    /// AppKit global points.
    var frame: CGRect
    var scale: Double

    @MainActor static func live() -> [PointingDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let id = screen.displayID else { return nil }
            return PointingDisplay(id: id, frame: screen.frame, scale: Double(screen.backingScaleFactor))
        }
    }
}

enum PointingNotice: Equatable {
    case hint(String)
    /// `pane` is the System Settings privacy pane the owner opens themselves.
    case permission(String, pane: String)
}

/// How many controller turns are on the stack. An `UnsafeMutablePointer` so the main-queue job
/// that drains during `NSLog` can see it without a Swift exclusivity check. `nonisolated(unsafe)`
/// is the same opt-out the rest of the app uses for intentional shared mutable state: the pointer
/// is not `Sendable`, and Swift 6 otherwise rejects the static.
private enum ControllerTurn {
    nonisolated(unsafe) static let depth: UnsafeMutablePointer<Int> = {
        let pointer = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        pointer.initialize(to: 0)
        return pointer
    }()
    static var busy: Bool { depth.pointee > 0 }
    static func enter() { depth.pointee += 1 }
    static func leave() { depth.pointee -= 1 }
    /// Waits out the turn that is still on the stack. The pause is a background-queue timer, so it
    /// does not drain the main queue or re-enter the borrow it is waiting on.
    static func waitUntilIdle() async -> Bool {
        var spins = 0
        while busy {
            if Task.isCancelled || spins == 40 { return !busy && !Task.isCancelled }
            spins += 1
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(5)) {
                    continuation.resume()
                }
            }
        }
        return !Task.isCancelled
    }
}

/// Runs after the turn function has returned, so AppKit can service the main run loop without
/// overlapping an exclusive borrow that function still holds. Scheduling on `RunLoop.main` in
/// `.common` modes never executes synchronously before the caller returns and also drains cleanly
/// under both AppKit event tracking and test `RunLoop.current.run(until:)` loops.
private nonisolated func afterTurn(_ work: @escaping @MainActor @Sendable () -> Void) {
    RunLoop.main.perform(inModes: [.common]) {
        MainActor.assumeIsolated(work)
    }
}

/// Timers are system callbacks too: this one is created in nonisolated code and only hops to the
/// main actor, so no closure written inside a `@MainActor` type is ever called by the system.
enum PointingTimers {
    /// A real-time wait that is not `Task.sleep`: used only by the self-test to poll for events.
    nonisolated static func wait(_ seconds: TimeInterval) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { continuation.resume() }
        }
    }

    nonisolated static func repeating(every interval: TimeInterval,
                                      _ tick: @escaping @MainActor @Sendable () -> Void) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { tick() } }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    nonisolated static func observeMouseDrag(
        onDrag: @escaping @MainActor @Sendable (CGPoint) -> Void,
        onUp: @escaping @MainActor @Sendable (CGPoint) -> Void
    ) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { event in
            let type = event.type
            let location = NSEvent.mouseLocation
            MainActor.assumeIsolated {
                if type == .leftMouseDragged { onDrag(location) }
                else if type == .leftMouseUp { onUp(location) }
            }
        }
    }
}

/// Orchestrates one pointing session: hold the keys, speak, release, hear the answer and see a ring
/// on the control. Everything external is a seam so the self-test and the unit tests drive the same
/// code the real hotkey drives.
@MainActor
final class PointingController {
    @MainActor struct Services {
        var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var mouseLocation: () -> CGPoint = { NSEvent.mouseLocation }
        var displays: () -> [PointingDisplay] = { PointingDisplay.live() }
        /// Preflight only. Pointing never requests Screen Recording.
        var hasScreenPermission: () -> Bool = { CGPreflightScreenCaptureAccess() }
        var frontmostBundleID: () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
        /// AX element under a Quartz global point. Hops to the main actor: AX calls never run off it.
        var probe: @Sendable (CGPoint) async -> PointingRawTarget? = { point in
            await MainActor.run { PointingTargetProbe.hitTest(atQuartzPoint: point) }
        }
        /// The focused text input's Quartz frame, for the explanation card. Main actor only (AX rule).
        var focusedInput: @Sendable () async -> CGRect? = {
            await MainActor.run { PointingTargetProbe.focusedInputFrame() }
        }
        /// True when the currently focused control is a password or secret input. Main actor only.
        var isFocusedSecure: () -> Bool = { PointingTargetProbe.isFocusedElementSecure() }
        var enabled: () -> Bool = { PointingSettings.enabled }
        var sendScreenshot: () -> Bool = { PointingSettings.sendScreenshot }
        var drawWhileHeld: () -> Bool = { PointingSettings.drawWhileHeld }
        var textEntryEnabled: () -> Bool = { PointingSettings.textEntry }
        var memoryEnabled: () -> Bool = { SettingsStore.shared.bool("pointing.memory.enabled") }
        /// Opens an allowlisted app. Tests replace this. A refused proposal never reaches it.
        var openBundle: (String) -> Bool = { bundle in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return false }
            return NSWorkspace.shared.open(url)
        }
        /// Opens an explicitly confirmed HTTPS URL. Tests replace this. Unconfirmed URLs never reach it.
        var openURL: (URL) -> Bool = { url in
            NSWorkspace.shared.open(url)
        }
        /// One `[ZEUS] pointing-trace` line per turn. Offsets only; never text or image data.
        /// `fputs` does not drain the main queue. `NSLog` does, and that drain ran a Swift job
        /// while this turn still held an exclusive borrow.
        var log: (String) -> Void = { line in
            fputs(line + "\n", stderr)
            fflush(stderr)
        }
    }

    /// Speech input. Live: the explanation microphone. The self-test injects a fixed transcript.
    struct Inputs {
        var begin: @MainActor () -> UUID?
        var finish: @MainActor (UUID) -> Void
        var cancel: @MainActor (UUID) -> Void
    }

    /// The companion marker. Flight starts only on real first audio.
    struct Marker {
        var listen: @MainActor () -> Void
        var think: @MainActor () -> Void
        var idle: @MainActor () -> Void
        /// Returns true when a flight started (false when the companion is hidden).
        var flight: @MainActor (CGPoint, String) -> Bool
    }

    struct Metrics: Equatable {
        var turns = 0
        var captureAttempts = 0
        var requestsSent = 0
        var releaseAt: TimeInterval?
        var firstAudioAt: TimeInterval?
        var flightStartAt: TimeInterval?
        var flightUsedFallback = false
        var stopLatency: TimeInterval?
        var droppedSamples = 0
        var lastFailure: String?
        var spans = PointingTraceSpans()
        var flightLagMilliseconds: Double? {
            guard let firstAudioAt, let flightStartAt else { return nil }
            return (flightStartAt - firstAudioAt) * 1000
        }
    }

    let explanation: ExplanationController
    let hotkey = PointingHotkeyMonitor()
    let textEntry = PointingTextEntry()
    let watcher = PointingTargetWatcher()
    let confirmationCard = PointingConfirmationCardController()
    let actionSink = LivePointingActionSink()

    /// Mutable turn state lives here, not in stored properties. The capture task suspends at
    /// `await` and the self-test resumes on the main queue; a stored `metrics` or `session`
    /// still under `swift_beginAccess` traps that resume. `pointee` is not an exclusive borrow.
    private let turnMemory = UnprotectedMemory(TurnStorage())
    private struct TurnStorage {
        var session = PointingSession()
        var actionTools = PointingActionTools()
        var sessionMemory = PointingSessionMemory(enabled: false)
        var activeMemorySessionID: UUID?
        var pendingURLConfirmations: [String: (url: URL, host: String, summary: String)] = [:]
        var awaitingGuidance: (tool: PointingProposal.Tool, summary: String)?
        var metrics = Metrics()
        var trace = PointingTrace()
        var candidatesForTest: [PointingTargetCandidate] = []
        var onNotice: ((PointingNotice) -> Void)?
        var say: (@MainActor (String) -> Void)?
        var onPTTStateChanged: (@MainActor (Bool, Bool) -> Void)?
        var attempt: UUID?
        var prepareTask: Task<[PointingProviderPath], Never>?
        var captureTask: Task<Void, Never>?
        var work: Task<Void, Never>?
        var sampler: Timer?
        var mouseDragMonitor: Any?
        var dwellProbes: [Task<(CGPoint, PointingRawTarget?), Never>] = []
        var liveDwellTargets: [(point: CGPoint, target: PointingRawTarget)] = []
        var admittedProposalsThisTurn = 0
        var inkOwner = false
        var strokeCount = 0
        var flightLaunched = false
        var screenNoticeShown = false
        var stale: PointingStaleTarget?
        var watchedQuartzPoint: CGPoint?
        var staleWork: Task<Void, Never>?
        var inkTrail = VisualInk()
        var traceEmitted = true
        var systemObservers: [NSObjectProtocol] = []
        /// A stroke publish can spin the run loop back into `sample` while this call still holds the ink.
        var insideSample = false
        var hitTestHidInk = false
        /// Every state the session has entered, including ones that last only for the admitting call.
        var states: [PointingSession.State] = [.idle]
    }

    private(set) var session: PointingSession {
        get { turnMemory.pointer.pointee.session }
        set {
            let before = turnMemory.pointer.pointee.session.state
            turnMemory.pointer.pointee.session = newValue
            if newValue.state != before {
                turnMemory.pointer.pointee.states.append(newValue.state)
                ExplanationScreenServices.ignoreMouseClicksForGuide = (newValue.state == .guiding)
            }
        }
    }
    /// States visited this process, including a speaking step that guiding replaces in the same call.
    var states: [PointingSession.State] { turnMemory.pointer.pointee.states }
    private var actionTools: PointingActionTools {
        get { turnMemory.pointer.pointee.actionTools }
        set { turnMemory.pointer.pointee.actionTools = newValue }
    }
    private(set) var metrics: Metrics {
        get { turnMemory.pointer.pointee.metrics }
        set { turnMemory.pointer.pointee.metrics = newValue }
    }
    private(set) var trace: PointingTrace {
        get { turnMemory.pointer.pointee.trace }
        set { turnMemory.pointer.pointee.trace = newValue }
    }
    private(set) var candidatesForTest: [PointingTargetCandidate] {
        get { turnMemory.pointer.pointee.candidatesForTest }
        set { turnMemory.pointer.pointee.candidatesForTest = newValue }
    }
    var onNotice: ((PointingNotice) -> Void)? {
        get { turnMemory.pointer.pointee.onNotice }
        set { turnMemory.pointer.pointee.onNotice = newValue }
    }
    var say: (@MainActor (String) -> Void)? {
        get { turnMemory.pointer.pointee.say }
        set { turnMemory.pointer.pointee.say = newValue }
    }
    var onPTTStateChanged: (@MainActor (Bool, Bool) -> Void)? {
        get { turnMemory.pointer.pointee.onPTTStateChanged }
        set { turnMemory.pointer.pointee.onPTTStateChanged = newValue }
    }
    private var attempt: UUID? {
        get { turnMemory.pointer.pointee.attempt }
        set { turnMemory.pointer.pointee.attempt = newValue }
    }
    private var prepareTask: Task<[PointingProviderPath], Never>? {
        get { turnMemory.pointer.pointee.prepareTask }
        set { turnMemory.pointer.pointee.prepareTask = newValue }
    }
    private var captureTask: Task<Void, Never>? {
        get { turnMemory.pointer.pointee.captureTask }
        set { turnMemory.pointer.pointee.captureTask = newValue }
    }
    private var work: Task<Void, Never>? {
        get { turnMemory.pointer.pointee.work }
        set { turnMemory.pointer.pointee.work = newValue }
    }
    private var sampler: Timer? {
        get { turnMemory.pointer.pointee.sampler }
        set { turnMemory.pointer.pointee.sampler = newValue }
    }
    private var mouseDragMonitor: Any? {
        get { turnMemory.pointer.pointee.mouseDragMonitor }
        set { turnMemory.pointer.pointee.mouseDragMonitor = newValue }
    }
    private var dwellProbes: [Task<(CGPoint, PointingRawTarget?), Never>] {
        get { turnMemory.pointer.pointee.dwellProbes }
        set { turnMemory.pointer.pointee.dwellProbes = newValue }
    }
    private var liveDwellTargets: [(point: CGPoint, target: PointingRawTarget)] {
        get { turnMemory.pointer.pointee.liveDwellTargets }
        set { turnMemory.pointer.pointee.liveDwellTargets = newValue }
    }
    private var admittedProposalsThisTurn: Int {
        get { turnMemory.pointer.pointee.admittedProposalsThisTurn }
        set { turnMemory.pointer.pointee.admittedProposalsThisTurn = newValue }
    }
    private var inkOwner: Bool {
        get { turnMemory.pointer.pointee.inkOwner }
        set { turnMemory.pointer.pointee.inkOwner = newValue }
    }
    private var strokeCount: Int {
        get { turnMemory.pointer.pointee.strokeCount }
        set { turnMemory.pointer.pointee.strokeCount = newValue }
    }
    private var flightLaunched: Bool {
        get { turnMemory.pointer.pointee.flightLaunched }
        set { turnMemory.pointer.pointee.flightLaunched = newValue }
    }
    private var screenNoticeShown: Bool {
        get { turnMemory.pointer.pointee.screenNoticeShown }
        set { turnMemory.pointer.pointee.screenNoticeShown = newValue }
    }
    private var stale: PointingStaleTarget? {
        get { turnMemory.pointer.pointee.stale }
        set { turnMemory.pointer.pointee.stale = newValue }
    }
    private var watchedQuartzPoint: CGPoint? {
        get { turnMemory.pointer.pointee.watchedQuartzPoint }
        set { turnMemory.pointer.pointee.watchedQuartzPoint = newValue }
    }
    private var staleWork: Task<Void, Never>? {
        get { turnMemory.pointer.pointee.staleWork }
        set { turnMemory.pointer.pointee.staleWork = newValue }
    }
    private var inkTrail: VisualInk { turnMemory.pointer.pointee.inkTrail }
    private var traceEmitted: Bool {
        get { turnMemory.pointer.pointee.traceEmitted }
        set { turnMemory.pointer.pointee.traceEmitted = newValue }
    }
    private var systemObservers: [NSObjectProtocol] {
        get { turnMemory.pointer.pointee.systemObservers }
        set { turnMemory.pointer.pointee.systemObservers = newValue }
    }
    private var insideSample: Bool {
        get { turnMemory.pointer.pointee.insideSample }
        set { turnMemory.pointer.pointee.insideSample = newValue }
    }

    private let services: Services
    private let inputs: Inputs
    private let marker: Marker
    private let prepare: () async -> [PointingProviderPath]
    private let recordAudio: (Double) -> Void

    init(explanation: ExplanationController, services: Services = Services(), inputs: Inputs? = nil, marker: Marker,
         prepare: @escaping () async -> [PointingProviderPath], recordAudio: @escaping (Double) -> Void = { _ in }) {
        self.explanation = explanation; self.services = services; self.marker = marker
        self.prepare = prepare; self.recordAudio = recordAudio
        self.inputs = inputs ?? Inputs(
            begin: { [weak explanation] in explanation?.beginListening() },
            finish: { [weak explanation] in explanation?.finishListening(attemptID: $0) },
            cancel: { [weak explanation] in explanation?.cancelListening(attemptID: $0) })
        explanation.overlayLevel = .screenSaver // above open menus
        explanation.onSpeechStart = { [weak self] in self?.speechStarted() }
        explanation.onReveal = { [weak self] scene in self?.revealed(scene, fallback: false) }
        explanation.onProposals = { [weak self] drafts in self?.handleLiveProposals(drafts) }
        explanation.onTurnEnded = { [weak self] error in self?.turnEnded(error) }
        explanation.onEmptyInput = { [weak self] in self?.emptyInput() }
        hotkey.onSignal = { [weak self] signal in self?.handle(signal) }
        textEntry.onSubmit = { [weak self] text in self?.submitText(text) }
        confirmationCard.onAccept = { [weak self] id in self?.acceptConfirmation(id) }
        confirmationCard.onDecline = { [weak self] id in self?.declineConfirmation(id) }
        explanation.onTranscriptFinal = { [weak self] in self?.mark(.transcriptFinal) }
        explanation.onRequestSent = { [weak self] in self?.mark(.requestSent) }
        explanation.onFirstValidBeat = { [weak self] in self?.mark(.firstValidBeat) }
        // A full-screen drawing panel is an AXGroup. Hide it for the hit test itself, or the
        // probe lands on the panel instead of the control underneath.
        PointingTargetProbe.prepareHitTest = { [weak self, weak explanation] in
            explanation?.beginHitTestPassThrough()
            if let self {
                self.turnMemory.pointer.pointee.hitTestHidInk = self.inkOwner
            }
            MarkOverlay.shared.hide()
        }
        PointingTargetProbe.finishHitTest = { [weak self, weak explanation] in
            explanation?.endHitTestPassThrough()
            if let self, self.turnMemory.pointer.pointee.hitTestHidInk {
                self.turnMemory.pointer.pointee.hitTestHidInk = false
                if self.inkOwner {
                    MarkOverlay.shared.show(capturingMouse: false)
                }
            }
        }
    }

    var state: PointingSession.State { session.state }
    /// Anything still running that should not be once the session is idle. Empty means clean.
    var leaks: [String] {
        var found: [String] = []
        if sampler != nil || mouseDragMonitor != nil { found.append("sampler timer") }
        if inkOwner || MarkOverlay.shared.capturesMouse { found.append("ink overlay") }
        if prepareTask != nil || captureTask != nil || work != nil || staleWork != nil { found.append("pending task") }
        if !dwellProbes.isEmpty { found.append("dwell probe") }
        if explanation.screenContext.isCapturing { found.append("capture in flight") }
        if explanation.overlayVisible { found.append("annotation overlay") }
        if explanation.microphone.state != .idle { found.append("microphone") }
        return found
    }
    var isEnabled: Bool { services.enabled() }

    func start() { guard services.enabled() else { return }; hotkey.start(); installSystemObservers() }
    func stop() {
        hotkey.stop()
        removeSystemObservers()
        textEntry.hide()
        confirmationCard.hide()
        clearSessionMemory()
        PointingTargetProbe.prepareHitTest = nil
        PointingTargetProbe.finishHitTest = nil
        let cancelID = attempt
        attempt = nil
        if let cancelID { inputs.cancel(cancelID) }
        halt(clearScreen: true)
        onPTTStateChanged?(false, false)
        _ = session.send(.failure("stopped")); _ = session.send(.cleanedUp)
    }

    // MARK: Signals (the real monitor and the self-test both call this)

    func handle(_ signal: PointingHotkeyMonitor.Signal) {
        ControllerTurn.enter()
        defer { ControllerTurn.leave() }
        switch signal {
        case .began: begin()
        case .ended: end()
        case .cancelled: cancelHold()
        case .escape: interrupt()
        case .doubleTapControl: openTextEntry()
        case .timedOut:
            onNotice?(.hint("The keys never reported being released, so Zeus sent what it heard."))
            end(event: .holdTimedOut)
        case .blocked(let message): onNotice?(.hint(message))
        }
    }

    // MARK: Hold

    private func begin() {
        guard services.enabled() else { return }
        // Another owner (show-me) already has the screen overlay: never arm both at once.
        if MarkOverlay.shared.capturesMouse, !inkOwner { return }
        let transition = session.send(.keyDown)
        guard transition.changed else { return } // A second hold while holding is a no-op.
        let generation = session.generation
        let barge = transition.effects.contains(.stopOutput)
        let freezeDrawing = barge && (transition.from == .speaking || explanation.phase == .speaking)
        if barge {
            metrics.stopLatency = 0
        }
        cancelTasks()
        confirmationCard.hide()
        trace = PointingTrace(); candidatesForTest = []; liveDwellTargets = []; admittedProposalsThisTurn = 0; strokeCount = 0
        metrics.releaseAt = nil; metrics.firstAudioAt = nil; metrics.flightStartAt = nil
        metrics.flightUsedFallback = false; metrics.lastFailure = nil
        flightLaunched = false
        beginSpans()
        if !freezeDrawing || !explanation.canInteract {
            explanation.ensureDesktopHistory()
        }
        explanation.preserveFrozenOverlayOnNextListen = freezeDrawing
        let beganID = inputs.begin()
        explanation.preserveFrozenOverlayOnNextListen = false
        guard let id = beganID else {
            fail("The microphone is busy. Try again in a moment.")
            return
        }
        attempt = id
        let explanationOwnsListen = (explanation.inputAttemptID == id)
        onPTTStateChanged?(true, true)
        let draw = services.drawWhileHeld()
        afterTurn { [weak self] in
            guard let self else { return }
            guard self.session.isCurrent(generation)
                || (self.session.generation == generation + 1 && self.session.state == .processing) else { return }
            ExplanationAudioArbitration.yieldToNewCapture()
            if freezeDrawing {
                // Pressing the keys again during speech stops speech and freezes the drawing on that frame.
                self.halt(clearScreen: false, resetPTT: false)
                if !explanationOwnsListen {
                    self.explanation.freezeSpeechAndKeepDrawing()
                }
                self.explanation.desktopTurn = nil
            } else {
                if barge {
                    self.halt(clearScreen: true, resetPTT: false)
                    if !explanationOwnsListen {
                        self.explanation.stop()
                    }
                    self.marker.idle()
                }
                self.explanation.hideDesktopOverlayForNewHold()
            }
            self.textEntry.hide()
            self.stopWatching()
            self.marker.listen()
            if draw { self.startInk() }
            self.startSampling()
            if !freezeDrawing { self.armCapture(generation: generation) }
            else {
                self.prepareTask = Task { @MainActor in
                    guard await ControllerTurn.waitUntilIdle() else { return [] }
                    return await self.prepare()
                }
            }
        }
    }

    private func armCapture(generation: Int) {
        prepareTask = Task { @MainActor in
            guard await ControllerTurn.waitUntilIdle() else { return [] }
            return await prepare()
        }
        captureTask = Task { @MainActor [weak self] in
            guard await ControllerTurn.waitUntilIdle(), let self else { return }
            await self.captureAtPointer(generation: generation)
        }
    }

    private func end(event: PointingSession.Event = .keyUp) {
        endInkStroke()
        let transition = session.send(event)
        guard transition.to == .processing, transition.from != .processing else { return }
        onPTTStateChanged?(false, false)
        let generation = session.generation
        metrics.releaseAt = services.now()
        let id = attempt
        afterTurn { [weak self] in
            guard let self, self.session.isCurrent(generation) else { return }
            self.stopSampling()
            self.stopInk()
            self.marker.think()
            self.work = Task { @MainActor [weak self] in
                guard await ControllerTurn.waitUntilIdle(), let self else { return }
                await self.finishTurn(generation: generation, attempt: id)
            }
        }
    }

    /// Not inlined, so a caller's read of `metrics` or `session` ends before this body runs,
    /// and this body's writes end before `releaseHold` calls out to AppKit or NSLog.
    @inline(never)
    private func cancelHold() {
        let transition = session.send(.spoiled)
        guard transition.changed else { return }
        let cancelID = attempt
        attempt = nil
        let line = sealedCancelLine(.cancelled)
        _ = session.send(.cleanedUp)
        let generation = session.generation
        afterTurn { [weak self] in
            guard let self else { return }
            guard self.session.isCurrent(generation) else {
                if let cancelID { self.inputs.cancel(cancelID) }
                return
            }
            self.releaseHold(line: line, cancelID: cancelID, clearScreen: true, stopExplanation: false, cancelScreen: false)
        }
    }

    /// Esc, or a stop request, while a turn is holding, processing, or speaking.
    @inline(never)
    func interrupt() {
        let transition = session.send(.escape)
        guard transition.changed else { return }
        let began = services.now()
        metrics.stopLatency = services.now() - began
        let cancelID = attempt
        attempt = nil
        let outcome: PointingTraceSpans.Outcome = transition.to == .cancelled ? .cancelled : .interrupted
        let line = sealedCancelLine(outcome)
        _ = session.send(.cleanedUp)
        let generation = session.generation
        afterTurn { [weak self] in
            guard let self else { return }
            guard self.session.isCurrent(generation) else {
                if let cancelID { self.inputs.cancel(cancelID) }
                return
            }
            self.releaseHold(line: line, cancelID: cancelID, clearScreen: false, stopExplanation: true, cancelScreen: true)
        }
    }

    /// Sleep, wake or a display change. A hold in progress is dropped without a request; a turn in
    /// flight is stopped; marks are hidden because the capture geometry is no longer valid.
    @inline(never)
    func systemInterrupt(_ event: PointingSession.Event) {
        let transition = session.send(event)
        let stopExplanation = transition.effects.contains(.stopOutput)
        let outcome: PointingTraceSpans.Outcome = transition.to == .interrupted ? .interrupted : .cancelled
        let cancelID = transition.changed ? attempt : nil
        let line = transition.changed ? sealedCancelLine(outcome) : nil
        if transition.changed {
            attempt = nil
            _ = session.send(.cleanedUp)
        }
        let generation = session.generation
        let changed = transition.changed
        let unchangedSystem = !changed && (event == .displaysChanged || event == .systemSleep || event == .systemWake)
        afterTurn { [weak self] in
            guard let self else { return }
            guard self.session.isCurrent(generation) else {
                if let cancelID { self.inputs.cancel(cancelID) }
                return
            }
            self.releaseSystem(line: line, cancelID: cancelID, stopExplanation: stopExplanation,
                               changed: changed, unchangedDisplay: unchangedSystem)
        }
    }

    private func installSystemObservers() {
        guard systemObservers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        systemObservers = [
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemInterrupt(.systemSleep) }
            },
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemInterrupt(.systemWake) }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemInterrupt(.displaysChanged) }
            },
        ]
    }

    private func removeSystemObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in systemObservers {
            workspace.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        systemObservers = []
    }

    // MARK: Trace spans

    private func mark(_ mark: PointingTraceSpans.Mark) {
        let now = services.now()
        metrics.spans.mark(mark, at: now)
    }

    private func beginSpans() {
        metrics.spans = PointingTraceSpans(); traceEmitted = false
        mark(.keyDown)
    }

    private func emitTrace(_ outcome: PointingTraceSpans.Outcome) {
        guard !traceEmitted, !metrics.spans.isEmpty else { return }
        traceEmitted = true
        let line = metrics.spans.line(outcome: outcome)
        let log = services.log
        log(line)
    }

    /// Writes the cancel mark and returns the trace line. No AppKit and no log, so the
    /// exclusive borrow of `metrics` ends before the caller reaches `releaseHold`.
    @inline(never)
    private func sealedCancelLine(_ outcome: PointingTraceSpans.Outcome) -> String? {
        let now = services.now()
        metrics.spans.mark(.cancelComplete, at: now)
        guard !traceEmitted, !metrics.spans.isEmpty else { return nil }
        traceEmitted = true
        return metrics.spans.line(outcome: outcome)
    }

    /// Call-outs for a cancel. Cleanup returns before the log, so a main-queue drain inside
    /// `NSLog` cannot observe a borrow that `halt` or `explanation.stop` still holds.
    @inline(never)
    private func releaseHold(line: String?, cancelID: UUID?, clearScreen: Bool, stopExplanation: Bool, cancelScreen: Bool) {
        performHoldCleanup(clearScreen: clearScreen, stopExplanation: stopExplanation, cancelScreen: cancelScreen)
        deliverCancel(line: line, cancelID: cancelID)
    }

    @inline(never)
    private func performHoldCleanup(clearScreen: Bool, stopExplanation: Bool, cancelScreen: Bool) {
        halt(clearScreen: clearScreen)
        if stopExplanation { explanation.stop() }
        if cancelScreen { explanation.screenContext.cancel() }
    }

    @inline(never)
    private func deliverCancel(line: String?, cancelID: UUID?) {
        if let cancelID { inputs.cancel(cancelID) }
        marker.idle()
        guard let line else { return }
        let log = services.log
        log(line)
    }

    @inline(never)
    private func releaseSystem(line: String?, cancelID: UUID?, stopExplanation: Bool, changed: Bool, unchangedDisplay: Bool) {
        hotkey.interruptGesture()
        textEntry.hide()
        guard changed else {
            if unchangedDisplay { stopWatching(); hideMarks() }
            return
        }
        performHoldCleanup(clearScreen: true, stopExplanation: stopExplanation, cancelScreen: false)
        deliverCancel(line: line, cancelID: cancelID)
    }

    private func fail(_ message: String) {
        let transition = session.send(.failure(message))
        guard transition.changed else { return }
        metrics.lastFailure = message
        let cancelID = attempt
        attempt = nil
        guard !traceEmitted, !metrics.spans.isEmpty else {
            _ = session.send(.cleanedUp)
            let generation = session.generation
            afterTurn { [weak self] in
                guard let self else { return }
                guard self.session.isCurrent(generation) else {
                    if let cancelID { self.inputs.cancel(cancelID) }
                    return
                }
                self.finishFailure(message: message, line: nil, cancelID: cancelID)
            }
            return
        }
        traceEmitted = true
        let line = metrics.spans.line(outcome: .failed)
        _ = session.send(.cleanedUp)
        let generation = session.generation
        afterTurn { [weak self] in
            guard let self else { return }
            guard self.session.isCurrent(generation) else {
                if let cancelID { self.inputs.cancel(cancelID) }
                return
            }
            self.finishFailure(message: message, line: line, cancelID: cancelID)
        }
    }

    private func finishFailure(message: String, line: String?, cancelID: UUID?) {
        halt(clearScreen: true)
        explanation.stop()
        if let cancelID { inputs.cancel(cancelID) }
        marker.idle()
        onPTTStateChanged?(false, false)
        onNotice?(.hint(message))
        if let line { services.log(line) }
    }

    private func halt(clearScreen: Bool, resetPTT: Bool = true) {
        // Drop the sampler and the capture task before any window call. Ordering a panel can
        // spin the run loop, and that must not start a capture while this turn is still tearing down.
        stopSampling()
        cancelTasks()
        stopInk()
        stopWatching()
        if let pendingID = confirmationCard.activeCardID {
            _ = actionTools.decline(pendingID)
            pendingURLConfirmations.removeValue(forKey: pendingID)
        }
        actionTools = PointingActionTools()
        pendingURLConfirmations.removeAll()
        awaitingGuidance = nil
        confirmationCard.hide()
        if resetPTT { onPTTStateChanged?(false, false) }
        explanation.desktopTurn = nil
        if clearScreen { explanation.screenContext.cancel(); explanation.screenContext.clear() }
    }

    private func cancelTasks() {
        prepareTask?.cancel(); prepareTask = nil
        captureTask?.cancel(); captureTask = nil
        work?.cancel(); work = nil
        staleWork?.cancel(); staleWork = nil
        for probe in dwellProbes { probe.cancel() }
        dwellProbes = []
        liveDwellTargets = []
    }

    // MARK: Capture and context

    private func displayUnderPointer() -> PointingDisplay? {
        let point = services.mouseLocation()
        return services.displays().first { $0.frame.contains(point) }
    }

    /// One store of the capture count, then return, so the following `await` cannot keep the borrow.
    @inline(never)
    private func noteCaptureAttempt() {
        var copy = metrics
        copy.captureAttempts += 1
        metrics = copy
    }

    /// One event-driven capture, only when the owner already granted Screen Recording.
    private func captureAtPointer(generation: Int) async {
        if Task.isCancelled { return }
        guard services.hasScreenPermission() else {
            if !screenNoticeShown {
                screenNoticeShown = true
                onNotice?(.permission("Zeus needs Screen Recording to point at things on your screen. Turn it on in System Settings, then hold the keys again. Pointing still works from what is under your pointer.",
                                      pane: "Privacy_ScreenCapture"))
            }
            return
        }
        screenNoticeShown = false
        guard session.isCurrent(generation) || session.state == .processing, let display = displayUnderPointer() else { return }
        noteCaptureAttempt()
        do {
            _ = try await explanation.screenContext.captureSelectedDisplay(display.id, lease: .renewing(max: 120))
            mark(.screenshotReady)
        } catch ExplanationScreenContextFailure.permissionRequired {
            onNotice?(.permission("Screen Recording was turned off. Turn it on in System Settings and try again.", pane: "Privacy_ScreenCapture"))
        } catch {
            // Cancelled, busy or unavailable: the turn continues without a screenshot.
        }
    }

    /// True when any probed control under the pointer is a password field. Refuses out loud without drawing or sending.
    private func refuseSecureTargetIfNeeded(candidates: [PointingTargetCandidate], cancelID: UUID?) -> Bool {
        let axCandidates = candidates.filter { $0.source != .pointerOnly && $0.source != .strokeBounds }
        guard !axCandidates.isEmpty, axCandidates.contains(where: \.isSecure) else { return false }
        let message = "That is a password field, so I won't look at it or act on it."
        prepareTask = nil
        captureTask = nil
        work = nil
        dwellProbes = []
        attempt = nil
        if let cancelID { inputs.cancel(cancelID) }
        halt(clearScreen: true)
        explanation.stop()
        marker.idle()
        onNotice?(.hint(message))
        say?(message)
        emitTrace(.cancelled)
        _ = session.send(.failure(message))
        _ = session.send(.cleanedUp)
        return true
    }

    private func finishTurn(generation: Int, attempt id: UUID?) async {
        let order = await prepareTask?.value ?? []
        guard session.isCurrent(generation) else { return }
        guard !order.isEmpty else {
            fail("Add an Anthropic, OpenAI or Any LLM key in Settings to use pointing.")
            return
        }
        await captureTask?.value
        guard session.isCurrent(generation) else { return }
        // A change during the hold dropped the lease: take one more capture, once.
        let screen = explanation.screenContext
        if services.hasScreenPermission(), screen.annotationContext == nil, !screen.isCapturing {
            await captureAtPointer(generation: generation)
            guard session.isCurrent(generation) else { return }
        }
        explanation.reduceMotion = Motion.reduced
        let turn = await buildTurn()
        guard session.isCurrent(generation) else { return }
        if refuseSecureTargetIfNeeded(candidates: turn.context.candidates, cancelID: id) { return }
        // The tasks have finished. Leaving the handles set reports a pending task after the turn.
        prepareTask = nil
        captureTask = nil
        work = nil
        dwellProbes = []
        guard let id else { return }
        explanation.desktopTurn = turn
        metrics.turns += 1; metrics.requestsSent += 1
        metrics.droppedSamples = trace.droppedSamples
        attempt = nil
        inputs.finish(id)
    }

    func buildTurn() async -> ExplanationController.PointingTurn {
        let screen = explanation.screenContext
        let capture = screen.annotationContext
        let snapshot = screen.snapshot.flatMap { $0.geometry.captureID == capture?.geometry.captureID ? $0 : nil }
        let displays = services.displays()
        let mapper = ScreenCoordinateMapper(displays: displays.map { DisplayMap(id: Int($0.id), frame: $0.frame, scale: $0.scale) })
        let release = services.mouseLocation()

        // Collect any live dwell probes started while the keys were held.
        for task in dwellProbes {
            let (pt, raw) = await task.value
            if let raw { liveDwellTargets.append((pt, raw)) }
        }
        dwellProbes = []

        // Every probed point with where it came from and when (seconds from the first sample).
        let origin = trace.samples.first?.time ?? 0
        var points: [(point: CGPoint, source: PointingTargetCandidate.Source, time: Double)] = []
        if let first = trace.samples.first { points.append((CGPoint(x: first.x, y: first.y), .axHitTest, 0)) }
        for dwell in trace.dwells.prefix(3) {
            points.append((CGPoint(x: dwell.at.x, y: dwell.at.y), .axDwell, max(0, dwell.at.time - origin)))
        }
        points.append((release, .axHitTest, max(0, (trace.samples.last?.time ?? origin) - origin)))

        let cachedDwells = liveDwellTargets
        let probe = services.probe
        let raws: [PointingRawTarget?] = await withTaskGroup(of: (Int, PointingRawTarget?).self) { group in
            for (index, entry) in points.enumerated() {
                if entry.source == .axDwell,
                   let hit = cachedDwells.first(where: { hypot($0.point.x - entry.point.x, $0.point.y - entry.point.y) <= PointingTrace.dwellRadius }) {
                    group.addTask { (index, hit.target) }
                    continue
                }
                guard let quartz = mapper.convert(entry.point, from: .screen, to: .ax, context: MapContext()) else { continue }
                group.addTask { (index, await probe(quartz)) }
            }
            var out = [PointingRawTarget?](repeating: nil, count: points.count)
            for await (index, raw) in group { out[index] = raw }
            return out
        }

        var candidates: [PointingTargetCandidate] = []
        /// The id of `candidate`, or of the identical one already listed. nil when the list is full.
        func add(_ candidate: PointingTargetCandidate) -> String? {
            if let same = candidates.first(where: { $0.role == candidate.role && $0.label == candidate.label && $0.imageRect == candidate.imageRect }) {
                return same.id
            }
            guard candidates.count < PointingContext.maxCandidates else { return nil }
            candidates.append(candidate)
            return candidate.id
        }
        var evidence: [PointingDeixis.Evidence] = []
        for (index, raw) in raws.enumerated() {
            guard let raw else { continue }
            let rect = capture.flatMap {
                PointingGeometry.imageRect(fromAX: raw.axFrame, mapper: mapper, geometry: $0.geometry, display: $0.currentDisplay)
            }
            let id = add(PointingTargetCandidate(id: "t\(candidates.count)", role: raw.role, subrole: raw.subrole, label: raw.label,
                                                 imageRect: rect, isSecure: raw.isSecure, source: points[index].source))
            if let id, !raw.isSecure { evidence.append(.init(time: points[index].time, candidateID: id)) }
        }
        // Drawn strokes: the best element a stroke circles or underlines, else the region it encloses.
        if let capture {
            let strokes = PointingContext.imageStrokes(trace: trace, geometry: capture.geometry, display: capture.currentDisplay)
            let resolution = PointingStrokeTargeting.resolve(strokes: strokes, candidates: candidates,
                                                             imageSize: capture.geometry.imageSize)
            candidates = resolution.candidates
            for stroke in strokes {
                if let id = resolution.assignments[stroke.id] { evidence.append(.init(time: stroke.time, candidateID: id)) }
            }
        }
        // Apps with no Accessibility tree (canvas, games): a small pointer-centered target still lets
        // the model ring what the user pointed at.
        if let capture, !candidates.contains(where: { $0.source != .pointerOnly && $0.imageRect != nil }),
           let center = capture.geometry.imagePoint(fromGlobal: .init(x: release.x, y: release.y), current: capture.currentDisplay) {
            let size = capture.geometry.imageSize
            let half = 24.0
            let x = max(0, min(size.width - 2 * half, center.x - half)), y = max(0, min(size.height - 2 * half, center.y - half))
            if let id = add(PointingTargetCandidate(id: "t\(candidates.count)", role: "pointer",
                                                    imageRect: .init(x: x, y: y, width: 2 * half, height: 2 * half),
                                                    source: .pointerOnly)) {
                evidence.append(.init(time: points.last?.time ?? 0, candidateID: id))
            }
        }
        candidatesForTest = candidates
        let context = PointingContext.make(trace: trace, candidates: candidates, geometry: capture?.geometry,
                                           display: capture?.currentDisplay, frontmostBundleID: services.frontmostBundleID())
        // The words are not known yet (speech is transcribed after release). `submit()` runs this on them.
        let known = Set(candidates.map(\.id)), seen = evidence
        let resolver: @Sendable (String) -> [PointingContext.Deixis] = { transcript in
            PointingDeixis.resolve(words: PointingDeixis.words(in: transcript), evidence: seen, validIDs: known)
        }
        let inputFrame = await services.focusedInput()
        let inputArea = inputFrame.flatMap { mapper.convert($0, from: .ax, to: .screen, context: MapContext()) }
        let deliveredSnapshot = services.sendScreenshot() ? snapshot : nil
        rememberTurnSnapshotIfOptedIn(deliveredSnapshot)
        return .init(context: context, snapshot: deliveredSnapshot,
                     displayID: capture?.currentDisplay.displayID ?? displays.first(where: { $0.frame.contains(release) })?.id,
                     inputArea: inputArea, pointer: release, resolveDeixis: resolver)
    }

    // MARK: Pointer samples and ink

    private func startSampling() {
        stopSampling()
        sampler = PointingTimers.repeating(every: 1.0 / 30) { [weak self] in self?.sample() }
        mouseDragMonitor = PointingTimers.observeMouseDrag(
            onDrag: { [weak self] point in self?.ink(.leftMouseDragged, point) },
            onUp: { [weak self] point in self?.ink(.leftMouseUp, point) }
        )
    }

    private func stopSampling() {
        sampler?.invalidate(); sampler = nil
        if let monitor = mouseDragMonitor {
            NSEvent.removeMonitor(monitor)
            mouseDragMonitor = nil
        }
    }

    /// One pointer reading while the keys are held. Also the injection point for the self-test.
    /// The pointer path itself is the ink: hovering draws, a pause starts a new shape, and nothing
    /// here takes the mouse, so clicks and focus stay with the app underneath.
    func sample(at point: CGPoint? = nil) {
        guard !insideSample else { return }
        insideSample = true
        defer { insideSample = false }
        guard session.state == .listening || session.state == .drawing else { return }
        if metrics.spans.times[.firstMic] == nil, explanation.microphone.state == .listening { mark(.firstMic) }
        let location = point ?? services.mouseLocation()
        let now = services.now()
        guard location.x.isFinite, location.y.isFinite, now.isFinite else { return }
        let display = services.displays().first { $0.frame.contains(location) }?.id ?? 0
        let step = inkTrail.add(location, at: now)
        if step == .began {
            endTraceStroke()
            trace.beginStroke(id: "s\(strokeCount)"); strokeCount += 1
            _ = session.send(.strokeBegan)
        }
        if let dwell = trace.add(PointerSample(time: now, x: location.x, y: location.y, displayID: display)),
           dwellProbes.count < 3,
           let quartz = quartzPoint(fromScreen: CGPoint(x: dwell.at.x, y: dwell.at.y)) {
            let dwellPoint = CGPoint(x: dwell.at.x, y: dwell.at.y)
            let probe = services.probe
            dwellProbes.append(Task { @MainActor in (dwellPoint, await probe(quartz)) })
        }
        if inkOwner {
            let painted = step != .dropped ? inkTrail.smoothed : nil
            let generation = session.generation
            afterTurn { [weak self] in
                guard let self, self.inkOwner, self.session.isCurrent(generation) else { return }
                MarkModel.shared.pointerMarker = location
                if let painted { MarkModel.shared.strokes = painted }
            }
        }
    }

    private func endTraceStroke() {
        guard trace.isDrawing else { return }
        trace.endStroke()
        _ = session.send(.strokeEnded)
    }

    private func endInkStroke() {
        inkTrail.endStroke()
        endTraceStroke()
    }

    private func startInk() {
        guard !MarkOverlay.shared.capturesMouse else { return }
        inkOwner = true
        inkTrail.reset()
        MarkModel.shared.strokes = []
        MarkModel.shared.inkColor = PointingInkColor.current()
        MarkModel.shared.pointerMarker = services.mouseLocation()
        // Click-through on purpose: the overlay never takes mouse events, so the app under the
        // pointer keeps focus and receives every click and drag while the keys are held.
        MarkOverlay.shared.show(capturingMouse: false)
    }

    private func stopInk() {
        guard inkOwner else { return }
        inkOwner = false
        MarkOverlay.shared.hide()
        MarkModel.shared.strokes = []
        MarkModel.shared.inkColor = nil
        MarkModel.shared.pointerMarker = nil
        inkTrail.reset()
    }

    /// Test seam for the self-test: a synthetic press, drag and release become pointer samples.
    func ink(_ type: NSEvent.EventType, _ point: CGPoint) {
        switch type {
        case .leftMouseDown: endInkStroke(); sample(at: point)
        case .leftMouseDragged: sample(at: point)
        case .leftMouseUp: sample(at: point); endInkStroke()
        default: break
        }
    }

    // MARK: Typed question (double Control)

    /// Opens the typed-question box near the pointer. Only when the owner turned it on and no hold is active.
    private func openTextEntry() {
        guard services.enabled(), services.textEntryEnabled() else { return }
        guard session.state != .listening, session.state != .drawing else { return }
        textEntry.show(near: services.mouseLocation())
    }

    /// A typed question: the same turn as a spoken one, with no microphone and no ink. Also the test seam.
    func submitText(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard services.enabled(), !text.isEmpty, text.utf8.count <= 4096 else { return }
        let transition = session.send(.keyDown)
        guard transition.changed else { return }
        if transition.effects.contains(.stopOutput) {
            let began = services.now()
            halt(clearScreen: true)
            explanation.stop()
            metrics.stopLatency = services.now() - began
            marker.idle()
        }
        explanation.prepareDesktopSession()
        explanation.desktopTurn = nil
        explanation.screenContext.clear()
        cancelTasks()
        textEntry.hide(); stopWatching()
        trace = PointingTrace(); candidatesForTest = []; admittedProposalsThisTurn = 0; strokeCount = 0
        metrics.releaseAt = nil; metrics.firstAudioAt = nil; metrics.flightStartAt = nil
        metrics.flightUsedFallback = false; metrics.stopLatency = nil; metrics.lastFailure = nil
        flightLaunched = false; attempt = nil
        beginSpans(); mark(.transcriptFinal)
        // Nothing was spoken: go straight from the key-down to processing.
        let processing = session.send(.keyUp)
        guard processing.to == .processing else { return }
        let generation = session.generation
        metrics.releaseAt = services.now()
        marker.think()
        prepareTask = Task { @MainActor in
            guard await ControllerTurn.waitUntilIdle() else { return [] }
            return await prepare()
        }
        captureTask = Task { @MainActor [weak self] in
            guard await ControllerTurn.waitUntilIdle(), let self else { return }
            await self.captureAtPointer(generation: generation)
        }
        work = Task { @MainActor [weak self] in
            guard await ControllerTurn.waitUntilIdle(), let self else { return }
            await self.finishTextTurn(generation: generation, text: text)
        }
    }

    private func finishTextTurn(generation: Int, text: String) async {
        let order = await prepareTask?.value ?? []
        guard session.isCurrent(generation) else { return }
        guard !order.isEmpty else {
            fail("Add an Anthropic, OpenAI or Any LLM key in Settings to use pointing.")
            return
        }
        await captureTask?.value
        guard session.isCurrent(generation) else { return }
        explanation.reduceMotion = Motion.reduced
        let turn = await buildTurn()
        guard session.isCurrent(generation) else { return }
        if refuseSecureTargetIfNeeded(candidates: turn.context.candidates, cancelID: nil) { return }
        explanation.desktopTurn = turn
        explanation.draft = text
        metrics.turns += 1; metrics.requestsSent += 1
        // The tasks have finished. Leaving the handles set reports a pending task after the turn.
        prepareTask = nil
        captureTask = nil
        work = nil
        dwellProbes = []
        explanation.submit()
        // `submit()` consumes the turn only when it can run; a leftover means it did not.
        if explanation.desktopTurn != nil {
            explanation.desktopTurn = nil
            fail("Zeus could not start that question. Try again.")
        }
    }

    // MARK: Stale targets

    private func quartzPoint(fromScreen point: CGPoint) -> CGPoint? {
        let mapper = ScreenCoordinateMapper(displays: services.displays().map { DisplayMap(id: Int($0.id), frame: $0.frame, scale: $0.scale) })
        return mapper.convert(point, from: .screen, to: .ax, context: MapContext())
    }

    /// Starts watching the control a mark was placed on. `global` is the ring centre in AppKit points.
    private func startWatching(atGlobal global: CGPoint) {
        guard !watcher.isWatching, let quartz = quartzPoint(fromScreen: global) else { return }
        let frame = watcher.start(atQuartzPoint: quartz) { [weak self] event in self?.targetEvent(event) }
        guard let frame else { return }
        watchedQuartzPoint = quartz
        stale = PointingStaleTarget(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
    }

    private func stopWatching() {
        staleWork?.cancel(); staleWork = nil
        watcher.stop(); stale = nil; watchedQuartzPoint = nil
    }

    /// Per-beat drift check: a re-read of the target frame, more than 2 pt of drift marks it stale.
    private func beatTick() {
        guard stale?.isFresh == true else { return }
        guard let frame = watcher.currentFrame() else { targetEvent(.destroyed); return }
        targetEvent(.observed(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height))
    }

    /// An AXObserver notification or a beat read. Also the injection point for tests.
    func targetEvent(_ event: PointingStaleTarget.Event) {
        guard var current = stale else { return }
        let action = current.send(event)
        stale = current
        switch action {
        case .none, .showMark: break
        case .hideAndReResolve:
            hideMarks()
            reResolve()
        case .ask(let message):
            hideMarks()
            onNotice?(.hint(message))
            say?(message)
        }
    }

    /// Hides every capture-space mark. The overlay needs the capture identity, so dropping it hides them.
    private func hideMarks() {
        explanation.screenContext.cancel()
        explanation.screenContext.clear()
    }

    /// Looks once at the tracked control (or original point), hides the stale marks, and says aloud
    /// that the window moved and to hold the keys and ask again.
    private func reResolve() {
        guard let quartz = watchedQuartzPoint else { return }
        let movedFrame = watcher.currentFrame()
        let probe = services.probe
        staleWork?.cancel()
        staleWork = Task { [weak self] in
            let raw = await probe(quartz)
            guard !Task.isCancelled, let self, var current = self.stale else { return }
            if let movedFrame {
                _ = current.send(.resolved(x: movedFrame.minX, y: movedFrame.minY, width: movedFrame.width, height: movedFrame.height))
                self.stale = current
                let message = "The window moved. Hold the keys and ask again."
                self.onNotice?(.hint(message))
                self.say?(message)
            } else if let raw {
                _ = current.send(.resolved(x: raw.axFrame.minX, y: raw.axFrame.minY, width: raw.axFrame.width, height: raw.axFrame.height))
                self.stale = current
                let message = "The window moved. Hold the keys and ask again."
                self.onNotice?(.hint(message))
                self.say?(message)
            } else {
                let action = current.send(.resolveFailed)
                self.stale = current
                if case .ask(let message) = action {
                    self.onNotice?(.hint(message))
                    self.say?(message)
                }
            }
            self.staleWork = nil
        }
    }

    // MARK: Turn hooks

    private func speechStarted() {
        guard session.state == .processing else { return }
        _ = session.send(.firstPlaybackStart)
        mark(.firstAudio)
        metrics.firstAudioAt = services.now()
        if let release = metrics.releaseAt { recordAudio(services.now() - release) }
    }

    /// The flight starts when a ring is admitted by real playback, which is never before first audio.
    /// Later beats that reveal additional rings append those steps to the active guide plan.
    private func revealed(_ scene: ExplanationScene, fallback: Bool) {
        mark(.firstVisual)
        beatTick()
        guard let capture = explanation.screenContext.annotationContext else { return }
        let marks = scene.objects.values.filter { $0.space == .capture && $0.captureID == capture.geometry.captureID }
        let rings = marks.filter { $0.geometry.kind == .ring }.sorted { $0.id < $1.id }
        guard !rings.isEmpty else { return }
        let labels = marks.filter { $0.geometry.kind == .label }.sorted { $0.id < $1.id }
        let defaultCaption = PointerGuideCaptionSplit.boltText(labels.first?.text ?? "Here") ?? "Here"

        var builtItems: [(id: String, bolt: CGPoint, ring: CGRect, caption: String)] = []
        for (idx, ring) in rings.enumerated() {
            guard let global = capture.geometry.globalPoint(fromImage: .init(x: ring.transform.position.x, y: ring.transform.position.y),
                                                            current: capture.currentDisplay),
                  let mapped = capture.geometry.globalRing(center: ring.transform.position, radius: ring.geometry.radius ?? 22,
                                                           current: capture.currentDisplay) else { continue }
            let rawCaption = ring.text ?? (idx < labels.count ? labels[idx].text : nil) ?? defaultCaption
            let caption = PointerGuideCaptionSplit.boltText(rawCaption) ?? defaultCaption
            let bolt = CGPoint(x: global.x, y: global.y)
            let rect = CGRect(x: mapped.x, y: mapped.y, width: mapped.width, height: mapped.height)
            builtItems.append((id: ring.id, bolt: bolt, ring: rect, caption: caption))
        }
        guard let first = builtItems.first else { return }

        if !flightLaunched {
            startWatching(atGlobal: first.bolt)
            if marker.flight(first.bolt, first.caption) {
                flightLaunched = true
                metrics.flightStartAt = services.now()
                metrics.flightUsedFallback = fallback
                admitLiveGuide(items: builtItems)
            }
        } else if session.state == .guiding,
                  let plan = PointerGuideAdmission.steps(builtItems, reduceMotion: explanation.reduceMotion) {
            session.appendGuideSteps(plan.steps)
        }
    }

    private func handleLiveProposals(_ drafts: [PointingProposalDraft]) {
        let candidates = candidatesForTest.map {
            PointingProposalCandidate(id: $0.id, isSecure: $0.isSecure, label: $0.label ?? "")
        }
        let focusedSecure = services.isFocusedSecure() || candidatesForTest.contains { $0.isSecure }
        let decisions = performProposals(drafts, candidates: candidates, focusedSecure: focusedSecure, sink: actionSink)
        admittedProposalsThisTurn += decisions.filter {
            if case .refused = $0 { return false }
            return true
        }.count
        if case .confirming(let card) = actionTools.phase {
            confirmationCard.show(card, near: services.mouseLocation())
        } else if showNextPendingURLConfirmation() {
            return
        } else if case .refused(let refusal) = actionTools.phase {
            onNotice?(.hint(refusal.explanation))
            if refusal.reason == .secureField { say?(refusal.explanation) }
        }
    }

    @discardableResult
    private func showNextPendingURLConfirmation() -> Bool {
        guard let nextID = pendingURLConfirmations.keys.sorted().first,
              let pendingURL = pendingURLConfirmations[nextID] else { return false }
        confirmationCard.showURLConfirmation(
            id: nextID,
            host: pendingURL.host,
            summary: pendingURL.summary,
            near: services.mouseLocation()
        )
        return true
    }

    private func acceptConfirmation(_ id: String) {
        if let pending = pendingURLConfirmations.removeValue(forKey: id) {
            if services.openURL(pending.url) {
                onNotice?(.hint("Opened \(pending.host)."))
            } else {
                onNotice?(.hint("Could not open \(pending.host)."))
            }
            _ = showNextPendingURLConfirmation()
            return
        }
        let wasClipboard: Bool
        if case .confirming(let card) = actionTools.phase, card.id == id, card.kind == .writeClipboard {
            wasClipboard = true
        } else {
            wasClipboard = false
        }
        let focusedSecure = services.isFocusedSecure() || candidatesForTest.contains { $0.isSecure }
        let phase = actionTools.accept(id, focusedFieldIsSecure: focusedSecure, sink: actionSink)
        switch phase {
        case .indicated(let indicator) where indicator.state == .done:
            if wasClipboard && canUndoClipboard {
                onNotice?(.hint("\(indicator.summary) (Undo copy available in Zeus menu.)"))
            } else {
                onNotice?(.hint(indicator.summary))
            }
        case .refused(let refusal):
            onNotice?(.hint(refusal.explanation))
            if refusal.reason == .secureField { say?(refusal.explanation) }
        default:
            break
        }
        _ = showNextPendingURLConfirmation()
    }

    private func declineConfirmation(_ id: String) {
        if pendingURLConfirmations.removeValue(forKey: id) != nil {
            onNotice?(.hint("Link cancelled."))
            _ = showNextPendingURLConfirmation()
            return
        }
        _ = actionTools.decline(id)
        _ = showNextPendingURLConfirmation()
    }

    /// The allowlist runs first. A refusal does not insert, copy, or open an app.
    @discardableResult
    func performProposals(_ drafts: [PointingProposalDraft], candidates: [PointingProposalCandidate],
                          focusedSecure: Bool, sink: any PointingActionSink) -> [PointingProposalDecision] {
        let decisions = PointingProposalGate.decide(
            drafts, candidates: candidates, focusedFieldIsSecure: focusedSecure, admittedThisTurn: admittedProposalsThisTurn)
        for decision in decisions {
            _ = actionTools.offer(decision, sink: sink)
            switch decision {
            case .guide(let proposal):
                awaitingGuidance = (tool: proposal.tool, summary: proposal.summary)
                onNotice?(.hint(proposal.summary))
            case .proceed(let proposal, _) where proposal.tool == .openApp:
                if let bundle = proposal.arguments["bundleID"] {
                    let opened = services.openBundle(bundle)
                    onNotice?(.hint(opened ? "Opened \(proposal.summary)." : "Could not open \(proposal.summary)."))
                }
            case .askHost(let proposal, let host):
                if proposal.tool == .openURL, !host.isEmpty,
                   let raw = proposal.arguments["url"],
                   let url = URL(string: raw),
                   url.scheme?.lowercased() == "https",
                   url.user == nil,
                   url.password == nil {
                    pendingURLConfirmations[proposal.id] = (url: url, host: host, summary: proposal.summary)
                }
            default:
                break
            }
        }
        return decisions
    }

    var canUndoClipboard: Bool { actionSink.previousClipboard != nil }

    @discardableResult
    func undoClipboardWrite() -> Bool {
        guard actionSink.undoClipboard() else { return false }
        onNotice?(.hint("Restored previous clipboard."))
        return true
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        explanation.applyScreenSharePolicy(visibleInShare: visibleInShare)
        confirmationCard.applyScreenSharePolicy(visibleInShare: visibleInShare)
    }

    func setSessionMemoryEnabled(_ enabled: Bool) {
        var memory = turnMemory.pointer.pointee.sessionMemory
        if enabled {
            memory.enable()
        } else {
            memory.disable()
            turnMemory.pointer.pointee.activeMemorySessionID = nil
        }
        turnMemory.pointer.pointee.sessionMemory = memory
    }

    func clearSessionMemory() {
        var memory = turnMemory.pointer.pointee.sessionMemory
        memory.quit()
        turnMemory.pointer.pointee.activeMemorySessionID = nil
        turnMemory.pointer.pointee.sessionMemory = memory
    }

    func sessionMemoryListing(now: Date = Date()) -> PointingSessionMemory.Listing {
        var memory = turnMemory.pointer.pointee.sessionMemory
        let listing = memory.list(at: now)
        turnMemory.pointer.pointee.sessionMemory = memory
        return listing
    }

    private func rememberTurnSnapshotIfOptedIn(_ snapshot: ExplanationScreenSnapshot?) {
        let optedIn = services.memoryEnabled()
        var memory = turnMemory.pointer.pointee.sessionMemory
        guard optedIn else {
            if memory.enabled {
                memory.disable()
                turnMemory.pointer.pointee.activeMemorySessionID = nil
                turnMemory.pointer.pointee.sessionMemory = memory
            }
            return
        }
        if !memory.enabled { memory.enable() }
        let now = Date()
        let sessionID: UUID
        if let active = turnMemory.pointer.pointee.activeMemorySessionID {
            sessionID = active
        } else {
            let fresh = UUID()
            _ = memory.beginSession(id: fresh, at: now)
            turnMemory.pointer.pointee.activeMemorySessionID = fresh
            sessionID = fresh
        }
        if let data = snapshot?.jpegData, !data.isEmpty {
            _ = memory.rememberSnapshot(id: UUID(), bytes: data, sessionID: sessionID, at: now)
        }
        turnMemory.pointer.pointee.sessionMemory = memory
    }

    private var pendingURLConfirmations: [String: (url: URL, host: String, summary: String)] {
        get { turnMemory.pointer.pointee.pendingURLConfirmations }
        set { turnMemory.pointer.pointee.pendingURLConfirmations = newValue }
    }

    private var awaitingGuidance: (tool: PointingProposal.Tool, summary: String)? {
        get { turnMemory.pointer.pointee.awaitingGuidance }
        set { turnMemory.pointer.pointee.awaitingGuidance = newValue }
    }

    /// A click on the admitted ring moves to the next step. A miss stays on this step.
    /// Returns true when a guide is up, so the companion does not treat the click as a dismissal.
    @discardableResult
    func guideClick(at screen: CGPoint) -> Bool {
        guard session.state == .guiding, session.guide != nil else { return false }
        let transition = session.guideClick(at: PointerGuidePoint(x: screen.x, y: screen.y))
        if transition.effects.contains(.showGuideStep), let step = session.guide?.current {
            if awaitingGuidance?.tool == .awaitClick { awaitingGuidance = nil }
            let caption = PointerGuideCaptionSplit.boltText(step.caption) ?? "Here"
            _ = marker.flight(CGPoint(x: step.bolt.x, y: step.bolt.y), caption)
        } else if transition.to == .idle {
            awaitingGuidance = nil
            marker.idle()
        }
        return true
    }

    /// Called when the companion finishes holding a guide target and begins its return flight, so `.guiding`
    /// never remains latched for single-step highlights while preserving active multi-step walkthroughs.
    func guideReturnedHome() {
        guard session.state == .guiding else { return }
        if let guide = session.guide, guide.steps.count > 1, guide.index < guide.steps.count {
            return
        }
        _ = session.send(.turnCompleted)
    }

    private func admitLiveGuide(items: [(id: String, bolt: CGPoint, ring: CGRect, caption: String)]) {
        // Captions-only turns never play audio, so they are still processing when the ring appears.
        if session.state == .processing { _ = session.send(.firstPlaybackStart) }
        guard session.state == .speaking else { return }
        guard let plan = PointerGuideAdmission.steps(items, reduceMotion: explanation.reduceMotion) else { return }
        _ = session.admitGuide(plan)
    }

    /// Test seams for exercising stale target moves, live proposals, confirmation decline, and multi-beat guides.
    func armStaleTargetForTest(axFrame: CGRect, quartzPoint: CGPoint) {
        watchedQuartzPoint = quartzPoint
        stale = PointingStaleTarget(x: axFrame.minX, y: axFrame.minY, width: axFrame.width, height: axFrame.height)
    }

    func handleLiveProposalsForTest(_ drafts: [PointingProposalDraft]) {
        handleLiveProposals(drafts)
    }

    func acceptConfirmationForTest(_ id: String) {
        acceptConfirmation(id)
    }

    func declineConfirmationForTest(_ id: String) {
        declineConfirmation(id)
    }

    func revealSceneForTest(_ scene: ExplanationScene, fallback: Bool = false) {
        revealed(scene, fallback: fallback)
    }

    var activeGuidePlanForTest: PointerGuidePlan? { session.guide }

    private func turnEnded(_ error: Error?) {
        if let error {
            _ = error
            fail(explanation.problem ?? "The pointing answer could not be completed.")
            return
        }
        // Speech finished (or captions only). If the flight never left, send it now.
        if !flightLaunched, let scene = explanation.scene { revealed(scene, fallback: true) }
        if !flightLaunched { marker.idle() }
        if session.state != .guiding { _ = session.send(.turnCompleted) }
        _ = GuidancePrivacyLog.entry(
            eventID: "pointing-turn-\(metrics.turns)",
            durationMs: max(0, Int(((metrics.firstAudioAt ?? services.now()) - (metrics.releaseAt ?? services.now())) * 1000)),
            count: metrics.turns,
            category: "pointing",
            body: "completed",
            droppedFrames: metrics.droppedSamples
        )
        emitTrace(.completed)
    }

    private func emptyInput() {
        guard session.state == .processing || session.state == .listening else { return }
        let reason = explanation.problem
        _ = session.send(.emptyTranscript)
        halt(clearScreen: true)
        attempt = nil
        marker.idle()
        if let reason { onNotice?(.hint(reason)) }
        emitTrace(.empty)
        _ = session.send(.cleanedUp)
    }
}

/// Settings and menu bridge for RAM-only `PointingSessionMemory` and clipboard undo.
@MainActor
enum PointingSessionMemoryBridge {
    static var setEnabled: (Bool) -> Void = { _ in }
    static var clear: () -> Void = {}
    static var summary: () -> String = { "No in-memory pointing snapshots." }
    static var canUndoClipboard: () -> Bool = { false }
    static var undoClipboard: () -> Bool = { false }
}
