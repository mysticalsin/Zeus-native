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

@MainActor
extension DesktopCopilotExecutor {
    static let keyCodes: [String: CGKeyCode] = [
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

    /// How often the AXPress watch and the takeover fallback poll sample the pointer and the keyboard.
    static let axPressPollIntervalMs = 35
    static let takeoverPollIntervalMs = 45

    /// How recent a key-down must be to count as a person's, for a poll that samples every `intervalMs`. The
    /// window is the interval plus a margin, so a key pressed just after one sample is still fresh at the next.
    static func keyWindow(forPollIntervalMs intervalMs: Int) -> TimeInterval {
        Double(intervalMs) / 1000.0 + 0.025
    }

    /// Why the AXPress watch ended early.
    private enum AXPressInterruption {
        case cancelled
        case tookControl(DesktopTakeoverReason)
    }

    func performHeadlessAXPress(
        target: DesktopControlTarget,
        expectedPointer: DesktopPoint,
        mode: DesktopPointerTolerance,
        token: UInt64
    ) async throws -> Bool {
        let poll = Task<AXPressInterruption?, Never> { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.epoch == token else {
                    DesktopAXScanner.shared.clear()
                    return .cancelled
                }
                if DesktopPointerTolerance.movedDuringAction(mode: mode, expected: expectedPointer, current: self.host.pointerLocation()) {
                    DesktopAXScanner.shared.clear()
                    return .tookControl(.pointerMoved)
                }
                if (self.isBarFocused?() ?? false) || self.userRecentlyTyped(window: Self.keyWindow(forPollIntervalMs: Self.axPressPollIntervalMs)) {
                    DesktopAXScanner.shared.clear()
                    return .tookControl(.key)
                }
                try? await Task.sleep(for: .milliseconds(Self.axPressPollIntervalMs))
            }
            return nil
        }
        try throwIfStopped()
        let ok = await host.accessibilityPress(target)
        poll.cancel()
        switch await poll.value {
        case .cancelled?: throw DesktopExecutorError.cancelled
        case .tookControl(let reason)?:
            handleTakeover(reason: reason)
            throw DesktopExecutorError.tookControl
        case nil: break
        }
        try throwIfStopped()
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        return ok
    }

    // MARK: - The input seam

    /// Posts one input event through the host's poster and counts it. Every synthetic input goes through here,
    /// so the tag, the kill flag, the secure-input and Drive refusals and the held-button tracking apply to all.
    func postInput(_ event: DesktopInputEvent) throws {
        // Counted into a local first: a test hook (or a stop) can post a release from inside this call, and two
        // inout accesses to `counters` at once would be an exclusivity violation.
        var posted = DesktopRunCounters()
        do {
            try host.inputPoster.post(event, counters: &posted)
        } catch let refusal as DesktopInputRefusal {
            throw Self.executorError(for: refusal)
        }
        counters.hidPosts += posted.hidPosts
        counters.pointerMoves += posted.pointerMoves
        // The app changed and may have said nothing: the world model must not serve the map from before it.
        if posted.hidPosts > 0 { host.noteSyntheticInput() }
    }

    static func executorError(for refusal: DesktopInputRefusal) -> DesktopExecutorError {
        switch refusal {
        case .killed: .cancelled
        case .secureInput: .secureFieldBlocked
        case .driveRunning, .noButtonHeld, .oversizedText: .unsupported(refusal.localizedDescription)
        }
    }

    /// Lets go of a mouse button Zeus holds down. Called on every way out of a drag: success, error, cancel,
    /// stop and takeover. A no-op when nothing is held, and never held back by the kill flag.
    func releaseHeldButtons() {
        var posted = DesktopRunCounters()
        if host.inputPoster.releaseHeldButton(counters: &posted) {
            // The abort Escape is Zeus's key: `userRecentlyTyped` must not read it as the person's.
            lastSyntheticKeyUptime = host.nowMs() / 1000.0
        }
        counters.hidPosts += posted.hidPosts
        counters.pointerMoves += posted.pointerMoves
        if posted.hidPosts > 0 { host.noteSyntheticInput() }
    }

    // MARK: - Stop and takeover

    /// Throws once a stop or a takeover is in force. The kill flag counts on its own: the Escape tap sets it on
    /// its thread before the main actor has heard of the stop.
    func throwIfStopped() throws {
        if case .tookControl = takeoverState { throw DesktopExecutorError.tookControl }
        if takeoverState == .stopped || host.inputPoster.gate.killFlag.isTripped { throw DesktopExecutorError.cancelled }
    }

