import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
import Vision
import ZeusCore

enum DesktopExecutorError: Error, LocalizedError, Equatable {
    case cancelled
    case busy
    case tookControl
    case targetChanged
    case noEffectRepeat
    case waitingForNewScreen
    case unconfirmedNativeButton
    case pointerOutsideDisplay
    case accessibilityMissing
    case physicalPointerDisabled
    case screenPermissionMissing
    case secureFieldBlocked
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .cancelled: "Cancelled."
        case .busy: "Paused · Another action is pending."
        case .tookControl: "Paused · You took control."
        case .targetChanged: "Paused · The target changed. Ask again."
        case .noEffectRepeat: "Paused · That action had no visible effect."
        case .waitingForNewScreen: "Paused · Waiting for a new screen."
        case .unconfirmedNativeButton: "Paused · Could not confirm this button. No second click was sent."
        case .pointerOutsideDisplay: "Pointer outside the primary display."
        case .accessibilityMissing: "Allow Accessibility in Settings to control apps."
        case .physicalPointerDisabled: "Move the system pointer is off in Settings > Privacy, so Zeus cannot warp or click with CGEvent."
        case .screenPermissionMissing: "Allow Screen Recording in System Settings to capture or inspect your screen."
        case .secureFieldBlocked: "Stopped before typing into a password or secure field."
        case .unsupported(let msg): msg
        }
    }
}

/// Safe native macOS desktop execution engine implementing OpenSky's safety invariants:
/// - Monotonic epoch cancellation across all async awaits.
/// - Event-based user takeover monitoring (a listen-only tap: pointer move over the limit, click, or a key outside Zeus).
/// - Visual patch verification (240x108 crop for clicks, full frame for non-clicks) before and after review.
/// - Headless native `AXPress` first for center-button clicks; `PhysicalPointerSettings` gated for raw pointer clicks.
/// - Post-action visual change verification (single 120 ms resample, skips remaining steps if unchanged).
@MainActor
final class DesktopCopilotExecutor {
    static let shared = DesktopCopilotExecutor()

    struct ExecutionOutput: Equatable, Sendable {
        var feedback: String
        var unverified: Bool
    }

    private(set) var epoch: UInt64 = 0
    private(set) var isExecuting = false
    private(set) var guardState = DesktopActionGuardState()

    /// A new observation starts. The guard is only ever changed through the executor, never from outside it.
    func beginGuardObservation() { guardState.beginObservation() }

    /// The step ran and the screen was compared; returns the guard's feedback for the model.
    func recordGuardAfter(step: DesktopActionStep, screenChanged: Bool, hasMoreSteps: Bool) -> String? {
        guardState.recordAfter(step: step, screenChanged: screenChanged, hasMoreSteps: hasMoreSteps)
    }
    var localSession = DesktopLocalCommandSession()

    /// Optional callback invoked when user takeover fires while waiting for a model.
    var onTakeover: (() -> Void)?
    /// Optional hooks for parking/restoring the floating Copilot bar so it never blocks clicks or screenshots.
    var onParkWindowIfCovering: ((DesktopPoint?) -> Bool)?
    var onRestoreParkedWindow: (() -> Void)?
    var isBarFocused: (() -> Bool)?
    /// Optional hook to temporarily suspend global Escape while sending `escape` to the target app.
    var onSuspendEscapeShortcut: ((Bool) -> Void)?

    /// Test seams for deterministic app tests without touching TCC, UserDefaults, or displays.
    var frameCaptureOverride: (@MainActor () async -> FrameSnapshot?)?
    var accessibilityTrustedOverride: (() -> Bool)?
    var screenPermissionOverride: (() -> Bool)?
    var physicalPointerEnabledOverride: (() -> Bool)?

    /// Frames, Accessibility, input, time and the model. `SystemDesktopHost` is the real machine, tests and
    /// the bench swap in `SyntheticDesktop`. The overrides above still win where a test sets them.
    private(set) var host: any DesktopHost = SystemDesktopHost()
    private var frameSessionIsOpen = false
    #if DEBUG
    /// Test seam, compiled out of release builds: nothing shipped can swap the host.
    func testingInstallHost(_ newHost: any DesktopHost) {
        host = newHost
        frameSessionIsOpen = false
        wireFrameStreamIdleStop()
    }
    #endif

    init() { wireFrameStreamIdleStop() }

