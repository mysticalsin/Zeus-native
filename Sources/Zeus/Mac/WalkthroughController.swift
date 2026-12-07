import AppKit
import ZeusCore

@MainActor
final class WalkthroughController {
    static let shared = WalkthroughController()

    private(set) var session: WalkthroughSession?
    private var shots: [ScreenShot] = []
    private var resolved: GuidedPresent.ResolvedTarget?
    private var ground: WalkthroughAXVerifiedAdvance.Ground?
    private var clickMonitors: [Any] = []
    private var keyMonitors: [Any] = []
    weak var buddy: BuddyController?
    var say: ((String) -> Void)?

    var isRunning: Bool { session?.state == .running }

    func start(_ walkthrough: Walkthrough, screenshots: [ScreenShot]) {
        stop()
        session = WalkthroughSession(walkthrough)
        shots = screenshots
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

    /// Voice: "next", "back", "stop". Returns true when the words were for the tour.
    /// "next" is the person confirming. It is not an accessibility receipt.
    func handle(transcript: String) -> Bool {
        guard isRunning, let command = WalkthroughSession.command(for: transcript) else { return false }
        switch command {
        case "next": advance(force: true)
        case "back":
            if var s = session { s.back(); session = s }
            present()
        default: cancel()
        }
        return true
    }

    func cancel() {
        guard isRunning else { return }
        session?.cancel()
        NSLog("[ZEUS] walkthrough: cancelled")
        stop()
        say?("Okay, tour stopped.")
    }

    /// Local-only keyboard navigation while a Zeus window is focused. Other apps keep Return and arrows untouched.
    private func localKey(_ event: NSEvent) {
        guard isRunning, !event.isARepeat else { return }
        if event.keyCode == 53 { cancel(); return }
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return }
        switch event.keyCode {
        case 36, 76:
            NSLog("[ZEUS] walkthrough: local Return confirms without an accessibility receipt")
            advance(force: true)
        case 123:
            if var s = session { s.back(); session = s }
            present()
        case 124:
            NSLog("[ZEUS] walkthrough: local Right arrow moves on without an accessibility receipt")
            advance(force: true)
        default: break
        }
    }

    /// A click advances only when a fresh accessibility read still names the grounded control
    /// on this display. A pointer inside the ring is not enough.
    private func clicked(at point: CGPoint) {
        guard isRunning, let target = resolved, let revision = session?.revision, let ground else { return }
        guard target.waitForClick else { return }
        guard GuidedPresent.clickHits(point, target: target, displays: GuidedPresent.displayFrames(from: shots)) else {
            NSLog("[ZEUS] walkthrough: ignored click outside target")
            return
        }
        guard let fresh = AXSnapshotter.shared.capture() else {
            NSLog("[ZEUS] walkthrough: %@", WalkthroughAXVerifiedAdvance.noRead)
            return
        }
        let verdict = WalkthroughAXVerifiedAdvance.decide(
            ground: ground,
            reads: Self.reads(from: fresh, shots: shots),
            clickDisplay: target.displayID,
            displaysPresent: Set(PresentPointMapping.displays(from: shots).map(\.id)))
        switch verdict {
        case .advance:
            NSLog("[ZEUS] walkthrough: accessibility read matched on display %d", ground.displayID)
            advance(force: true, revision: revision)
        case .stay(let reason):
            NSLog("[ZEUS] walkthrough: %@", reason)
        }
    }

    /// VoiceOver or another accessibility client activated the control this step is showing.
    /// The same step advances once. A repeat, another display, or another label does not.
    func accessibilityActivated(display: Int, label: String, revision: UUID) {
        guard isRunning, let target = resolved, let stepDisplay = target.displayID,
              let current = session?.revision else { return }
        guard target.waitForClick else { return }
        guard WalkthroughAccessibilityAdvance.accepts(
            display: display, label: label, stepDisplay: stepDisplay, stepLabel: target.label,
            revision: revision, currentRevision: current, alreadyAdvancing: false
        ) else {
            NSLog("[ZEUS] walkthrough: ignored accessibility activation")
            return
        }
        advance(force: true, revision: revision)
    }

    private static func reads(from snapshot: AXSnapshot, shots: [ScreenShot]) -> [WalkthroughAXVerifiedAdvance.Read] {
        let mapper = PresentPointMapping.mapper(from: shots)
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
        let snapshot = AXSnapshotter.shared.latest
        resolved = GuidedPresent.resolve(step: step, shots: shots, snapshot: snapshot)
        ground = grounded(resolved)
        NSLog("[ZEUS] walkthrough: %@", session.progress)
        let cue = step.cue(progress: session.progress, found: resolved != nil)
        buddy?.clearWalkthroughStep()
        if let target = resolved {
            let label = PointerGuideCaptionSplit.boltText(target.label)
                ?? PointerGuideCaptionSplit.boltText(step.say)
                ?? "Here"
            buddy?.point(to: target.screenPoint, label: label, ring: target.hitRect)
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
        if !spoken.contains("Escape") {
            spoken += " Say next to continue, or press Escape to stop."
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

    private func stop() {
        (clickMonitors + keyMonitors).forEach(NSEvent.removeMonitor)
        clickMonitors.removeAll()
        keyMonitors.removeAll()
        buddy?.idle()
        session = nil
        resolved = nil
        ground = nil
        shots = []
    }
}
