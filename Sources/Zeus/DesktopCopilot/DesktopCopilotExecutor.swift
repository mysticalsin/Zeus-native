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
/// - 45 ms user takeover monitoring (pointer tolerance + gamepad drift + keyboard + bar focus).
/// - Visual patch verification (240x108 crop for clicks, full frame for non-clicks) before and after review.
/// - Headless native `AXPress` first for center-button clicks; `PhysicalPointerSettings` gated for raw pointer clicks.
/// - Post-action visual change verification (single 120 ms resample, skips remaining steps if unchanged).
@MainActor
final class DesktopCopilotExecutor {
    static let shared = DesktopCopilotExecutor()

    struct FrameSnapshot: @unchecked Sendable {
        let jpegData: Data
        let cgImage: CGImage
        let width: Int
        let height: Int
        let capturedAtMs: Double
        let displayBounds: DesktopRect
    }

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
    #if DEBUG
    /// Test seam, compiled out of release builds: nothing shipped can swap the host.
    func testingInstallHost(_ newHost: any DesktopHost) { host = newHost }
    #endif
    /// Wraps the current host in a decorator that forwards to it (the Live cursor tap). The decorator is built from
    /// the host it wraps, so it can observe and pace calls but never replaces the machine underneath. Returns the
    /// host that was wrapped; hand the decorator to `removeHostDecorator` to undo.
    func installHostDecorator(_ make: (any DesktopHost) -> any DesktopHost) -> any DesktopHost {
        let wrapped = host
        host = make(wrapped)
        return wrapped
    }

    /// Takes the decorator off again, wherever it sits in the chain, and puts back what it wraps right now (its own
    /// `wrappedHost`, never a host remembered from install time, which goes stale when something below it changes).
    /// The outermost host is swapped back; a decorator buried under a later one is unlinked from the one above it by
    /// identity. Either way it ends up out of the chain, never left installed and killed.
    func removeHostDecorator(_ decorator: any DesktopHostDecorating) {
        let wrapped = decorator.wrappedHost
        if host === decorator {
            host = wrapped
            return
        }
        var link: any DesktopHost = host
        while let decorating = link as? any DesktopHostDecorating {
            if decorating.wrappedHost === decorator {
                decorating.wrappedHost = wrapped
                return
            }
            link = decorating.wrappedHost
        }
    }

    /// Whether `candidate` is anywhere in the host chain.
    func hostChainContains(_ candidate: any DesktopHost) -> Bool {
        var link: any DesktopHost = host
        while true {
            if link === candidate { return true }
            guard let decorating = link as? any DesktopHostDecorating else { return false }
            link = decorating.wrappedHost
        }
    }

    /// Captures, encodes, decodes, input posts and focus changes since the last reset. Read by the bench.
    var counters = DesktopRunCounters()

    var cachedObservation: (frame: FrameSnapshot, mappedControls: [DesktopMappedControl]?)?
    var freshFrameCache: FrameSnapshot?
    private var takeoverTask: Task<Void, Never>?
    private var lastSyntheticKeyUptime: TimeInterval = 0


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

    func userRecentlyTyped() -> Bool {
        let secs = host.secondsSinceLastKeyDown()
        guard secs.isFinite, secs < 0.032 else { return false }
        let eventUptime = host.nowMs() / 1000.0 - secs
        return eventUptime > lastSyntheticKeyUptime + 0.010
    }

    // MARK: - Lifecycle & Takeover Monitoring

    func cancel() {
        epoch &+= 1
        disarmTakeoverMonitor()
        DesktopActionReviewController.shared.cancelActive()
        // Not a reset: the world model survives the run boundary and is reused only while it is still fresh.
        host.accessibilityCancelInFlight()
        DesktopOverlayMarksController.shared.clear()
        guardState.reset()
        cachedObservation = nil
        freshFrameCache = nil
    }

    /// Ends a run: the guard and the baseline frame never outlive it, so the next run cannot meet
    /// "Waiting for a new screen" or a stale crop. Unlike `cancel()` it leaves a review in flight alone.
    func finishRun() {
        guardState.reset()
        cachedObservation = nil
        freshFrameCache = nil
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
    }

    func armTakeoverMonitor() {
        disarmTakeoverMonitor()
        let mode = DesktopCopilotSettings.shared.pointerTolerance
        let token = epoch
        takeoverTask = Task { @MainActor [weak self] in
            var watcher = DesktopMovementWatcher(mode: mode)
            while !Task.isCancelled {
                guard let self, self.epoch == token else { return }
                let point = self.host.pointerLocation()
                let tookOver = watcher.observe(point: point, nowMs: Self.nowMs())
                    || self.userRecentlyTyped()
                    || (self.isBarFocused?() ?? false)
                if tookOver {
                    VoiceLatency.shared.mark(.stopRequested)
                    self.disarmTakeoverMonitor()
                    self.onTakeover?()
                    return
                }
                try? await Task.sleep(for: .milliseconds(45))
            }
        }
    }

    func disarmTakeoverMonitor() {
        takeoverTask?.cancel()
        takeoverTask = nil
    }


    // MARK: - Batch Execution