    /// The idle timeout stops the stream: what was observed through it is forgotten with it.
    private func wireFrameStreamIdleStop() {
        host.setFrameStreamIdleStopHandler { [weak self] in self?.forgetObservationAfterIdleStop() }
    }

    func forgetObservationAfterIdleStop() {
        cachedObservation = nil
        freshFrameCache = nil
        observationIsStale = false
    }
    /// Frame reads, encodes, decodes, input posts and focus changes since the last reset. Read by the bench.
    /// `screenshots` counts every read of a frame from the host (a stream read or a one-shot capture), and
    /// `actionPathFrameReads` the ones made inside a step. JPEG encodes happen on frames, possibly on another
    /// thread, so they are tallied apart and folded in here.
    var counters: DesktopRunCounters {
        get {
            var merged = storedCounters
            merged.jpegEncodes += jpegEncodeTally.value - jpegEncodesAlreadyCounted
            return merged
        }
        set {
            storedCounters = newValue
            jpegEncodesAlreadyCounted = jpegEncodeTally.value
        }
    }
    private var storedCounters = DesktopRunCounters()
    let jpegEncodeTally = DesktopEncodeTally()
    private var jpegEncodesAlreadyCounted = 0

    var cachedObservation: (frame: FrameSnapshot, mappedControls: [DesktopMappedControl]?)?
    /// True once an action has run since `cachedObservation` was taken: its frame shows the screen as it WAS, so
    /// it is not a baseline for the next step. Its display bounds and the step's own state stay useful.
    var observationIsStale = false
    var freshFrameCache: FrameSnapshot?
    /// The listen-only takeover monitor while it is armed (waiting for a model, between steps).
    var takeoverMonitor: DesktopTakeoverMonitor?
    /// The pointer poll that stands in for the event tap when the tap cannot start.
    var takeoverPollTask: Task<Void, Never>?
    var lastSyntheticKeyUptime: TimeInterval = 0
    /// Whether the person took control, or stopped the run. A takeover latches until `resumeAfterTakeover()` or a
    /// new request, so a live tool call right after it cannot quietly carry on.
    var takeoverState: DesktopTakeoverState = .none
    var onTakeoverStateChange: ((DesktopTakeoverState) -> Void)?
    /// Told when `execute` starts and ends, so Escape works for a live tool call with no agent run around it.
    var onExecutingChanged: ((Bool) -> Void)?
    /// True while the last `execute` ran without the event tap: only the pointer and key checks protected it.
    var executionProtectionReduced = false


    var isAccessibilityTrusted: Bool {
        accessibilityTrustedOverride?() ?? AXIsProcessTrusted()
    }

    var hasScreenPermission: Bool {
        screenPermissionOverride?() ?? CGPreflightScreenCaptureAccess()
    }

    var isPhysicalPointerEnabled: Bool {
        physicalPointerEnabledOverride?() ?? PhysicalPointerSettings.enabled
    }

    static func nowMs() -> Double {
        ProcessInfo.processInfo.systemUptime * 1000.0
    }

    static func quartzBounds(for appKitFrame: CGRect) -> DesktopRect {
        let mainHeight = Double(NSScreen.screens.first?.frame.height ?? 900)
        return DesktopRect(
            x: Double(appKitFrame.minX),
            y: mainHeight - Double(appKitFrame.maxY),
            width: Double(appKitFrame.width),
            height: Double(appKitFrame.height)
        )
    }

    static func primaryDisplayBounds() -> DesktopRect {
        guard let screen = NSScreen.screens.first ?? NSScreen.main else {
            return DesktopRect(x: 0, y: 0, width: 1440, height: 900)
        }
        return quartzBounds(for: screen.frame)
    }

    static func screenMatching(bounds: DesktopRect) -> NSScreen? {
        for screen in NSScreen.screens {
            let q = quartzBounds(for: screen.frame)
            if abs(q.x - bounds.x) < 2 && abs(q.y - bounds.y) < 2
                && abs(q.width - bounds.width) < 2 && abs(q.height - bounds.height) < 2 {
                return screen
            }
        }
        return NSScreen.screens.first ?? NSScreen.main
    }

    static func currentQuartzPointer() -> DesktopPoint {
        let appKit = NSEvent.mouseLocation
        let mainHeight = Double(NSScreen.screens.first?.frame.height ?? 900)
        return DesktopPoint(x: Double(appKit.x), y: mainHeight - Double(appKit.y))
    }

