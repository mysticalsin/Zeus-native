import AppKit
import ZeusCore

/// Teaches a tour one step at a time. A click advances only after this step's accessibility notice
/// and a fresh Accessibility read that still names the same control on the same display. A timer
/// does not. Display frames keep a negative origin, and a click on another display does not finish
/// the step. When Accessibility cannot see one control, the step waits for Return, a spoken "next",
/// or Escape.
@MainActor
final class WalkthroughController {
    static let shared = WalkthroughController()

    private var tour: Walkthrough?
    private var live: WalkthroughLiveAX.State?
    private var shots: [ScreenShot] = []
    private var clickMonitors: [Any] = []
    private var keyMonitors: [Any] = []
    weak var buddy: BuddyController?
    var say: ((String) -> Void)?

    var isRunning: Bool { live?.running == true }

    func start(_ walkthrough: Walkthrough, screenshots: [ScreenShot]) {
        stop()
        shots = screenshots
        if AccessibilityGate.trusted { AXSnapshotter.shared.capture() }
        let displays = currentDisplays()
        let outcome = WalkthroughLiveAX.start(liveSteps(walkthrough, displays: displays), grounding: grounding(displays))
        guard outcome.state.running else {
            shots = []
            say?(Self.blocked(outcome.effects) ?? "I couldn't put that tour together.")
            return
        }
        tour = walkthrough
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
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return }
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
        let spot = WalkthroughLiveAX.Spot(x: point.x, y: point.y)
        guard isRunning, let live, live.machine.phase == .guiding,
              let step = live.machine.current, let control = live.grounded[step.id] else { return }
        guard let hit = hitBox(for: control, displays: live.displays), WalkthroughLiveAX.contains(spot, hit) else {
            NSLog("[ZEUS] walkthrough: ignored click outside target")
            return
        }
        guard AccessibilityGate.trusted else {
            apply(WalkthroughLiveAX.reduce(live, .permissionDenied))
            return
        }
        guard let snapshot = AXSnapshotter.shared.capture() else {
            apply(WalkthroughLiveAX.reduce(live, .clickedInside(read: nil, at: spot)))
            return
        }
        let found = reads(matching: control, in: snapshot, displays: live.displays)
        let onStep = found.filter { $0.displayID == control.displayID && $0.windowID == control.windowID }
        if onStep.count == 1, let read = onStep.first {
            apply(WalkthroughLiveAX.reduce(live, .clickedInside(read: read, at: spot)))
            return
        }
        if onStep.isEmpty, found.count == 1, let read = found.first,
           read.windowID == control.windowID, read.displayID != control.displayID {
            apply(WalkthroughLiveAX.reduce(live, .clickedInside(read: read, at: spot)))
            return
        }
        apply(WalkthroughLiveAX.reduce(live, .clickedInside(read: nil, at: spot)))
    }

    private func apply(_ outcome: WalkthroughLiveAX.Outcome) {
        var state = outcome.state
        let announcement = outcome.announcement
        if let announcement {
            postNotice(announcement.accessibilityLabel)
            if state.running, announcement.spoken != "Paused.",
               announcement.accessibilityLabel == state.noticeText, !state.noticeVerified {
                state = WalkthroughLiveAX.reduce(state, .noticeRead(announcement.accessibilityLabel)).state
            }
        }
        live = state
        guard let announcement else { return }
        if announcement.spoken == "Paused." {
            say?("Paused.")
            return
        }
        guard state.running else {
            let line = announcement.spoken
            NSLog("[ZEUS] walkthrough: %@", line)
            stop()
            say?(line)
            return
        }
        present(announcement)
    }

    private func present(_ announcement: WalkthroughLiveAX.Announcement) {
        guard let tour, let live, tour.steps.indices.contains(live.machine.index) else { return }
        NSLog("[ZEUS] walkthrough: Step %d of %d", live.machine.index + 1, tour.steps.count)
        if let step = live.machine.current, let control = live.grounded[step.id] {
            let spot = WalkthroughLiveAX.center(control.frame)
            let ring = hitBox(for: control, displays: live.displays).map(Self.rect)
            buddy?.point(to: CGPoint(x: spot.x, y: spot.y), label: announcement.ringLabel, ring: ring)
        } else {
            let step = tour.steps[live.machine.index]
            if let target = step.target,
               let point = PresentPointMapping.screenPoint(x: target.x, y: target.y, screen: target.screen, in: shots) {
                buddy?.point(to: point, label: announcement.ringLabel, ring: nil)
            } else {
                buddy?.showCaption(announcement.ringLabel)
            }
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
        shots = []
    }

    /// The accessibility notice for this step. Posting it does not advance the tour.
    private func postNotice(_ text: String) {
        guard !text.isEmpty else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func currentDisplays() -> [WalkthroughLiveAX.Display] {
        var seen: [CGRect] = []
        var displays: [WalkthroughLiveAX.Display] = []
        func add(_ frame: CGRect) {
            guard frame.width > 0, frame.height > 0, frame.origin.x.isFinite, frame.origin.y.isFinite,
                  frame.size.width.isFinite, frame.size.height.isFinite else { return }
            guard !seen.contains(where: { $0 == frame }) else { return }
            seen.append(frame)
            displays.append(WalkthroughLiveAX.Display(id: displays.count + 1, frame: Self.box(frame)))
        }
        for shot in shots { add(shot.displayFrame) }
        for screen in NSScreen.screens { add(screen.frame) }
        return displays
    }

    private func grounding(_ displays: [WalkthroughLiveAX.Display]) -> WalkthroughLiveAX.Grounding {
        let snapshot = AccessibilityGate.trusted ? AXSnapshotter.shared.latest : nil
        let controls = snapshot.map { controls(in: $0, displays: displays) } ?? []
        return WalkthroughLiveAX.Grounding(
            accessibilityTrusted: AccessibilityGate.trusted,
            reduceMotion: Motion.reduced,
            captureRevision: snapshot?.id ?? 0,
            displays: displays,
            controls: controls)
    }

    private func liveSteps(_ walkthrough: Walkthrough, displays: [WalkthroughLiveAX.Display]) -> [WalkthroughLiveAX.LiveStep] {
        walkthrough.steps.map { step in
            let point = step.target.flatMap {
                PresentPointMapping.screenPoint(x: $0.x, y: $0.y, screen: $0.screen, in: shots)
            }.map { WalkthroughLiveAX.Spot(x: $0.x, y: $0.y) }
            return WalkthroughLiveAX.LiveStep(
                say: step.say,
                targetLabel: step.targetLabel ?? step.target?.label,
                waitForClick: step.waitForClick,
                displayID: displayID(for: step, displays: displays),
                targetPoint: point)
        }
    }

    private func displayID(for step: Walkthrough.Step, displays: [WalkthroughLiveAX.Display]) -> Int? {
        guard let screen = step.target?.screen else { return nil }
        guard shots.indices.contains(screen - 1) else { return screen }
        let frame = shots[screen - 1].displayFrame
        return displays.first { Self.same($0.frame, frame) }?.id ?? screen
    }

    private func controls(in snapshot: AXSnapshot, displays: [WalkthroughLiveAX.Display]) -> [WalkthroughLiveAX.Control] {
        let mapper = mapper(for: displays)
        return snapshot.elements.compactMap { element in
            guard let frame = screenBox(element.frame, mapper: mapper),
                  let display = displays.first(where: { WalkthroughLiveAX.contains(WalkthroughLiveAX.center(frame), $0.frame) })
            else { return nil }
            return WalkthroughLiveAX.Control(
                id: element.ref.description,
                role: element.role,
                label: element.label ?? "",
                windowID: snapshot.window ?? "",
                captureRevision: snapshot.id,
                displayID: display.id,
                frame: frame,
                enabled: element.enabled,
                secure: element.isSecure,
                value: element.value ?? "")
        }
    }

    /// One fresh element with the grounded role and label. The frame is AppKit global, so a
    /// display with a negative origin still matches the click.
    private func reads(matching control: WalkthroughLiveAX.Control, in snapshot: AXSnapshot,
                       displays: [WalkthroughLiveAX.Display]) -> [WalkthroughLiveAX.Read] {
        let mapper = mapper(for: displays)
        return snapshot.elements.compactMap { element in
            guard element.enabled, !element.isSecure, element.role == control.role,
                  WalkthroughLiveAX.labelsMatch(element.label ?? "", control.label),
                  let frame = screenBox(element.frame, mapper: mapper),
                  let display = displays.first(where: { WalkthroughLiveAX.contains(WalkthroughLiveAX.center(frame), $0.frame) })
            else { return nil }
            return WalkthroughLiveAX.Read(
                id: element.ref.description,
                role: element.role,
                label: element.label ?? "",
                windowID: snapshot.window ?? "",
                captureRevision: snapshot.id,
                displayID: display.id,
                frame: frame,
                enabled: element.enabled,
                secure: element.isSecure)
        }
    }

    private func mapper(for displays: [WalkthroughLiveAX.Display]) -> ScreenCoordinateMapper {
        let maps = displays.map { DisplayMap(id: $0.id, frame: Self.rect($0.frame), scale: 1) }
        let primary = NSScreen.screens.first?.frame
        let mainID = primary.flatMap { frame in displays.first { Self.same($0.frame, frame) }?.id }
            ?? displays.first { $0.frame.x == 0 && $0.frame.y == 0 }?.id
        return ScreenCoordinateMapper(displays: maps, mainDisplayID: mainID)
    }

    private func screenBox(_ axFrame: CGRect, mapper: ScreenCoordinateMapper) -> WalkthroughLiveAX.Box? {
        guard let screen = mapper.convert(axFrame, from: .ax, to: .screen, context: MapContext()) else { return nil }
        return Self.box(screen)
    }

    /// The ring stays on the grounded display. A few points of slop cannot cross onto the next one.
    private func hitBox(for control: WalkthroughLiveAX.Control, displays: [WalkthroughLiveAX.Display]) -> WalkthroughLiveAX.Box? {
        guard let display = displays.first(where: { $0.id == control.displayID }) else { return nil }
        let expanded = WalkthroughLiveAX.Box(
            x: control.frame.x - 4, y: control.frame.y - 4,
            width: control.frame.width + 8, height: control.frame.height + 8)
        return WalkthroughLiveAX.intersection(expanded, display.frame)
    }

    private static func box(_ rect: CGRect) -> WalkthroughLiveAX.Box {
        WalkthroughLiveAX.Box(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
    }

    private static func rect(_ box: WalkthroughLiveAX.Box) -> CGRect {
        CGRect(x: box.x, y: box.y, width: box.width, height: box.height)
    }

    private static func same(_ box: WalkthroughLiveAX.Box, _ rect: CGRect) -> Bool {
        box.x == rect.origin.x && box.y == rect.origin.y && box.width == rect.width && box.height == rect.height
    }

    private static func blocked(_ effects: [WalkthroughMachine.Effect]) -> String? {
        for effect in effects {
            if case .blocked(let text) = effect { return text }
        }
        return nil
    }
}