    func execute(
        steps rawSteps: [DesktopActionStep],
        localOnly: Bool = false,
        onStatus: ((String) -> Void)? = nil
    ) async throws -> ExecutionOutput {
        let steps = try DesktopActionValidator.validate(rawSteps)
        // The review floor lives here too, so no caller can skip review for a step that needs it.
        let localOnly = localOnly && DesktopActionGuardPolicy.runsWithoutReview(steps: steps)
        guard !isExecuting, !DesktopActionReviewController.shared.isReviewing else {
            throw DesktopExecutorError.busy
        }
        isExecuting = true
        disarmTakeoverMonitor()
        if !localOnly { localSession.reset() }
        let token = epoch
        defer {
            isExecuting = false
            onRestoreParkedWindow?()
        }

        let bounds = cachedObservation?.frame.displayBounds ?? Self.primaryDisplayBounds()
        let mode = DesktopCopilotSettings.shared.pointerTolerance
        let slow = DesktopCopilotSettings.shared.slowerMouseMovement
        var lastPointer = host.pointerLocation()
        var feedbackParts: [String] = []

        func checkTakeover(rebaselineAfterReview: Bool = false) throws {
            if token != epoch || Task.isCancelled { throw DesktopExecutorError.cancelled }
            let current = host.pointerLocation()
            if rebaselineAfterReview { lastPointer = current }
            if DesktopPointerTolerance.movedDuringAction(mode: mode, expected: lastPointer, current: current)
                || (isBarFocused?() ?? false)
                || userRecentlyTyped() {
                VoiceLatency.shared.mark(.stopRequested)
                throw DesktopExecutorError.tookControl
            }
        }

        for (index, rawStep) in steps.enumerated() {
            var step = rawStep
            if token != epoch || Task.isCancelled { throw DesktopExecutorError.cancelled }
            counters.steps += 1
            let screenshotsAtStepStart = counters.screenshots
            defer { if counters.screenshots == screenshotsAtStepStart { counters.screenlessSteps += 1 } }
            // Any input Zeus posted (or a press) changes the app without a notification: the map before it is stale.
            let postsAtStepStart = counters.hidPosts
            var inputMayHaveChangedApp = false
            defer { if inputMayHaveChangedApp || counters.hidPosts != postsAtStepStart { host.noteSyntheticInput() } }

            let isPointerInput = step.action.isClick || step.action == .scroll
            if !step.action.isOverlayMark && step.action != .open && step.action != .record {
                try checkTakeover()
            }
            onStatus?(step.action.statusVerb)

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

                let needsReview = DesktopActionGuardPolicy.needsReview(step)
                if step.action.isClick || needsReview {
                    try checkTakeover()
                    let baseline: FrameSnapshot?
                    if let existing = cachedObservation?.frame {
                        baseline = existing
                    } else {
                        let fresh = await capturePrimaryFrame()
                        if let fresh { cachedObservation = (fresh, nil) }
                        baseline = fresh
                    }
                    guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                    guard let baseline else { throw DesktopExecutorError.targetChanged }

                    if needsReview {
                        let reviewReq = Self.makeReviewRequest(step: step, controlName: hitItem?.name, frame: baseline)
                        VoiceLatency.shared.mark(.reviewShown)
                        let allowed = await DesktopActionReviewController.shared.requestApproval(reviewReq)
                        VoiceLatency.shared.mark(.reviewAnswered)
                        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                        guard allowed else { throw DesktopExecutorError.cancelled }
                        await host.sleep(milliseconds: 85)
                        try checkTakeover(rebaselineAfterReview: true)
                    }

                    guard let nowFrame = await capturePrimaryFrame() else {
                        throw DesktopExecutorError.targetChanged
                    }
                    guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                    guard Self.patchMatches(old: baseline, current: nowFrame, step: step) else {
                        throw DesktopExecutorError.targetChanged
                    }
                    try checkTakeover()
                    matchedTarget = hitItem?.target

                    if let hitItem, DesktopActionGuardPolicy.isCenterButton(step: step, item: hitItem) {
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
                await host.sleep(milliseconds: 55)
                VoiceLatency.shared.mark(.settleDone)
                if let fb = try await verifyAfterStep(step: step, localOnly: localOnly, hasMore: index < steps.count - 1, token: token),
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
                guard let frame = await capturePrimaryFrame() else {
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
                try await openAppOrFolder(step.text ?? "")
                inputMayHaveChangedApp = true
                counters.focusChanges += 1
                VoiceLatency.shared.mark(.inputPosted)
                if !localOnly { await host.sleep(milliseconds: 220) }
                VoiceLatency.shared.mark(.settleDone)
                if let fb = try await verifyAfterStep(step: step, localOnly: localOnly, hasMore: index < steps.count - 1, token: token),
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
                        await host.sleep(milliseconds: 15)
                        try checkTakeover()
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
                    try checkTakeover()
                }
                try postInput(.click(
                    at: lastPointer,
                    rightButton: step.action == .rightClick,
                    clickCount: step.action == .doubleClick ? 2 : 1
                ))
            } else if step.action == .scroll {
                try checkTakeover()
                let dy = step.dy ?? 600
                try postInput(.scroll(dy: dy))
            } else if step.action == .press {
                let chordText = step.text ?? ""
                let sendingEscape = chordText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "escape"
                if sendingEscape { onSuspendEscapeShortcut?(true) }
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
                let text = step.text ?? ""
                var idx = text.startIndex
                while idx < text.endIndex {
                    try checkTakeover()
                    if host.focusedElementIsSecure() {
                        throw DesktopExecutorError.secureFieldBlocked
                    }
                    let end = text.index(idx, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
                    try postInput(.unicodeText(String(text[idx..<end])))
                    lastSyntheticKeyUptime = host.nowMs() / 1000.0
                    await host.sleep(milliseconds: 12)
                    idx = end
                }
            }

            VoiceLatency.shared.mark(.inputPosted)
            if !localOnly {
                await host.sleep(milliseconds: slow ? 250 : 55)
            }
            VoiceLatency.shared.mark(.settleDone)
            if let fb = try await verifyAfterStep(step: step, localOnly: localOnly, hasMore: index < steps.count - 1, token: token),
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