    func userRecentlyTyped(window: TimeInterval = 0.032) -> Bool {
        let secs = host.secondsSinceLastKeyDown()
        guard secs.isFinite, secs < window else { return false }
        let eventUptime = host.nowMs() / 1000.0 - secs
        return eventUptime > lastSyntheticKeyUptime + 0.010
    }

    // MARK: - Lifecycle & Takeover Monitoring

    func cancel() {
        epoch &+= 1
        // A held mouse button never outlives a cancel, a stop or a takeover.
        releaseHeldButtons()
        disarmTakeoverMonitor()
        DesktopActionReviewController.shared.cancelActive()
        // Not a reset: the world model survives the run boundary and is reused only while it is still fresh.
        host.accessibilityCancelInFlight()
        DesktopOverlayMarksController.shared.clear()
        guardState.reset()
        cachedObservation = nil
        freshFrameCache = nil
        noteFrameStream(.sessionEnd)
    }

    /// Ends a run: the guard and the baseline frame never outlive it, so the next run cannot meet
    /// "Waiting for a new screen" or a stale crop. Unlike `cancel()` it leaves a review in flight alone.
    /// It also ends the frame-stream session, so the stream stops 10 s later (it is held for the whole run).
    func finishRun() {
        guardState.reset()
        cachedObservation = nil
        freshFrameCache = nil
        noteFrameStream(.sessionEnd)
    }

    #if DEBUG
    /// Test seam: seeds a stale guard as a previous run would have left it. Not compiled into release builds.
    func testingSeedGuardState(_ state: DesktopActionGuardState) {
        guardState = state
    }
    #endif

    /// True while a baseline observation or fresh frame is held (test seam for the end-of-run reset).
    var hasObservationState: Bool { cachedObservation != nil || freshFrameCache != nil }

    func resetSession() {
        localSession.reset()
        cancel()
        beginUserRun()
    }

    // MARK: - Frame Stream Lifecycle

    /// Tells the stream what the executor is doing. A test that supplies its own frames never touches a stream.
    func noteFrameStream(_ event: DesktopFrameStreamLifecycle.Event) {
        guard frameCaptureOverride == nil else { return }
        // Only a session that was routed can end: a local command's end-of-run reset says nothing to the stream.
        if event == .sessionStart { frameSessionIsOpen = true }
        if event == .sessionEnd {
            guard frameSessionIsOpen else { return }
            frameSessionIsOpen = false
        }
        host.frameStreamNote(event)
    }

    /// Brings the stream back after a review card closed and waits for its first frame. `false` when it could not
    /// come back: the recheck then reads one frame through the host instead.
    func ensureFrameStreamAfterReview() async -> Bool {
        guard frameCaptureOverride == nil else { return false }
        return await host.ensureFrameStream()
    }

    /// The frame-stream position and the clock at the instant an input goes out. Settling counts from here.
    struct InputStamp {
        var mark: DesktopFrameMark
        var atMs: Double
    }

    func inputStamp() -> InputStamp { InputStamp(mark: host.frameStreamMark(), atMs: host.nowMs()) }

    // MARK: - Batch Execution

    func execute(
        steps rawSteps: [DesktopActionStep],
        localOnly: Bool = false,
        onStatus: ((String) -> Void)? = nil
    ) async throws -> ExecutionOutput {
        // A takeover also cancels the run, so whichever check notices first, the caller hears "took control".
        do {
            return try await executeSteps(rawSteps, localOnly: localOnly, onStatus: onStatus)
        } catch DesktopExecutorError.cancelled {
            if case .tookControl = takeoverState { throw DesktopExecutorError.tookControl }
            throw DesktopExecutorError.cancelled
        }
    }

