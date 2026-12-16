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

    private var cachedObservation: (frame: FrameSnapshot, mappedControls: [DesktopMappedControl]?)?
    private var freshFrameCache: FrameSnapshot?
    private var takeoverTask: Task<Void, Never>?
    private var lastSyntheticKeyUptime: TimeInterval = 0

    private static let keyCodes: [String: CGKeyCode] = [
        "enter": 36, "tab": 48, "space": 49, "escape": 53, "backspace": 51, "delete": 117,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "-": 27, "=": 24, ",": 43, ".": 47, "/": 44, "[": 33, "]": 30,
        "a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3, "g": 5, "h": 4,
        "i": 34, "j": 38, "k": 40, "l": 37, "m": 46, "n": 45, "o": 31, "p": 35,
        "q": 12, "r": 15, "s": 1, "t": 17, "u": 32, "v": 9, "w": 13, "x": 7,
        "y": 16, "z": 6,
        "0": 29, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26,
        "8": 28, "9": 25,
    ]

    private var isAccessibilityTrusted: Bool {
        accessibilityTrustedOverride?() ?? AXIsProcessTrusted()
    }

    private var hasScreenPermission: Bool {
        screenPermissionOverride?() ?? CGPreflightScreenCaptureAccess()
    }

    private var isPhysicalPointerEnabled: Bool {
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

    private func userRecentlyTyped() -> Bool {
        let secs = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
        guard secs.isFinite, secs < 0.032 else { return false }
        let eventUptime = ProcessInfo.processInfo.systemUptime - secs
        return eventUptime > lastSyntheticKeyUptime + 0.010
    }

    // MARK: - Lifecycle & Takeover Monitoring

    func cancel() {
        epoch &+= 1
        disarmTakeoverMonitor()
        DesktopActionReviewController.shared.cancelActive()
        DesktopAXScanner.shared.clear()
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
                let point = Self.currentQuartzPointer()
                let tookOver = watcher.observe(point: point, nowMs: Self.nowMs())
                    || self.userRecentlyTyped()
                    || (self.isBarFocused?() ?? false)
                if tookOver {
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

    // MARK: - Frame Observation & Local AX Pointing

    func capturePrimaryFrame(allowCached: Bool = false) async -> FrameSnapshot? {
        if allowCached, let cached = takeFreshFrame() {
            return cached
        }
        if let frameCaptureOverride {
            return await frameCaptureOverride()
        }
        guard hasScreenPermission else { return nil }
        let reviewBefore = DesktopActionReviewController.shared.reviewCount
        let token = epoch
        guard !DesktopActionReviewController.shared.isReviewing else { return nil }
        let shots = await ScreenCapture.captureAll()
        let primaryFrame = NSScreen.screens.first?.frame
        let shot = shots.first(where: { s in
            guard let primaryFrame else { return true }
            return abs(s.displayFrame.minX - primaryFrame.minX) < 2
                && abs(s.displayFrame.minY - primaryFrame.minY) < 2
                && abs(s.displayFrame.width - primaryFrame.width) < 2
                && abs(s.displayFrame.height - primaryFrame.height) < 2
        }) ?? shots.first
        guard let shot,
              !shot.jpegData.isEmpty,
              token == epoch,
              reviewBefore == DesktopActionReviewController.shared.reviewCount,
              !DesktopActionReviewController.shared.isReviewing,
              let source = CGImageSourceCreateWithData(shot.jpegData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let bounds = shot.displayFrame.width > 0 && shot.displayFrame.height > 0
            ? Self.quartzBounds(for: shot.displayFrame)
            : Self.primaryDisplayBounds()
        return FrameSnapshot(
            jpegData: shot.jpegData,
            cgImage: cgImage,
            width: cgImage.width,
            height: cgImage.height,
            capturedAtMs: Self.nowMs(),
            displayBounds: bounds
        )
    }

    func takeFreshFrame() -> FrameSnapshot? {
        guard let cached = freshFrameCache else { return nil }
        freshFrameCache = nil
        return (Self.nowMs() - cached.capturedAtMs) < 180.0 ? cached : nil
    }

    /// Captures the foreground AX control map and optionally returns sanitized hints for the model.
    func observe(frame: FrameSnapshot?, shareHints: Bool) async -> String {
        guard let frame else {
            cachedObservation = nil
            DesktopAXScanner.shared.clear()
            return ""
        }
        guardState.beginObservation()
        guard isAccessibilityTrusted else {
            cachedObservation = (frame, nil)
            return ""
        }
        let snapshot = await DesktopAXScanner.shared.snapshot()
        let mapped = DesktopControlMap.build(snapshot: snapshot, bounds: frame.displayBounds)
        cachedObservation = (frame, mapped)
        guard shareHints, !mapped.isEmpty else { return "" }
        return DesktopControlMap.hints(mapped)
    }

    /// Attempts local foreground Accessibility pointing for `"point to the <control>"` with zero screenshots/LLM calls.
    func pointLocally(_ text: String, language: String = "auto") async -> Bool {
        guard isAccessibilityTrusted,
              let query = DesktopControlMap.pointTarget(text, language: language) else {
            return false
        }
        let token = epoch
        let snapshot = await DesktopAXScanner.shared.snapshot()
        guard token == epoch else { return false }
        let mapped = DesktopControlMap.build(snapshot: snapshot, bounds: Self.primaryDisplayBounds())
        guard let item = DesktopControlMap.findLabel(mapped, query: query) else { return false }
        let stillValid = await DesktopAXScanner.shared.matches(item.target)
        guard stillValid, token == epoch else { return false }
        DesktopOverlayMarksController.shared.show(
            mark: DesktopActionStep(action: .label, x: Double(item.x), y: Double(item.y), text: query.label)
        )
        return true
    }

    /// Runs local Vision OCR exact-line matching for visual pointing refinement ONLY (never clicks).
    func findPointByOCR(frame: FrameSnapshot, target: String) async -> DesktopPoint? {
        let image = frame.cgImage
        let width = Double(frame.width)
        let height = Double(frame.height)
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            guard (try? handler.perform([request])) != nil else { return nil }
            var wordBoxes: [DesktopPointingOCRMatcher.WordBox] = []
            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let text = candidate.string
                let words = text.split(whereSeparator: \.isWhitespace)
                guard !words.isEmpty else { continue }
                // Vision boundingBox uses bottom-left origin; flip Y to top-left pixels.
                let lineBox = observation.boundingBox
                let lineTop = (1.0 - Double(lineBox.maxY)) * height
                let lineBottom = (1.0 - Double(lineBox.minY)) * height
                let lineLeft = Double(lineBox.minX) * width
                let lineRight = Double(lineBox.maxX) * width
                let conf = Double(candidate.confidence)
                for (idx, word) in words.enumerated() {
                    let fracStart = Double(idx) / Double(words.count)
                    let fracEnd = Double(idx + 1) / Double(words.count)
                    let wl = lineLeft + (lineRight - lineLeft) * fracStart
                    let wr = lineLeft + (lineRight - lineLeft) * fracEnd
                    wordBoxes.append(DesktopPointingOCRMatcher.WordBox(
                        text: String(word),
                        confidence: conf,
                        endsLine: idx == words.count - 1,
                        left: wl,
                        top: lineTop,
                        right: wr,
                        bottom: lineBottom
                    ))
                }
            }
            return DesktopPointingOCRMatcher.matchLabel(words: wordBoxes, target: target, width: width, height: height)
        }.value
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
        var lastPointer = Self.currentQuartzPointer()
        var feedbackParts: [String] = []

        func checkTakeover(rebaselineAfterReview: Bool = false) throws {
            if token != epoch || Task.isCancelled { throw DesktopExecutorError.cancelled }
            let current = Self.currentQuartzPointer()
            if rebaselineAfterReview { lastPointer = current }
            if DesktopPointerTolerance.movedDuringAction(mode: mode, expected: lastPointer, current: current)
                || (isBarFocused?() ?? false)
                || userRecentlyTyped() {
                throw DesktopExecutorError.tookControl
            }
        }

        for (index, rawStep) in steps.enumerated() {
            var step = rawStep
            if token != epoch || Task.isCancelled { throw DesktopExecutorError.cancelled }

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
                        let snap = await DesktopAXScanner.shared.snapshot()
                        mappedControls = DesktopControlMap.build(snapshot: snap, bounds: bounds)
                        cachedObservation = (obs.frame, mappedControls)
                    } else {
                        mappedControls = []
                    }
                } else {
                    mappedControls = []
                }
                let hitItem: DesktopMappedControl? = (step.action.isClick && step.x != nil && step.y != nil)
                    ? DesktopControlMap.hit(mappedControls, x: step.x!, y: step.y!)
                    : nil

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
                        let allowed = await DesktopActionReviewController.shared.requestApproval(reviewReq)
                        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                        guard allowed else { throw DesktopExecutorError.cancelled }
                        try? await Task.sleep(for: .milliseconds(85))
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
                    }
                }
            }

            if pressedHeadless {
                try? await Task.sleep(for: .milliseconds(55))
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
                if !localOnly { try? await Task.sleep(for: .milliseconds(220)) }
                if let fb = try await verifyAfterStep(step: step, localOnly: localOnly, hasMore: index < steps.count - 1, token: token),
                   !fb.isEmpty {
                    feedbackParts.append(fb)
                }
                if guardState.unverified { break }
                continue
            }

            // Wait 400 ms
            if step.action == .wait {
                try? await Task.sleep(for: .milliseconds(400))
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
                        Self.postMouseMove(to: nextPt)
                        if frames > 1 { try? await Task.sleep(for: .milliseconds(12)) }
                    }
                    if step.action.isClick {
                        try? await Task.sleep(for: .milliseconds(15))
                        try checkTakeover()
                    }
                }
            }

            if isPointerInput {
                if onParkWindowIfCovering?(lastPointer) == true {
                    try? await Task.sleep(for: .milliseconds(35))
                    try checkTakeover()
                }
            }

            if step.action.isClick {
                guard isPhysicalPointerEnabled else {
                    throw DesktopExecutorError.physicalPointerDisabled
                }
                if !localOnly {
                    if let matchedTarget {
                        let stillMatched = await DesktopAXScanner.shared.matches(matchedTarget)
                        guard stillMatched else { throw DesktopExecutorError.targetChanged }
                    }
                    try checkTakeover()
                }
                Self.postMouseClick(
                    at: lastPointer,
                    rightButton: step.action == .rightClick,
                    clickCount: step.action == .doubleClick ? 2 : 1
                )
            } else if step.action == .scroll {
                try checkTakeover()
                let dy = step.dy ?? 600
                Self.postScroll(dy: dy)
            } else if step.action == .press {
                let chordText = step.text ?? ""
                let sendingEscape = chordText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "escape"
                if sendingEscape { onSuspendEscapeShortcut?(true) }
                do {
                    try Self.postChord(chordText)
                    lastSyntheticKeyUptime = ProcessInfo.processInfo.systemUptime
                } catch {
                    if sendingEscape { onSuspendEscapeShortcut?(false) }
                    throw error
                }
                if sendingEscape {
                    try? await Task.sleep(for: .milliseconds(40))
                    onSuspendEscapeShortcut?(false)
                }
            } else if step.action == .type {
                if let focused = AXFinder.focusedElement(), AXFinder.isSecure(focused) {
                    throw DesktopExecutorError.secureFieldBlocked
                }
                let text = step.text ?? ""
                var idx = text.startIndex
                while idx < text.endIndex {
                    try checkTakeover()
                    if let focused = AXFinder.focusedElement(), AXFinder.isSecure(focused) {
                        throw DesktopExecutorError.secureFieldBlocked
                    }
                    let end = text.index(idx, offsetBy: 60, limitedBy: text.endIndex) ?? text.endIndex
                    Self.postUnicodeText(String(text[idx..<end]))
                    lastSyntheticKeyUptime = ProcessInfo.processInfo.systemUptime
                    try? await Task.sleep(for: .milliseconds(12))
                    idx = end
                }
            }

            if !localOnly {
                try? await Task.sleep(for: .milliseconds(slow ? 250 : 55))
            }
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

    // MARK: - Post-Action Verification

    private func verifyAfterStep(step: DesktopActionStep, localOnly: Bool, hasMore: Bool, token: UInt64) async throws -> String? {
        guard !localOnly, step.action.isMutating, let baseline = cachedObservation?.frame else {
            return nil
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        guard var nextFrame = await capturePrimaryFrame() else {
            throw DesktopExecutorError.unsupported("No current screen. Paused.")
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        if nextFrame.jpegData == baseline.jpegData {
            try? await Task.sleep(for: .milliseconds(120))
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            if let second = await capturePrimaryFrame() {
                nextFrame = second
            }
        }
        let changed = nextFrame.jpegData != baseline.jpegData
        let feedback = guardState.recordAfter(step: step, screenChanged: changed, hasMoreSteps: hasMore)
        freshFrameCache = nextFrame
        cachedObservation = (nextFrame, nil)
        return feedback
    }

    private func performHeadlessAXPress(
        target: DesktopControlTarget,
        expectedPointer: DesktopPoint,
        mode: DesktopPointerTolerance,
        token: UInt64
    ) async throws -> Bool {
        let poll = Task<DesktopExecutorError?, Never> { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.epoch == token else {
                    DesktopAXScanner.shared.clear()
                    return .cancelled
                }
                if DesktopPointerTolerance.movedDuringAction(mode: mode, expected: expectedPointer, current: Self.currentQuartzPointer())
                    || (self.isBarFocused?() ?? false)
                    || self.userRecentlyTyped() {
                    DesktopAXScanner.shared.clear()
                    return .tookControl
                }
                try? await Task.sleep(for: .milliseconds(35))
            }
            return nil
        }
        let ok = await DesktopAXScanner.shared.press(target)
        poll.cancel()
        if let pollError = await poll.value {
            throw pollError
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        return ok
    }

    // MARK: - Open App / Folder

    private func openAppOrFolder(_ canonical: String) async throws {
        if DesktopAppCatalog.isFolder(canonical) {
            let dir: FileManager.SearchPathDirectory? = switch canonical {
            case "desktop": .desktopDirectory
            case "downloads": .downloadsDirectory
            case "documents": .documentDirectory
            case "pictures": .picturesDirectory
            case "videos": .moviesDirectory
            default: nil
            }
            let url: URL? = if let dir {
                FileManager.default.urls(for: dir, in: .userDomainMask).first
            } else {
                FileManager.default.homeDirectoryForCurrentUser
            }
            guard let url else {
                throw DesktopExecutorError.unsupported("Could not locate the \(canonical) folder.")
            }
            guard NSWorkspace.shared.open(url) else {
                throw DesktopExecutorError.unsupported("Could not open the \(canonical) folder.")
            }
            return
        }
        guard let macAppName = DesktopAppCatalog.macApplicationName(for: canonical) else {
            throw DesktopExecutorError.unsupported("Unsupported app: \(canonical).")
        }
        let candidatePaths = [
            "/System/Applications/\(macAppName).app",
            "/System/Applications/Utilities/\(macAppName).app",
            "/Applications/\(macAppName).app",
            NSHomeDirectory() + "/Applications/\(macAppName).app",
        ]
        if let path = candidatePaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: config)
            return
        }
        // Fallback to `/usr/bin/open -a` for system apps like System Settings or custom install locations.
        let status: Int32 = await withCheckedContinuation { cont in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-a", macAppName]
            process.terminationHandler = { finished in
                cont.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                cont.resume(returning: -1)
            }
        }
        guard status == 0 else {
            throw DesktopExecutorError.unsupported("Could not open \(macAppName).")
        }
    }

    // MARK: - Silent Screen Recording (1-15 s)

    private func recordSilentClip(seconds: Int, token: UInt64) async throws -> URL {
        let clampedSeconds = min(15, max(1, seconds))
        let moviesDir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        try? FileManager.default.createDirectory(at: moviesDir, withIntermediateDirectories: true)
        let timestamp = Int(Date().timeIntervalSince1970)
        let outputURL = moviesDir.appendingPathComponent("Zeus-Desktop-\(timestamp).mp4")
        try? FileManager.default.removeItem(at: outputURL)

        let first = await capturePrimaryFrame()
        guard let first else { throw DesktopExecutorError.screenPermissionMissing }
        let width = max(16, (first.width / 2) * 2)
        let height = max(16, (first.height / 2) * 2)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ]
        )
        guard writer.canAdd(input) else {
            throw DesktopExecutorError.unsupported("Could not configure video recording.")
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw DesktopExecutorError.unsupported("Could not start video recording.")
        }
        writer.startSession(atSourceTime: .zero)

        let fps = 10
        let totalFrames = clampedSeconds * fps
        var lastImage = first.cgImage
        for frameIdx in 0..<totalFrames {
            if token != epoch || Task.isCancelled {
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: outputURL)
                throw DesktopExecutorError.cancelled
            }
            if frameIdx > 0, let next = await capturePrimaryFrame() {
                lastImage = next.cgImage
            }
            if input.isReadyForMoreMediaData, let buffer = Self.pixelBuffer(from: lastImage, width: width, height: height) {
                let pts = CMTime(value: CMTimeValue(frameIdx), timescale: CMTimeScale(fps))
                adaptor.append(buffer, withPresentationTime: pts)
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting {
                continuation.resume()
            }
        }
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: outputURL)
            throw DesktopExecutorError.unsupported("Screen recording failed to finalize.")
        }
        return outputURL
    }

    private static func pixelBuffer(from image: CGImage, width: Int, height: Int) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer
        )
        guard status == kCVReturnSuccess, let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    // MARK: - Review Preview & Visual Patch Comparison

    private static func makeReviewRequest(
        step: DesktopActionStep,
        controlName: String?,
        frame: FrameSnapshot
    ) -> DesktopActionReviewRequest {
        // Where the action lands on screen, so the card opens on that display rather than wherever the pointer is.
        let targetScreenPoint: CGPoint? = {
            guard let nx = step.x, let ny = step.y else { return nil }
            return DesktopReviewPlacement.appKitPoint(
                normalizedX: nx, normalizedY: ny, displayBounds: frame.displayBounds,
                primaryScreenHeight: Double(NSScreen.screens.first?.frame.height ?? 0)
            )
        }()
        if step.action.isClick, let nx = step.x, let ny = step.y {
            let patch = DesktopPatchCompare.clickPatchRect(
                normalizedX: nx, normalizedY: ny, imageWidth: frame.width, imageHeight: frame.height
            )
            let cropRect = CGRect(x: patch.x, y: patch.y, width: patch.width, height: patch.height)
            if let cropped = frame.cgImage.cropping(to: cropRect) {
                let size = CGSize(width: cropped.width, height: cropped.height)
                return DesktopActionReviewRequest(
                    step: step,
                    controlName: controlName,
                    previewImage: NSImage(cgImage: cropped, size: size),
                    markerPoint: CGPoint(x: patch.markerX, y: patch.markerY),
                    previewSize: size,
                    targetScreenPoint: targetScreenPoint
                )
            }
        } else if step.action == .copyRegion {
            let crop = DesktopCoordinateSpace.pixelCropRect(
                x: step.x ?? 0, y: step.y ?? 0, w: step.w ?? 1000, h: step.h ?? 1000,
                imageWidth: frame.width, imageHeight: frame.height
            )
            if let cropped = frame.cgImage.cropping(to: CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)) {
                let size = CGSize(width: cropped.width, height: cropped.height)
                return DesktopActionReviewRequest(
                    step: step,
                    controlName: controlName,
                    previewImage: NSImage(cgImage: cropped, size: size),
                    markerPoint: nil,
                    previewSize: size,
                    targetScreenPoint: targetScreenPoint
                )
            }
        }
        return DesktopActionReviewRequest(
            step: step,
            controlName: controlName,
            previewImage: nil,
            markerPoint: nil,
            previewSize: nil,
            targetScreenPoint: targetScreenPoint
        )
    }

    static func patchMatches(old: FrameSnapshot, current: FrameSnapshot, step: DesktopActionStep) -> Bool {
        if old.jpegData == current.jpegData { return true }
        guard old.width == current.width, old.height == current.height else { return false }
        let oldImg: CGImage
        let curImg: CGImage
        if step.action.isClick, let nx = step.x, let ny = step.y {
            let patch = DesktopPatchCompare.clickPatchRect(
                normalizedX: nx, normalizedY: ny, imageWidth: old.width, imageHeight: old.height
            )
            let rect = CGRect(x: patch.x, y: patch.y, width: patch.width, height: patch.height)
            guard let a = old.cgImage.cropping(to: rect), let b = current.cgImage.cropping(to: rect) else {
                return false
            }
            oldImg = a
            curImg = b
        } else {
            oldImg = old.cgImage
            curImg = current.cgImage
        }
        let targetW = min(oldImg.width, 480)
        let targetH = max(1, Int((Double(oldImg.height) * Double(targetW) / Double(max(1, oldImg.width))).rounded()))
        guard let aBytes = rgbaBytes(of: oldImg, width: targetW, height: targetH),
              let bBytes = rgbaBytes(of: curImg, width: targetW, height: targetH) else {
            return false
        }
        return DesktopPatchCompare.matches(oldRGBA: aBytes, newRGBA: bBytes, width: targetW, height: targetH)
    }

    private static func rgbaBytes(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ok = bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? bytes : nil
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: - Low-level Quartz Input Posting

    private static func postMouseMove(to point: DesktopPoint) {
        let q = CGPoint(x: point.x, y: point.y)
        CGWarpMouseCursorPosition(q)
        let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: q, mouseButton: .left)
        event?.post(tap: .cghidEventTap)
    }

    private static func postMouseClick(at point: DesktopPoint, rightButton: Bool, clickCount: Int) {
        let q = CGPoint(x: point.x, y: point.y)
        let downType: CGEventType = rightButton ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = rightButton ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = rightButton ? .right : .left
        for n in 1...max(1, clickCount) {
            for type in [downType, upType] {
                let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: q, mouseButton: button)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    private static func postScroll(dy: Int) {
        let amount = Int32(clamping: -dy)
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0)
        event?.post(tap: .cghidEventTap)
    }

    private static func postChord(_ raw: String) throws {
        guard let parsed = DesktopChordValidator.parse(raw),
              let keyCode = keyCodes[parsed.key] else {
            throw DesktopExecutorError.unsupported("Unsupported shortcut: \(raw)")
        }
        var flags: CGEventFlags = []
        for mod in parsed.modifiers {
            switch mod {
            case "primary", "meta": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "ctrl": flags.insert(.maskControl)
            case "alt": flags.insert(.maskAlternate)
            default: break
            }
        }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    private static func postUnicodeText(_ text: String) {
        var idx = text.startIndex
        while idx < text.endIndex {
            let end = text.index(idx, offsetBy: 12, limitedBy: text.endIndex) ?? text.endIndex
            let units = Array(String(text[idx..<end]).utf16)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { continue }
                event.flags = []
                units.withUnsafeBufferPointer {
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress)
                }
                event.post(tap: .cghidEventTap)
            }
            idx = end
        }
    }
}