    func setTakeoverState(_ state: DesktopTakeoverState) {
        guard takeoverState != state else { return }
        takeoverState = state
        onTakeoverStateChange?(state)
    }

    /// Sets the kill flag and writes both stop marks from one place, so a stop and a takeover share one
    /// definition of "requested" and "acknowledged". `detectedAtMs` is when the triggering event happened (the
    /// key press, the pointer move) on the host clock; without one it is now. `acknowledgedAtMs` is given when
    /// another thread already set the flag (the Escape tap does, with no main-actor hop), and is then the
    /// moment that happened; the flag is only set again, which is harmless.
    private func tripKillFlag(detectedAtMs: Double?, acknowledgedAtMs: Double?, desktopRunActive: Bool) {
        let detected = detectedAtMs ?? host.nowMs()
        host.inputPoster.gate.killFlag.trip()
        counters.eventTimeFallbacks = DesktopEventClock.fallbackCount
        let acknowledged = acknowledgedAtMs ?? host.nowMs()
        let now = host.nowMs()
        VoiceLatency.shared.markStopRequested(desktopRunActive: desktopRunActive, msAgo: now - detected)
        VoiceLatency.shared.markStopAcknowledged(desktopRunActive: desktopRunActive, msAgo: now - acknowledged)
    }

    /// Stop. The kill flag is set first, so no event is posted after this line, and that is the acknowledgement
    /// (`stop_ack`). Held buttons are released and the run is cancelled after it.
    /// `desktopRunActive` keeps a stop with nothing running from turning a plain voice turn into a desktop line.
    /// Asking again while already stopped changes nothing, so one press that reaches this from two callers
    /// (the stop control and the agent) is still one stop with one set of marks.
    func requestStop(
        source: DesktopStopSource,
        detectedAtMs: Double? = nil,
        acknowledgedAtMs: Double? = nil,
        desktopRunActive: Bool = true
    ) {
        if takeoverState == .stopped, host.inputPoster.gate.killFlag.isTripped { return }
        tripKillFlag(detectedAtMs: detectedAtMs, acknowledgedAtMs: acknowledgedAtMs, desktopRunActive: desktopRunActive)
        releaseHeldButtons()
        cancel()
        setTakeoverState(.stopped)
    }

    /// The person took control (the takeover monitor, the pointer poll or a check inside a step saw a real
    /// move, click or key). Same order as a stop: mark the detection, set the kill flag, acknowledge, release.
    /// The run pauses; only `resumeAfterTakeover` or a new request lets it post again. A stop is final, so a
    /// takeover that arrives after one leaves the state as `.stopped`.
    func handleTakeover(reason: DesktopTakeoverReason, detectedAtMs: Double? = nil) {
        tripKillFlag(detectedAtMs: detectedAtMs, acknowledgedAtMs: nil, desktopRunActive: true)
        releaseHeldButtons()
        if takeoverState != .stopped { setTakeoverState(.tookControl(reason)) }
        cancel()
        onTakeover?()
    }

    /// Clears a takeover so steps may post again. A stop is never resumed.
    @discardableResult
    func resumeAfterTakeover() -> Bool {
        guard case .tookControl = takeoverState else { return false }
        host.inputPoster.gate.killFlag.reset()
        setTakeoverState(.none)
        return true
    }

    /// A new request from the person starts clean: no latched takeover, no stale kill flag. This is the only
    /// place (besides `resumeAfterTakeover` for a takeover) that clears a stop; a tool call never does.
    func beginUserRun() {
        host.inputPoster.gate.killFlag.reset()
        setTakeoverState(.none)
    }

    /// Where takeover is read from now: the event tap, the pointer poll, or `nil` while nothing is armed.
    var takeoverSource: DesktopTakeoverSource? { takeoverMonitor?.source }

    static let reducedProtectionNote = "Reduced protection: clicks and typing may not stop Zeus."

    /// Keeps the tagged event tap armed while `execute` runs, so a click, a key or a scroll that moves no
    /// pointer still stops Zeus. No pointer poll here: Zeus's own moves would trip it. Without the tap the
    /// checks inside each step are all there is, and `executionProtectionReduced` says so.
    func armExecutionMonitor(ignoringEventsBeforeMs floor: Double? = nil) {
        armTakeoverMonitor(pollWithoutTap: false)
        takeoverMonitor?.ignoreEventsBeforeMs = floor
        executionProtectionReduced = takeoverMonitor?.source != .eventTap
    }

