import AppKit
import ZeusCore

@MainActor
final class WalkthroughController {
    static let shared = WalkthroughController()

    private(set) var session: WalkthroughSession?
    private(set) var machineState: WalkthroughMachine.State?
    private var shots: [ScreenShot] = []
    private var resolved: GuidedPresent.ResolvedTarget?
    private var ground: WalkthroughAXVerifiedAdvance.Ground?
    private var clickMonitors: [Any] = []
    private var keyMonitors: [Any] = []
    private var captureRevisionCounter = 1
    weak var buddy: BuddyController?
    var say: ((String) -> Void)?

    var isRunning: Bool { session?.state == .running }
    var isPaused: Bool {
        if case .paused = machineState?.phase { return true }
        return false
    }
    var machinePhase: WalkthroughMachine.Phase { machineState?.phase ?? .idle }

    func start(_ walkthrough: Walkthrough, screenshots: [ScreenShot]) {
        stop()
        session = WalkthroughSession(walkthrough)
        shots = screenshots
        captureRevisionCounter = 1
        machineState = Self.makeMachineState(walkthrough: walkthrough, reduceMotion: Motion.reduced)
        if let state = machineState {
            let (started, _) = WalkthroughMachine.reduce(state, .start)
            machineState = started
        }
        let click: (NSEvent) -> Void = { _ in
            MainActor.assumeIsolated { WalkthroughController.shared.clicked(at: NSEvent.mouseLocation) }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: click) {
            clickMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { event in
            click(event)
            return event
        }) {
            clickMonitors.append(local)
        }
        // Global key monitor only listens for Escape so Return and arrow keys in other apps are never hijacked.
        let globalEscape: (NSEvent) -> Void = { event in
            if event.keyCode == 53 { MainActor.assumeIsolated { WalkthroughController.shared.cancel() } }
        }
        if AccessibilityGate.trusted,
           let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: globalEscape) {
            keyMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            MainActor.assumeIsolated { WalkthroughController.shared.localKey(event) }
            return event
        }) {
            keyMonitors.append(local)
        }
        NSLog("[ZEUS] walkthrough: start \"%@\" steps=%d", walkthrough.title, walkthrough.steps.count)
        present()
    }

    /// Voice: "next", "back", "pause", "resume", "skip", "stop". Returns true when the words were for the tour.
    /// "next" is the person confirming. It is not an accessibility receipt.
    func handle(transcript: String) -> Bool {
        guard isRunning, let command = WalkthroughSession.command(for: transcript) else { return false }
        switch command {
        case "next":
            if isPaused { resume() }
            confirmCurrentStep()
        case "back":
            if isPaused { resume() }
            stepBack()
        case "pause":
            pause()
        case "resume":
            resume()
        case "skip":
            skip()
        default:
            cancel()
        }
        return true
    }

    func pause() {
        guard isRunning, !isPaused, let state = machineState else { return }
        let (next, effects) = WalkthroughMachine.reduce(state, .pause)
        machineState = next
        buddy?.clearWalkthroughStep()
        for effect in effects {
            if case .speak(let text) = effect { say?(text) }
        }
    }

    func resume() {
        guard isRunning, isPaused, let state = machineState else { return }
        let (next, _) = WalkthroughMachine.reduce(state, .resume)
        machineState = next
        present()
    }

    func skip() {
        guard isRunning else { return }
        if let state = machineState {
            let (next, _) = WalkthroughMachine.reduce(state, .skip)
            machineState = next
        }
        advance(force: true)
    }

    func stepBack() {
        guard isRunning else { return }
        if let state = machineState {
            let (next, _) = WalkthroughMachine.reduce(state, .back)
            machineState = next
        }
        if var s = session { s.back(); session = s }
        present()
    }

    func regroundCurrentStep() {
        guard isRunning, !isPaused, let session, let step = session.current else { return }
        let fresh = AXSnapshotter.shared.capture() ?? AXSnapshotter.shared.latest
        let displays = activeDisplays()
        resolved = GuidedPresent.resolve(step: step, shots: shots, snapshot: fresh, fallbackDisplays: displays)
        ground = grounded(resolved)
        captureRevisionCounter += 1
        if let state = machineState, let target = resolved, let windowID = target.windowID, !windowID.isEmpty {
            let (next, _) = WalkthroughMachine.reduce(
                state,
                .regrounded(
                    targetID: state.current?.target?.id ?? target.label,
                    captureRevision: captureRevisionCounter,
                    windowID: windowID,
                    revision: state.revision
                )
            )
            machineState = next
        }
        present()
    }

    func cancel() {
        guard isRunning else { return }
        if let state = machineState {
            let (next, _) = WalkthroughMachine.reduce(state, .cancel)
            machineState = next
        }
        session?.cancel()
        NSLog("[ZEUS] walkthrough: cancelled")
        stop()
        say?("Okay, tour stopped.")
    }

    /// Local-only keyboard navigation while a Zeus window is focused. Other apps keep Return and arrows untouched.
    private func localKey(_ event: NSEvent) {
        guard isRunning, !event.isARepeat else { return }
        if event.keyCode == 53 { cancel(); return }
        guard !(NSApp.keyWindow?.firstResponder is NSTextView) else { return }
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return }
        switch event.keyCode {
        case 49: // Space: pause/resume
            if isPaused { resume() } else { pause() }
        case 1: // S: skip step
            skip()
        case 15: // R: reground/recapture current step
            regroundCurrentStep()
        case 36, 76:
            NSLog("[ZEUS] walkthrough: local Return confirms without an accessibility receipt")
            confirmCurrentStep()
        case 123:
            stepBack()
        case 124:
            NSLog("[ZEUS] walkthrough: local Right arrow moves on without an accessibility receipt")
            confirmCurrentStep()
        default: break
        }
    }

    private func confirmCurrentStep() {
        guard isRunning else { return }
        if isPaused { resume() }
        if let state = machineState {
            let event: WalkthroughMachine.Event = state.phase == .awaitingConfirmation
                ? .userConfirmed(revision: state.revision)
                : .skip
            let (next, _) = WalkthroughMachine.reduce(state, event)
            machineState = next
        }
        advance(force: true)
    }

    /// A click advances only when a fresh accessibility read still names the grounded control
    /// on this display. A pointer inside the ring is not enough.
    private func clicked(at point: CGPoint) {
        guard isRunning, !isPaused, let target = resolved, let revision = session?.revision else { return }
        guard target.waitForClick else { return }
        let displays = activeDisplays()
        let frames = shots.isEmpty ? GuidedPresent.displayFrames(from: displays) : GuidedPresent.displayFrames(from: shots)
        guard GuidedPresent.clickHits(point, target: target, displays: frames) else {
            NSLog("[ZEUS] walkthrough: ignored click outside target")
            return
        }
        guard let ground else {
            // Non-AX target (e.g. web canvas or custom Electron control): acknowledge the click cleanly
            // without silently ignoring it, letting the user confirm or say "next".
            NSLog("[ZEUS] walkthrough: click inside non-AX target ring; awaiting confirmation")
            if let state = machineState, state.phase == .guiding {
                let (next, _) = WalkthroughMachine.reduce(state, .timeout(revision: state.revision))
                machineState = next
            }
            say?("Got it. Say next or press Return for the next step.")
            return
        }
        guard let fresh = AXSnapshotter.shared.capture() else {
            NSLog("[ZEUS] walkthrough: %@", WalkthroughAXVerifiedAdvance.noRead)
            if let state = machineState {
                let (next, _) = WalkthroughMachine.reduce(state, .permissionDenied(revision: state.revision))
                machineState = next
            }
            say?("I couldn't verify that click automatically. Say next or press Return to continue.")
            return
        }
        let verdict = WalkthroughAXVerifiedAdvance.decide(
            ground: ground,
            reads: Self.reads(from: fresh, displays: displays),
            clickDisplay: target.displayID,
            displaysPresent: Set(displays.map(\.id)))
        switch verdict {
        case .advance:
            NSLog("[ZEUS] walkthrough: accessibility read matched on display %d", ground.displayID)
            if let state = machineState, let machineTarget = state.current?.target {
                let (next, _) = WalkthroughMachine.reduce(
                    state,
                    .verified(
                        action: .click,
                        targetID: machineTarget.id,
                        captureRevision: machineTarget.captureRevision,
                        method: .accessibilityEvent,
                        revision: state.revision,
                        displayID: target.displayID
                    )
                )
                machineState = next
            }
            advance(force: true, revision: revision)
        case .stay(let reason):
            NSLog("[ZEUS] walkthrough: %@", reason)
            if let state = machineState {
                let (next, _) = WalkthroughMachine.reduce(state, .targetDisappeared(revision: state.revision))
                machineState = next
            }
        }
    }

    /// VoiceOver or another accessibility client activated the control this step is showing.
    /// The same step advances once. A repeat, another display, or another label does not.
    func accessibilityActivated(display: Int, label: String, revision: UUID) {
        guard isRunning, !isPaused, let target = resolved, let stepDisplay = target.displayID,
              let current = session?.revision else { return }
        guard target.waitForClick else { return }
        guard WalkthroughAccessibilityAdvance.accepts(
            display: display, label: label, stepDisplay: stepDisplay, stepLabel: target.label,
            revision: revision, currentRevision: current, alreadyAdvancing: false
        ) else {
            NSLog("[ZEUS] walkthrough: ignored accessibility activation")
            return
        }
        if let state = machineState, let machineTarget = state.current?.target {
            let (next, _) = WalkthroughMachine.reduce(
                state,
                .verified(
                    action: .click,
                    targetID: machineTarget.id,
                    captureRevision: machineTarget.captureRevision,
                    method: .accessibilityEvent,
                    revision: state.revision,
                    displayID: display
                )
            )
            machineState = next
        }
        advance(force: true, revision: revision)
    }

    private func activeDisplays() -> [DisplayMap] {
        if !shots.isEmpty {
            var displays = PresentPointMapping.displays(from: shots)
            if !displays.contains(where: { $0.frame.origin == .zero }), let primary = NSScreen.screens.first {
                displays.append(DisplayMap(id: 0, frame: primary.frame, scale: Double(primary.backingScaleFactor)))
            }
            return displays
        }
        return NSScreen.screens.enumerated().map { index, screen in
            DisplayMap(id: index + 1, frame: screen.frame, scale: Double(screen.backingScaleFactor))
        }
    }

    private static func reads(from snapshot: AXSnapshot, displays: [DisplayMap]) -> [WalkthroughAXVerifiedAdvance.Read] {
        let mapper = ScreenCoordinateMapper(displays: displays)
        var reads: [WalkthroughAXVerifiedAdvance.Read] = []
        for element in snapshot.elements {
            guard let label = element.label?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !label.isEmpty, !label.contains("\n") else { continue }
            guard let center = PresentPointMapping.screenCenter(of: element, mapper: mapper),
                  let display = mapper.display(containing: center) else { continue }
            reads.append(WalkthroughAXVerifiedAdvance.Read(
                label: label,
                role: element.role,
                windowID: snapshot.window ?? "",
                captureRevision: snapshot.id,
                displayID: display.id,
                enabled: element.enabled,
                secure: element.isSecure,
                exact: true))
        }
        return reads
    }

    private func advance(force: Bool, revision: UUID? = nil) {
        guard var session else { return }
        if let step = session.current, step.waitForClick,
           (step.target != nil || step.targetLabel != nil), !force { return }
        if let revision {
            guard session.next(ifRevision: revision) else { return }
        } else {
            session.next()
        }
        self.session = session
        if session.state == .finished {
            NSLog("[ZEUS] walkthrough: finished")
            stop()
            say?("That's it, you're done.")
        } else {
            present()
        }
    }

    private func present() {
        guard let session, let step = session.current else { return }
        let snapshot = AXSnapshotter.shared.capture(budget: 0.35) ?? AXSnapshotter.shared.latest
        let displays = activeDisplays()
        resolved = GuidedPresent.resolve(step: step, shots: shots, snapshot: snapshot, fallbackDisplays: displays)
        ground = grounded(resolved)
        if resolved == nil, let state = machineState, state.phase == .guiding {
            let (next, _) = WalkthroughMachine.reduce(state, .timeout(revision: state.revision))
            machineState = next
        }
        NSLog("[ZEUS] walkthrough: %@", session.progress)
        let cue = step.cue(progress: session.progress, found: resolved != nil)
        buddy?.clearWalkthroughStep()
        if let target = resolved {
            let label = PointerGuideCaptionSplit.boltText(target.label)
                ?? PointerGuideCaptionSplit.boltText(step.say)
                ?? "Here"
            buddy?.point(to: target.screenPoint, label: label, ring: target.hitRect, holdRing: step.holdsForClick(found: true))
            if let display = target.displayID, let displayFrame = target.displayFrame {
                let revision = session.revision
                let stepLabel = target.label
                let activate: (@MainActor () -> Void)?
                if step.holdsForClick(found: true) {
                    activate = { @MainActor in
                        WalkthroughController.shared.accessibilityActivated(display: display, label: stepLabel, revision: revision)
                    }
                } else {
                    activate = nil
                }
                buddy?.placeWalkthroughStep(displayFrame: displayFrame, spoken: activate == nil ? nil : cue.spoken,
                                            onActivate: activate)
            }
        } else if let bolt = cue.bolt {
            buddy?.showCaption(bolt)
        }
        var spoken = cue.spoken
        if session.index == 0, !spoken.contains("Escape") {
            spoken += " Say next, pause, or skip, or press Escape to stop."
        }
        say?(spoken)
    }

    private func grounded(_ target: GuidedPresent.ResolvedTarget?) -> WalkthroughAXVerifiedAdvance.Ground? {
        guard let target, let role = target.role, let displayID = target.displayID,
              let captureRevision = target.captureRevision else { return nil }
        return WalkthroughAXVerifiedAdvance.Ground(
            label: target.label,
            role: role,
            windowID: target.windowID ?? "",
            captureRevision: captureRevision,
            displayID: displayID)
    }

    private static func makeMachineState(walkthrough: Walkthrough, reduceMotion: Bool) -> WalkthroughMachine.State {
        let bounded = Array(walkthrough.steps.prefix(WalkthroughMachine.maxSteps))
        let steps = bounded.enumerated().map { index, step -> WalkthroughMachine.Step in
            let textAlt = step.say.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackText = textAlt.isEmpty ? "Step \(index + 1)" : textAlt
            let hasTarget = (step.targetLabel?.isEmpty == false) || step.target != nil
            let target = hasTarget ? WalkthroughMachine.Target(
                id: step.targetLabel ?? "step-\(index + 1)",
                captureRevision: 1,
                windowID: "walkthrough",
                displayID: step.screen
            ) : nil
            return WalkthroughMachine.Step(
                id: "step-\(index + 1)",
                instruction: fallbackText,
                target: target,
                expected: step.waitForClick ? .click : .confirm,
                observation: (step.waitForClick && hasTarget) ? .accessibilityEvent : .unavailable,
                timeoutMs: 30_000,
                recovery: .askToConfirm,
                success: (step.waitForClick && hasTarget) ? .verifiedObservation : .userConfirmation,
                needsAccessibility: false,
                textAlternative: fallbackText
            )
        }
        return WalkthroughMachine.State(guide: WalkthroughMachine.Guide(id: "live-walkthrough", steps: steps, reduceMotion: reduceMotion))
    }

    private func stop() {
        (clickMonitors + keyMonitors).forEach(NSEvent.removeMonitor)
        clickMonitors.removeAll()
        keyMonitors.removeAll()
        buddy?.idle()
        session = nil
        machineState = nil
        resolved = nil
        ground = nil
        shots = []
    }
}
