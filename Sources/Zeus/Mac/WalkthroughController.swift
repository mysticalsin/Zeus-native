import AppKit
import ZeusCore

/// Teaches a tour one step at a time. A click advances only after a fresh Accessibility read still
/// names the same control. A timer does not. When Accessibility cannot see one control, the step
/// waits for Return, a spoken "next", or Escape.
@MainActor
final class WalkthroughController {
    static let shared = WalkthroughController()

    private var tour: Walkthrough?
    private var live: WalkthroughLiveAX.State?
    private var shots: [ScreenShot] = []
    private var resolved: GuidedPresent.ResolvedTarget?
    private var clickMonitors: [Any] = []
    private var keyMonitors: [Any] = []
    weak var buddy: BuddyController?
    var say: ((String) -> Void)?

    var isRunning: Bool { live?.running == true }

    func start(_ walkthrough: Walkthrough, screenshots: [ScreenShot]) {
        stop()
        if AccessibilityGate.trusted { AXSnapshotter.shared.capture() }
        let outcome = WalkthroughLiveAX.start(walkthrough.steps.map(Self.liveStep), grounding: grounding())
        guard outcome.state.running else {
            say?(outcome.announcement?.spoken ?? Self.blocked(outcome.effects) ?? "I couldn't put that tour together.")
            return
        }
        tour = walkthrough
        shots = screenshots
        installMonitors()
        NSLog("[ZEUS] walkthrough: start \"%@\" steps=%d", walkthrough.title, walkthrough.steps.count)
        apply(outcome)
    }

    /// Voice: "next", "back", "stop". Returns true when the words were for the tour.
    func handle(transcript: String) -> Bool {
        guard isRunning, WalkthroughLiveAX.command(for: transcript) != nil, let live else { return false }
        apply(WalkthroughLiveAX.reduce(live, .voice(transcript)))
        return true
    }

    func cancel() {
        guard isRunning, let live else { return }
        apply(WalkthroughLiveAX.reduce(live, .keyboard(.cancel)))
    }

    private func installMonitors() {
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
        let key: (NSEvent) -> Void = { event in
            MainActor.assumeIsolated { WalkthroughController.shared.keyDown(event) }
        }
        if AccessibilityGate.trusted,
           let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: key) {
            keyMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            key(event)
            return event
        }) {
            keyMonitors.append(local)
        }
    }

    private func keyDown(_ event: NSEvent) {
        guard !event.isARepeat, isRunning, let live else { return }
        let signal: WalkthroughLiveAX.Signal?
        switch event.keyCode {
        case 49:
            if case .paused = live.machine.phase { signal = .keyboard(.resume) } else { signal = .keyboard(.pause) }
        case 36, 76: signal = .keyboard(.confirm)
        case 53: signal = .keyboard(.cancel)
        case 123: signal = .keyboard(.back)
        case 124: signal = .keyboard(.skip)
        default: signal = nil
        }
        guard let signal else { return }
        apply(WalkthroughLiveAX.reduce(live, signal))
    }

    private func clicked(at point: CGPoint) {
        guard isRunning, let live, live.machine.phase == .guiding,
              let step = live.machine.current, let control = live.grounded[step.id],
              let target = resolved, GuidedPresent.clickHits(point, target: target) else { return }
        guard AccessibilityGate.trusted else {
            apply(WalkthroughLiveAX.reduce(live, .permissionDenied))
            return
        }
        let snapshot = AXSnapshotter.shared.capture()
        apply(WalkthroughLiveAX.reduce(live, .clickedInside(read: Self.read(matching: control, in: snapshot))))
    }

    private func apply(_ outcome: WalkthroughLiveAX.Outcome) {
        live = outcome.state
        guard let announcement = outcome.announcement else { return }
        if announcement.spoken == "Paused." {
            say?("Paused.")
            return
        }
        guard outcome.state.running else {
            NSLog("[ZEUS] walkthrough: %@", announcement.spoken)
            say?(announcement.spoken)
            stop()
            return
        }
        present(announcement)
    }

    private func present(_ announcement: WalkthroughLiveAX.Announcement) {
        guard let tour, let live, tour.steps.indices.contains(live.machine.index) else { return }
        let step = tour.steps[live.machine.index]
        resolved = GuidedPresent.resolve(step: step, shots: shots, snapshot: AXSnapshotter.shared.latest)
        NSLog("[ZEUS] walkthrough: Step %d of %d", live.machine.index + 1, tour.steps.count)
        if let target = resolved {
            buddy?.point(to: target.screenPoint, label: announcement.ringLabel, ring: target.hitRect)
        } else {
            buddy?.showCaption(announcement.ringLabel)
        }
        say?(announcement.spoken)
    }

    private func stop() {
        (clickMonitors + keyMonitors).forEach(NSEvent.removeMonitor)
        clickMonitors.removeAll()
        keyMonitors.removeAll()
        buddy?.idle()
        tour = nil
        live = nil
        resolved = nil
        shots = []
    }

    private func grounding() -> WalkthroughLiveAX.Grounding {
        let snapshot = AccessibilityGate.trusted ? AXSnapshotter.shared.latest : nil
        let controls = snapshot?.elements.map { element in
            WalkthroughLiveAX.Control(
                id: element.ref.description,
                role: element.role,
                label: element.label ?? "",
                windowID: snapshot?.window ?? "",
                captureRevision: snapshot?.id ?? 0,
                enabled: element.enabled,
                secure: element.isSecure,
                value: element.value ?? "")
        } ?? []
        return WalkthroughLiveAX.Grounding(
            accessibilityTrusted: AccessibilityGate.trusted,
            reduceMotion: Motion.reduced,
            captureRevision: snapshot?.id ?? 0,
            controls: controls)
    }

    private static func liveStep(_ step: Walkthrough.Step) -> WalkthroughLiveAX.LiveStep {
        WalkthroughLiveAX.LiveStep(
            say: step.say,
            targetLabel: step.targetLabel ?? step.target?.label,
            waitForClick: step.waitForClick)
    }

    /// One fresh element with the grounded role and label. Two matches, or none, are not that control.
    private static func read(matching control: WalkthroughLiveAX.Control, in snapshot: AXSnapshot?) -> WalkthroughLiveAX.Read? {
        guard let snapshot else { return nil }
        let hits = snapshot.elements.filter { element in
            element.role == control.role && !element.isSecure
                && (element.label ?? "").compare(control.label, options: .caseInsensitive) == .orderedSame
        }
        guard hits.count == 1, let element = hits.first else { return nil }
        return WalkthroughLiveAX.Read(
            id: element.ref.description,
            role: element.role,
            label: element.label ?? "",
            windowID: snapshot.window ?? "",
            captureRevision: snapshot.id,
            valueChanged: (element.value ?? "") != control.value,
            focused: element.focused,
            secure: element.isSecure)
    }

    private static func blocked(_ effects: [WalkthroughMachine.Effect]) -> String? {
        for effect in effects {
            if case .blocked(let text) = effect { return text }
        }
        return nil
    }
}