    private func executeSteps(
        _ rawSteps: [DesktopActionStep],
        localOnly: Bool,
        onStatus: ((String) -> Void)?
    ) async throws -> ExecutionOutput {
        let steps = try DesktopActionValidator.validate(rawSteps)
        // The review floor lives here too, so no caller can skip review for a step that needs it.
        let localOnly = localOnly && DesktopReviewFloor.runsWithoutReview(steps: steps)
        guard !isExecuting, !DesktopActionReviewController.shared.isReviewing else {
            throw DesktopExecutorError.busy
        }
        // A takeover stays until the person resumes or asks again, and a stop stays until the person asks
        // again: a tool call that arrives late never clears either (`beginUserRun` is the only reset).
        if case .tookControl = takeoverState { throw DesktopExecutorError.tookControl }
        if takeoverState == .stopped { throw DesktopExecutorError.cancelled }
        isExecuting = true
        onExecutingChanged?(true)
        // The tagged event tap stays armed until `execute` ends, however it ends (the review card aside).
        armExecutionMonitor()
        if !localOnly { localSession.reset() }
        let token = epoch
        if !localOnly { noteFrameStream(.runStarted) }
        defer {
            disarmTakeoverMonitor()
            isExecuting = false
            onExecutingChanged?(false)
            if !localOnly { noteFrameStream(.runEnded) }
            onRestoreParkedWindow?()
        }

        let bounds = cachedObservation?.frame.displayBounds ?? Self.primaryDisplayBounds()
        let mode = DesktopCopilotSettings.shared.pointerTolerance
        let slow = DesktopCopilotSettings.shared.slowerMouseMovement
        var lastPointer = host.pointerLocation()
        var feedbackParts: [String] = []

        func checkTakeover(rebaselineAfterReview: Bool = false) throws {
            if token != epoch || Task.isCancelled { throw DesktopExecutorError.cancelled }
            try throwIfStopped()
            let current = host.pointerLocation()
            if rebaselineAfterReview { lastPointer = current }
            let reason: DesktopTakeoverReason? = if DesktopPointerTolerance.movedDuringAction(mode: mode, expected: lastPointer, current: current) {
                .pointerMoved
            } else if (isBarFocused?() ?? false) || userRecentlyTyped() {
                .key
            } else {
                nil
            }
            if let reason {
                // Same path as the monitor: kill flag, state, stop_ack and the callback, then the throw.
                handleTakeover(reason: reason)
                throw DesktopExecutorError.tookControl
            }
        }

        for (index, rawStep) in steps.enumerated() {
            var step = rawStep
            if token != epoch || Task.isCancelled { throw DesktopExecutorError.cancelled }
            try throwIfStopped()
            counters.steps += 1
            let screenshotsAtStepStart = counters.screenshots
            defer { if counters.screenshots == screenshotsAtStepStart { counters.screenlessSteps += 1 } }
            // A press changes the app without a notification: the map before it is stale. Posted input notes itself
            // in `postInput`, so every event the poster sends is covered, not only the ones a step counts.
            var inputMayHaveChangedApp = false
            defer { if inputMayHaveChangedApp { host.noteSyntheticInput() } }

            let isPointerInput = step.action.isClick || step.action == .scroll
            if !step.action.isOverlayMark && step.action != .open && step.action != .record {
                try checkTakeover()
            }
            onStatus?(executionProtectionReduced ? "\(step.action.statusVerb) · \(Self.reducedProtectionNote)" : step.action.statusVerb)

            // Model clicks omitting x/y freeze current pointer position before approval UI moves the cursor.
            if !localOnly && step.action.isClick && step.x == nil {
                guard let normalized = DesktopCoordinateSpace.normalizedPoint(screen: lastPointer, in: bounds) else {
                    throw DesktopExecutorError.pointerOutsideDisplay
                }
                step.x = normalized.x
                step.y = normalized.y
            }

            // Pre-action guard, approval, visual patch check & direct AXPress.
            var matchedTarget: DesktopControlTarget?
            var pressedHeadless = false
            // Where the stream was, and when, as the input went out: settling and verification look for changes
            // after it. Taken again right before each real input.
            var input = inputStamp()
            var recheckBaseline: FrameSnapshot?
            // A chained step has no observed frame to compare against (the last step's verdict made it stale):
            // the stream frame as the input goes out is the baseline, so a flash that goes back reads as no change.
            var baselineAtInput: FrameSnapshot?
            if !localOnly, step.action.isMutating, observationIsStale || cachedObservation == nil, host.frameStreamDeliversEvents {
                baselineAtInput = await capturePrimaryFrame(actionPath: true, near: cachedObservation.flatMap { Self.targetPoint(for: step, bounds: $0.frame.displayBounds) })
            }
            var observedIdentity = DesktopTargetIdentity()
            var streamAvailable = true

            if !localOnly {
                let mappedControls: [DesktopMappedControl]
                if step.action.isClick, step.x != nil, let obs = cachedObservation {
                    if let existing = obs.mappedControls {
                        mappedControls = existing
                    } else if isAccessibilityTrusted {
                        let snap = await host.accessibilitySnapshot()
                        VoiceLatency.shared.mark(.axSnapshot)
                        mappedControls = DesktopControlMap.build(snapshot: snap, bounds: bounds)
                        cachedObservation = (obs.frame, mappedControls)
                    } else {
                        mappedControls = []
                    }
                } else {
                    mappedControls = []
                }
                var hitItem: DesktopMappedControl? = (step.action.isClick && step.x != nil && step.y != nil)
                    ? DesktopControlMap.hit(mappedControls, x: step.x!, y: step.y!)
                    : nil
                // A miss on a map that may have come from the cache is not proof that nothing is there: the app can
                // have added a control without saying so. Walk once more and look again, before treating it as bare.
                if hitItem == nil, let x = step.x, let y = step.y, step.action.isClick, isAccessibilityTrusted {
                    host.accessibilityInvalidate()
                    let snap = await host.accessibilitySnapshot()
                    VoiceLatency.shared.mark(.axSnapshot)
                    guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                    let fresh = DesktopControlMap.build(snapshot: snap, bounds: bounds)
                    if let obs = cachedObservation { cachedObservation = (obs.frame, fresh) }
                    hitItem = DesktopControlMap.hit(fresh, x: x, y: y)
                }
                // The cached map can name a control that has since changed. Confirm it live before the guard and the
                // review card use it; on a mismatch re-walk once, then refuse.
                if let item = hitItem, let x = step.x, let y = step.y {
                    hitItem = try await freshHit(item, x: x, y: y, bounds: bounds, token: token)
                }

                if let blockReason = guardState.checkBefore(step: step, item: hitItem) {
                    if blockReason.contains("Waiting for a new screen") {
                        throw DesktopExecutorError.waitingForNewScreen
                    }
                    throw DesktopExecutorError.noEffectRepeat
                }

                let needsReview = DesktopReviewFloor.needsReview(step)
                if step.action.isClick || needsReview {
                    try checkTakeover()
                    // Who owns the target at the start of the step, to compare at the recheck.
                    observedIdentity = targetIdentity(for: step, bounds: bounds)
                    let baseline: FrameSnapshot?
                    if let existing = cachedObservation?.frame, !observationIsStale {
                        baseline = existing
                    } else {
                        let fresh = await capturePrimaryFrame()
                        if let fresh {
                            cachedObservation = (fresh, nil)
                            observationIsStale = false
                        }
                        baseline = fresh
                    }
                    guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                    guard let baseline else { throw DesktopExecutorError.targetChanged }
                    recheckBaseline = baseline

                    if needsReview {
                        let reviewReq = Self.makeReviewRequest(step: step, controlName: hitItem?.name, frame: baseline)
                        VoiceLatency.shared.mark(.reviewShown)
                        // Nothing is captured while the card is open: the stream stops now and comes back after.
                        noteFrameStream(.reviewOpened)
                        // The person's click or key on the card is an answer, not a takeover.
                        disarmTakeoverMonitor()
                        let allowed = await DesktopActionReviewController.shared.requestApproval(reviewReq)
                        noteFrameStream(.reviewClosed)
                        VoiceLatency.shared.mark(.reviewAnswered)
                        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                        guard allowed else { throw DesktopExecutorError.cancelled }
                        try throwIfStopped()
                        armExecutionMonitor(ignoringEventsBeforeMs: host.nowMs())
                        // The card's windows are never in a frame, so no pause is needed for the screen to repaint:
                        // bring the stream back and wait for its first frame instead.
                        streamAvailable = await ensureFrameStreamAfterReview()
                        try checkTakeover(rebaselineAfterReview: true)
                    }

                    // G5: the target must still look and belong the way the user approved it.
                    try await recheckTarget(step: step, baseline: baseline, observed: observedIdentity, streamAvailable: streamAvailable, token: token)
                    try checkTakeover()
                    matchedTarget = hitItem?.target

                    if let hitItem, DesktopActionGuardPolicy.isCenterButton(step: step, item: hitItem) {
                        input = inputStamp()
                        let pressOK = try await performHeadlessAXPress(
                            target: hitItem.target,
                            expectedPointer: lastPointer,
                            mode: mode,
                            token: token
                        )
                        if !pressOK {
                            throw DesktopExecutorError.unconfirmedNativeButton
                        }
                        pressedHeadless = true
                        inputMayHaveChangedApp = true
                        VoiceLatency.shared.mark(.inputPosted)
                    }
                }
            }

            if pressedHeadless {
                if let fb = try await verifyAfterStep(step: step, localOnly: localOnly, hasMore: index < steps.count - 1, token: token, since: input.mark, inputAtMs: input.atMs, baselineAtInput: baselineAtInput, pressedControl: matchedTarget),
                   !fb.isEmpty {
                    feedbackParts.append(fb)
                }
                if guardState.unverified { break }
                continue
            }

            // Overlay marks (label / box / line)
            if step.action.isOverlayMark {
                DesktopOverlayMarksController.shared.show(mark: step, on: Self.screenMatching(bounds: bounds))
                continue
            }

            // Copy region to clipboard
            if step.action == .copyRegion {
                guard let frame = await capturePrimaryFrame(actionPath: true) else {
                    throw DesktopExecutorError.screenPermissionMissing
                }
                try checkTakeover()
                let crop = DesktopCoordinateSpace.pixelCropRect(
                    x: step.x ?? 0, y: step.y ?? 0, w: step.w ?? 1000, h: step.h ?? 1000,
                    imageWidth: frame.width, imageHeight: frame.height
                )
                let rect = CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)
                guard let cropped = frame.cgImage.cropping(to: rect),
                      let png = Self.encodePNG(cropped) else {
                    throw DesktopExecutorError.unsupported("Could not crop screen region.")
                }
                let board = NSPasteboard.general
                board.clearContents()
                board.setData(png, forType: .png)
                feedbackParts.append("Screenshot copied")
                continue
            }

            // Record silent video (1-15 s)
            if step.action == .record {
                guard hasScreenPermission else { throw DesktopExecutorError.screenPermissionMissing }
                let duration = step.seconds ?? 3
                let savedURL = try await recordSilentClip(seconds: duration, token: token)
                feedbackParts.append("Saved \(savedURL.lastPathComponent)")
                continue
            }

            // Open allowlisted app or standard folder
            if step.action == .open {
                try throwIfStopped()
                input = inputStamp()
                try await openAppOrFolder(step.text ?? "")
                inputMayHaveChangedApp = true
                counters.focusChanges += 1
                VoiceLatency.shared.mark(.inputPosted)
                if let fb = try await verifyAfterStep(step: step, localOnly: localOnly, hasMore: index < steps.count - 1, token: token, since: input.mark, inputAtMs: input.atMs, baselineAtInput: baselineAtInput, pressedControl: matchedTarget),
                   !fb.isEmpty {
                    feedbackParts.append(fb)
                }
                if guardState.unverified { break }
                continue
            }

            // Wait 400 ms
            if step.action == .wait {
                await host.sleep(milliseconds: 400)
                guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                continue
            }

            // Remaining actions require Accessibility permission.
            guard isAccessibilityTrusted else {
                throw DesktopExecutorError.accessibilityMissing
            }

            // Drag: press at the start, move to the end, release. The button is let go on every way out.
            if step.action == .drag {
                guard isPhysicalPointerEnabled else { throw DesktopExecutorError.physicalPointerDisabled }
                input = inputStamp()
                lastPointer = try await performDrag(step: step, bounds: bounds, slow: slow) { expected in
                    lastPointer = expected
                    try checkTakeover()
                }
            }

            // Pointer movement (move / click / scroll with coordinates).
            // Never warp the cursor when PhysicalPointerSettings.enabled is off: move/click fail closed,
            // while scroll falls back to scrolling at the current cursor position.
            if let nx = step.x, let ny = step.y, (step.action == .move || isPointerInput) {
                if step.action == .move || step.action.isClick {
                    guard isPhysicalPointerEnabled else {
                        throw DesktopExecutorError.physicalPointerDisabled
                    }
                }
                if isPhysicalPointerEnabled {
                    let targetPt = DesktopCoordinateSpace.screenPoint(normalizedX: nx, normalizedY: ny, in: bounds)
                    let startPt = lastPointer
                    let frames = slow ? 16 : 1
                    let movedAt = inputStamp()
                    for i in 1...frames {
                        try checkTakeover()
                        let t = Double(i) / Double(frames)
                        let nextPt = DesktopPoint(
                            x: (startPt.x + (targetPt.x - startPt.x) * t).rounded(),
                            y: (startPt.y + (targetPt.y - startPt.y) * t).rounded()
                        )
                        lastPointer = nextPt
                        try postInput(.mouseMove(to: nextPt))
                        if frames > 1 { await host.sleep(milliseconds: 12) }
                    }
                    if step.action.isClick {
                        // Still a fixed wait: nothing fires when an app has no hover feedback to repaint.
                        await host.sleep(milliseconds: 15)
                        try checkTakeover()
                        // The hover highlight the pointer just caused is part of how the target looks now: the
                        // click-time recheck compares against the screen as it is with the pointer there.
                        if !localOnly, let before = recheckBaseline {
                            recheckBaseline = try await baselineAfterPointerMove(step: step, before: before, streamAvailable: streamAvailable, movedAt: (movedAt.mark, movedAt.atMs), token: token)
                        }
                    }
                }
            }

            if isPointerInput {
                if onParkWindowIfCovering?(lastPointer) == true {
                    await host.sleep(milliseconds: 35)
                    try checkTakeover()
                }
            }

            if step.action.isClick {
                guard isPhysicalPointerEnabled else {
                    throw DesktopExecutorError.physicalPointerDisabled
                }
                if !localOnly {
                    if let matchedTarget {
                        let stillMatched = await host.accessibilityStillMatches(matchedTarget)
                        guard stillMatched else { throw DesktopExecutorError.targetChanged }
                    }
                    // G5: the pointer has moved and the bar has parked since the approval-time check. Recheck the
                    // patch, the frontmost app and the focused element right before the raw click.
                    if let recheckBaseline {
                        try await recheckTarget(step: step, baseline: recheckBaseline, observed: observedIdentity, streamAvailable: streamAvailable, token: token)
                    }
                    try checkTakeover()
                }
                input = inputStamp()
                try postInput(.click(
                    at: lastPointer,
                    rightButton: step.action == .rightClick,
                    clickCount: step.action == .doubleClick ? 2 : 1
                ))
            } else if step.action == .scroll {
                try checkTakeover()
                let dy = step.dy ?? 600
                input = inputStamp()
                try postInput(.scroll(dy: dy))
            } else if step.action == .press {
                let chordText = step.text ?? ""
                let sendingEscape = chordText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "escape"
                if sendingEscape { onSuspendEscapeShortcut?(true) }
                input = inputStamp()
                do {
                    try postInput(.chord(chordText))
                    lastSyntheticKeyUptime = host.nowMs() / 1000.0
                } catch {
                    if sendingEscape { onSuspendEscapeShortcut?(false) }
                    throw error
                }
                if sendingEscape {
                    await host.sleep(milliseconds: 40)
                    onSuspendEscapeShortcut?(false)
                }
            } else if step.action == .type {
                if host.focusedElementIsSecure() {
                    throw DesktopExecutorError.secureFieldBlocked
                }
                input = inputStamp()
                try await typeText(step.text ?? "") { try checkTakeover() }
            }

            VoiceLatency.shared.mark(.inputPosted)
            if let fb = try await verifyAfterStep(step: step, localOnly: localOnly, hasMore: index < steps.count - 1, token: token, since: input.mark, inputAtMs: input.atMs, baselineAtInput: baselineAtInput, pressedControl: matchedTarget),
               !fb.isEmpty {
                feedbackParts.append(fb)
            }
            if guardState.unverified { break }
        }

        return ExecutionOutput(
            feedback: feedbackParts.joined(separator: " "),
            unverified: guardState.unverified
        )
    }

    /// Re-validates the control a click lands on against the live app. A match returns it unchanged. A mismatch
    /// re-walks once and looks at the same point again: a control that now matches live is returned (with its fresh
    /// name), anything else is refused, so a stale cached name never reaches the review card.
    private func freshHit(_ item: DesktopMappedControl, x: Double, y: Double, bounds: DesktopRect, token: UInt64) async throws -> DesktopMappedControl {
        if await host.accessibilityStillMatches(item.target) { return item }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        guard isAccessibilityTrusted else { throw DesktopExecutorError.targetChanged }
        let snap = await host.accessibilitySnapshot()
        VoiceLatency.shared.mark(.axSnapshot)
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        let mapped = DesktopControlMap.build(snapshot: snap, bounds: bounds)
        if let obs = cachedObservation { cachedObservation = (obs.frame, mapped) }
        guard let again = DesktopControlMap.hit(mapped, x: x, y: y),
              await host.accessibilityStillMatches(again.target) else {
            throw DesktopExecutorError.targetChanged
        }
        return again
    }
}
