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

    func performHeadlessAXPress(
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
        let ok = await host.accessibilityPress(target)
        poll.cancel()
        if let pollError = await poll.value {
            throw pollError
        }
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
        counters.pidPosts += posted.pidPosts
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
        host.inputPoster.releaseHeldButton(counters: &posted)
        counters.hidPosts += posted.hidPosts
        counters.pointerMoves += posted.pointerMoves
    }

    // MARK: - Stop and takeover

    func setTakeoverState(_ state: DesktopTakeoverState) {
        guard takeoverState != state else { return }
        takeoverState = state
        onTakeoverStateChange?(state)
    }

    /// Stop. The kill flag is set first, so no event is posted after this line, and that is the acknowledgement
    /// (`stop_ack`). Held buttons are released and the run is cancelled after it.
    /// `desktopRunActive` keeps a stop with nothing running from turning a plain voice turn into a desktop line.
    func requestStop(source: DesktopStopSource, desktopRunActive: Bool = true) {
        VoiceLatency.shared.markStopRequested(desktopRunActive: desktopRunActive)
        host.inputPoster.gate.killFlag.trip()
        VoiceLatency.shared.markStopAcknowledged(desktopRunActive: desktopRunActive)
        releaseHeldButtons()
        cancel()
        setTakeoverState(.stopped)
    }

    /// The person took control (the takeover monitor saw a real move, click or key). Same order as a stop: mark
    /// the detection, set the kill flag, acknowledge, release. The run pauses; only `resumeAfterTakeover` or a
    /// new request lets it post again.
    func handleTakeover(reason: DesktopTakeoverReason) {
        VoiceLatency.shared.markStopRequested(desktopRunActive: true)
        host.inputPoster.gate.killFlag.trip()
        VoiceLatency.shared.markStopAcknowledged(desktopRunActive: true)
        releaseHeldButtons()
        setTakeoverState(.tookControl(reason))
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

    /// A new request from the person starts clean: no latched takeover, no stale kill flag.
    func beginUserRun() {
        host.inputPoster.gate.killFlag.reset()
        setTakeoverState(.none)
    }

    func armTakeoverMonitor(mode: DesktopPointerTolerance? = nil) {
        disarmTakeoverMonitor()
        let monitor = DesktopTakeoverMonitor(
            mode: mode ?? DesktopCopilotSettings.shared.pointerTolerance,
            initialPointer: host.pointerLocation(),
            observer: host.makeInputObserver(),
            onTakeover: { [weak self] reason in self?.handleTakeover(reason: reason) }
        )
        takeoverMonitor = monitor
        monitor.start()
    }

    func disarmTakeoverMonitor() {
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
    /// at once, without waiting for this task to resume. `checkTakeover` gets the point Zeus last put the pointer.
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

    // MARK: - Background tiers

    enum DesktopBackgroundTier: Equatable {
        case accessibilityPress
        case postToPid
    }

    /// A click on a control of a background app, without moving the pointer. Tier 1 is `AXPress`. Only when it
    /// does not work, tier 2 posts the click to the process with `postToPid`, and the settle must then confirm
    /// that the screen changed. If it cannot be confirmed the call fails with `unconfirmedBackgroundInput`:
    /// Zeus never retries a background click through the HID tap, which would move the pointer and click the
    /// wrong thing in the front app.
    func performBackgroundClick(
        target: DesktopControlTarget,
        pid: Int32,
        at point: DesktopPoint,
        token: UInt64
    ) async throws -> DesktopBackgroundTier {
        let baseline: FrameSnapshot?
        if let existing = cachedObservation?.frame {
            baseline = existing
        } else {
            baseline = await capturePrimaryFrame()
        }
        let pressed = try await performHeadlessAXPress(
            target: target,
            expectedPointer: host.pointerLocation(),
            mode: DesktopCopilotSettings.shared.pointerTolerance,
            token: token
        )
        if pressed { return .accessibilityPress }

        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        try postInput(.backgroundClick(pid: pid, at: point, rightButton: false, clickCount: 1))
        await host.sleep(milliseconds: 55)
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        guard let baseline, var after = await capturePrimaryFrame() else {
            throw DesktopExecutorError.unconfirmedBackgroundInput
        }
        if after.jpegData == baseline.jpegData {
            await host.sleep(milliseconds: 120)
            if let second = await capturePrimaryFrame() { after = second }
        }
        guard after.jpegData != baseline.jpegData else { throw DesktopExecutorError.unconfirmedBackgroundInput }
        freshFrameCache = after
        cachedObservation = (after, nil)
        return .postToPid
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