    func armTakeoverMonitor(mode: DesktopPointerTolerance? = nil, pollWithoutTap: Bool = true) {
        disarmTakeoverMonitor()
        let monitor = DesktopTakeoverMonitor(
            mode: mode ?? DesktopCopilotSettings.shared.pointerTolerance,
            initialPointer: host.pointerLocation(),
            observer: host.makeInputObserver(),
            onTakeover: { [weak self] reason, eventAtMs in self?.handleTakeover(reason: reason, detectedAtMs: eventAtMs) }
        )
        takeoverMonitor = monitor
        // No tap (no permission granted, or the system refused one): fall back to the pointer poll, so a
        // takeover while Zeus waits for a model is never silently lost.
        if monitor.start() == .pointerPoll, pollWithoutTap { startTakeoverPoll(monitor, token: epoch) }
    }

    private func startTakeoverPoll(_ monitor: DesktopTakeoverMonitor, token: UInt64) {
        takeoverPollTask = Task { @MainActor [weak self, weak monitor] in
            while !Task.isCancelled {
                guard let self, let monitor, monitor.isRunning, self.epoch == token else { return }
                monitor.ingest(.mouseMoved(to: self.host.pointerLocation(), userData: nil))
                if monitor.isRunning, self.userRecentlyTyped(window: Self.keyWindow(forPollIntervalMs: Self.takeoverPollIntervalMs)) {
                    monitor.ingest(.key(code: -1, aimedAtZeusPanel: false, userData: nil))
                }
                try? await Task.sleep(for: .milliseconds(Self.takeoverPollIntervalMs))
            }
        }
    }

    func disarmTakeoverMonitor() {
        takeoverPollTask?.cancel()
        takeoverPollTask = nil
        takeoverMonitor?.stop()
        takeoverMonitor = nil
    }

    // MARK: - Typing

    /// Types `text` as Unicode chunks of 20 UTF-16 units or fewer, never splitting a grapheme cluster, and never
    /// touching the clipboard. Re-checks for a takeover and for a secure field before every chunk.
    func typeText(_ text: String, checkTakeover: () throws -> Void) async throws {
        guard let chunks = DesktopTextChunker.chunks(text) else {
            throw DesktopExecutorError.unsupported("That text has a character Zeus cannot type safely.")
        }
        for chunk in chunks {
            try checkTakeover()
            if host.focusedElementIsSecure() { throw DesktopExecutorError.secureFieldBlocked }
            try postInput(.unicodeText(chunk))
            lastSyntheticKeyUptime = host.nowMs() / 1000.0
            await host.sleep(milliseconds: 12)
        }
    }

    // MARK: - Drag

    /// Presses at the start, drags to the end in even steps, releases at the end. The button is released on every
    /// way out: the `defer` covers errors and a cancel, and `cancel()`, `requestStop` and `handleTakeover` release
    /// at once, without waiting for this task to resume. A release that finds the drag unfinished sends a
    /// tagged Escape first (see `releaseHeldButton`), so the drag is cancelled and not dropped. `checkTakeover` gets the point Zeus last put the pointer.
    func performDrag(
        step: DesktopActionStep,
        bounds: DesktopRect,
        slow: Bool,
        checkTakeover: (DesktopPoint) throws -> Void
    ) async throws -> DesktopPoint {
        guard let x = step.x, let y = step.y, let x2 = step.x2, let y2 = step.y2 else {
            throw DesktopExecutorError.unsupported("A drag needs a start and an end.")
        }
        let start = DesktopCoordinateSpace.screenPoint(normalizedX: x, normalizedY: y, in: bounds)
        let end = DesktopCoordinateSpace.screenPoint(normalizedX: x2, normalizedY: y2, in: bounds)
        defer { releaseHeldButtons() }

        try checkTakeover(host.pointerLocation())
        try postInput(.mouseMove(to: start))
        await host.sleep(milliseconds: 15)
        try checkTakeover(start)
        try postInput(.mouseDown(at: start))
        await host.sleep(milliseconds: 40)
        let stepCount = slow ? 16 : 6
        var last = start
        for index in 1...stepCount {
            try checkTakeover(last)
            let t = Double(index) / Double(stepCount)
            let next = DesktopPoint(
                x: (start.x + (end.x - start.x) * t).rounded(),
                y: (start.y + (end.y - start.y) * t).rounded()
            )
            try postInput(.mouseDragged(to: next))
            last = next
            await host.sleep(milliseconds: 10)
        }
        try checkTakeover(last)
        try postInput(.mouseUp(at: end))
        return end
    }

    // MARK: - Open App / Folder

    func openAppOrFolder(_ canonical: String) async throws {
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
}
