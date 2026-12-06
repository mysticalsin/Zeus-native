import Testing
@testable import ZeusCore

@Suite struct WalkthroughAXVerifierTests {
    private let main = WalkthroughAXVerifier.Display(id: "main", originX: 0, originY: 0, width: 1440, height: 900, scale: 2)
    private let side = WalkthroughAXVerifier.Display(id: "side", originX: -1920, originY: 0, width: 1920, height: 1080, scale: 1)
    private var composerFrame: WalkthroughAXVerifier.Frame { WalkthroughAXVerifier.Frame(x: 400, y: 40, width: 120, height: 28) }
    private var sideFrame: WalkthroughAXVerifier.Frame { WalkthroughAXVerifier.Frame(x: -1500, y: 80, width: 120, height: 28) }

    @Test func anAccessibilityPressAdvancesExactlyOnce() {
        let started = start()
        let revision = started.session.machine.revision
        let press = observe(started.session, stimulus: .axPress(controlID: "composer"), revision: revision)
        #expect(press.session.machine.receipts == [WalkthroughMachine.Receipt(stepID: "outline", clickVerified: true, confirmedByUser: false, skipped: false)])
        #expect(press.session.machine.index == 1)
        let again = observe(press.session, stimulus: .axPress(controlID: "composer"), revision: revision)
        #expect(again.session.machine.index == 1)
        #expect(again.session.machine.receipts.count == 1)
        #expect(again.effects.contains(.blocked("That step already moved on.")))
    }

    @Test func aRepeatedPressDoesNotAdvanceTheNextStep() {
        let started = start()
        let first = observe(started.session, stimulus: .axPress(controlID: "composer"), revision: started.session.machine.revision)
        let repeated = observe(first.session, stimulus: .axPress(controlID: "composer"), revision: first.session.machine.revision)
        #expect(repeated.session.machine.index == 1)
        #expect(repeated.session.machine.receipts.count == 1)
        #expect(repeated.session.machine.phase != .finished)
    }

    @Test func aResultingStateChangeAdvancesOnce() {
        let started = start(steps: [outline()])
        let before = shot(controls: [button("composer", frame: composerFrame)])
        let after = shot(controls: [button("composer", frame: composerFrame, focused: true)])
        let changed = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: before, after: after,
            stimulus: .stateChanged(controlID: "composer", value: nil, focused: true),
            stepRevision: started.session.machine.revision))
        #expect(changed.session.machine.receipts.count == 1)
        #expect(changed.session.machine.receipts.first?.clickVerified == true)
        #expect(changed.session.machine.phase == .finished)
        let late = WalkthroughAXVerifier.observe(changed.session, WalkthroughAXVerifier.Observation(
            before: before, after: after,
            stimulus: .stateChanged(controlID: "composer", value: nil, focused: true),
            stepRevision: started.session.machine.revision))
        #expect(late.session.machine.receipts.count == 1)
    }

    @Test func aPointerInsideTheControlDoesNotAdvance() {
        let started = start(steps: [outline()])
        let inside = observe(started.session, stimulus: .click(controlID: "composer", point: composerFrame.center),
                             revision: started.session.machine.revision)
        #expect(inside.session.machine.receipts.isEmpty)
        #expect(inside.session.machine.index == 0)
        #expect(inside.effects.contains(.blocked("A pointer position is not a completed step.")))
    }

    @Test func aWrongClickDoesNotAdvance() {
        let started = start(steps: [outline()])
        let wrong = observe(started.session, stimulus: .click(controlID: "share", point: WalkthroughAXVerifier.Point(x: 740, y: 54)),
                            revision: started.session.machine.revision, extra: [share()])
        #expect(wrong.session.machine.receipts.isEmpty)
        #expect(wrong.session.machine.index == 0)
        #expect(wrong.session.machine.phase != .finished)
    }

    @Test func aScrollDoesNotAdvanceAClickStep() {
        let started = start(steps: [outline()])
        let scrolled = observe(started.session, stimulus: .scroll, revision: started.session.machine.revision)
        #expect(scrolled.session.machine.receipts.isEmpty)
        #expect(scrolled.session.machine.index == 0)
        if case .recovering(.scrolledAway) = scrolled.session.machine.phase {} else { Issue.record("scroll should stay on the step") }
    }

    @Test func aWindowChangeDoesNotAdvance() {
        let started = start(steps: [outline()])
        let moved = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: shot(controls: [button("composer", frame: composerFrame)]),
            after: shot(controls: [button("composer", frame: composerFrame, window: "other")], window: "other"),
            stimulus: .settle, stepRevision: started.session.machine.revision))
        #expect(moved.session.machine.receipts.isEmpty)
        #expect(moved.session.machine.index == 0)
        #expect(moved.effects.contains(.reground("outline")))
        if case .recovering(.windowChanged) = moved.session.machine.phase {} else { Issue.record("window change should stay on the step") }
    }

    @Test func aStaleCaptureRegroundsBeforeAVerifiedPress() {
        let started = start(steps: [outline()])
        let stale = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: shot(revision: 4, controls: [button("composer", frame: composerFrame)]),
            after: shot(revision: 4, controls: [button("composer", frame: composerFrame)]),
            stimulus: .axPress(controlID: "composer"), stepRevision: started.session.machine.revision))
        #expect(stale.session.machine.receipts.isEmpty)
        #expect(stale.effects.contains(.reground("outline")))
        let grounded = WalkthroughAXVerifier.observe(stale.session, WalkthroughAXVerifier.Observation(
            before: shot(revision: 4, controls: [button("composer", frame: composerFrame)]),
            after: shot(revision: 4, controls: [button("composer", frame: composerFrame)]),
            stimulus: .settle, stepRevision: stale.session.machine.revision))
        #expect(grounded.session.machine.receipts.isEmpty)
        #expect(grounded.session.machine.phase == .guiding)
        #expect(grounded.session.machine.current?.target?.captureRevision == 4)
        let press = WalkthroughAXVerifier.observe(grounded.session, WalkthroughAXVerifier.Observation(
            before: shot(revision: 4, controls: [button("composer", frame: composerFrame)]),
            after: shot(revision: 4, controls: [button("composer", frame: composerFrame)]),
            stimulus: .axPress(controlID: "composer"), stepRevision: grounded.session.machine.revision))
        #expect(press.session.machine.receipts.count == 1)
        #expect(press.session.machine.phase == .finished)
    }

    @Test func aMoveToAnotherDisplayRegroundsWithoutAdvancing() {
        let started = start(steps: [outline()])
        let moved = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: shot(controls: [button("composer", frame: composerFrame)]),
            after: shot(controls: [button("composer", frame: sideFrame, display: "side")]),
            stimulus: .settle, stepRevision: started.session.machine.revision))
        #expect(moved.session.machine.receipts.isEmpty)
        #expect(moved.effects.contains(.reground("outline")))
        let grounded = WalkthroughAXVerifier.observe(moved.session, WalkthroughAXVerifier.Observation(
            before: shot(revision: 4, controls: [button("composer", frame: sideFrame, display: "side")]),
            after: shot(revision: 4, controls: [button("composer", frame: sideFrame, display: "side")]),
            stimulus: .settle, stepRevision: moved.session.machine.revision))
        #expect(grounded.session.machine.receipts.isEmpty)
        #expect(grounded.session.ground?.displayID == "side")
        #expect(grounded.session.machine.phase == .guiding)
        let press = WalkthroughAXVerifier.observe(grounded.session, WalkthroughAXVerifier.Observation(
            before: shot(revision: 4, controls: [button("composer", frame: sideFrame, display: "side")]),
            after: shot(revision: 4, controls: [button("composer", frame: sideFrame, display: "side")]),
            stimulus: .axPress(controlID: "composer"), stepRevision: grounded.session.machine.revision))
        #expect(press.session.machine.receipts.count == 1)
    }

    @Test func aStaleAccessibilityRefRegroundsByRoleAndLabel() {
        let started = start(steps: [outline()])
        let moved = WalkthroughAXVerifier.Frame(x: 420, y: 48, width: 120, height: 28)
        let stale = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: shot(revision: 4, controls: [button("s4:e9", frame: moved, axRef: "s4:e9")]),
            after: shot(revision: 4, controls: [button("s4:e9", frame: moved, axRef: "s4:e9")]),
            stimulus: .settle, stepRevision: started.session.machine.revision))
        #expect(stale.session.machine.receipts.isEmpty)
        let grounded = WalkthroughAXVerifier.observe(stale.session, WalkthroughAXVerifier.Observation(
            before: shot(revision: 4, controls: [button("s4:e9", frame: moved, axRef: "s4:e9")]),
            after: shot(revision: 4, controls: [button("s4:e9", frame: moved, axRef: "s4:e9")]),
            stimulus: .settle, stepRevision: stale.session.machine.revision))
        #expect(grounded.session.machine.receipts.isEmpty)
        #expect(grounded.session.machine.current?.target?.captureRevision == 4)
        let press = WalkthroughAXVerifier.observe(grounded.session, WalkthroughAXVerifier.Observation(
            before: shot(revision: 4, controls: [button("s4:e9", frame: moved, axRef: "s4:e9")]),
            after: shot(revision: 4, controls: [button("s4:e9", frame: moved, axRef: "s4:e9")]),
            stimulus: .axPress(controlID: "s4:e9"), stepRevision: grounded.session.machine.revision))
        #expect(press.session.machine.receipts.count == 1)
        #expect(press.session.machine.phase == .finished)
    }

    @Test func aNegativeOriginDisplayAcceptsOnlyItsOwnPress() {
        #expect(WalkthroughAXVerifier.display(containing: WalkthroughAXVerifier.Point(x: -1440, y: 94), displays: [main, side])?.id == "side")
        #expect(WalkthroughAXVerifier.display(containing: WalkthroughAXVerifier.Point(x: 460, y: 54), displays: [main, side])?.id == "main")
        let onSide = shot(controls: [button("composer", frame: sideFrame, display: "side")])
        let started = WalkthroughAXVerifier.start(guide(steps: [outline()]), device: onSide)
        #expect(started.session.ground?.displayID == "side")
        let missed = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: onSide, after: shot(controls: [button("composer", frame: sideFrame, display: "side", focused: true)]),
            stimulus: .click(controlID: "composer", point: composerFrame.center),
            stepRevision: started.session.machine.revision))
        #expect(missed.session.machine.receipts.isEmpty)
        let press = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: onSide, after: onSide,
            stimulus: .axPress(controlID: "composer"), stepRevision: started.session.machine.revision))
        #expect(press.session.machine.receipts.count == 1)
    }

    @Test func voiceOverUsesTheTextAlternative() {
        let device = shot(controls: [button("composer", frame: composerFrame), button("send", frame: sendFrame, label: "Send")], voiceOver: true)
        let started = WalkthroughAXVerifier.start(guide(), device: device)
        #expect(started.voiceOverAnnouncement == "Click the Message Zeus composer. Guidance only. Pause, skip, back, or cancel from the keyboard.")
        let guess = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: device, after: device,
            stimulus: .hover(composerFrame.center), stepRevision: started.session.machine.revision))
        #expect(guess.session.machine.receipts.isEmpty)
        let press = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: device, after: device,
            stimulus: .axPress(controlID: "composer"), stepRevision: started.session.machine.revision))
        #expect(press.session.machine.receipts.count == 1)
        #expect(press.voiceOverAnnouncement?.contains("Click Send.") == true)
    }

    @Test func reduceMotionFromTheDeviceIsImmediate() {
        let device = shot(controls: [button("composer", frame: composerFrame)], reduceMotion: true)
        let started = WalkthroughAXVerifier.start(guide(reduceMotion: false), device: device)
        #expect(started.reduceMotionImmediate)
        #expect(started.effects.contains(.showGuidance(
            stepID: "outline", instruction: "Click the Message Zeus composer.",
            accessibilityLabel: "Click the Message Zeus composer. Shown at once. Pause, skip, back, or cancel from the keyboard.",
            immediate: true)))
    }

    @Test func anAmbiguousControlDoesNotAdvance() {
        let started = start(steps: [outline()])
        let twin = button("composer", frame: WalkthroughAXVerifier.Frame(x: 700, y: 40, width: 80, height: 28), label: "Composer")
        let both = shot(controls: [button("composer", frame: composerFrame), twin])
        let ambiguous = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: both, after: both, stimulus: .axPress(controlID: "composer"), stepRevision: started.session.machine.revision))
        #expect(ambiguous.session.machine.receipts.isEmpty)
        #expect(ambiguous.session.machine.index == 0)
        let stacked = button("share", frame: composerFrame, label: "Share")
        let overlap = shot(controls: [button("composer", frame: composerFrame), stacked])
        let piled = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: overlap, after: overlap,
            stimulus: .click(controlID: "composer", point: composerFrame.center),
            stepRevision: started.session.machine.revision))
        #expect(piled.session.machine.receipts.isEmpty)
        #expect(piled.session.machine.index == 0)
    }

    @Test func permissionDenialAndDisappearanceDoNotAdvance() {
        let started = start(steps: [outline()])
        let deniedShot = shot(controls: [button("composer", frame: composerFrame)], denied: true)
        let denied = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: deniedShot, after: deniedShot, stimulus: .axPress(controlID: "composer"),
            stepRevision: started.session.machine.revision))
        #expect(denied.session.machine.receipts.isEmpty)
        let gone = WalkthroughAXVerifier.observe(started.session, WalkthroughAXVerifier.Observation(
            before: shot(controls: [button("composer", frame: composerFrame)]),
            after: shot(controls: []),
            stimulus: .disappeared, stepRevision: started.session.machine.revision))
        #expect(gone.session.machine.receipts.isEmpty)
        #expect(gone.session.machine.index == 0)
    }

    @Test func aVerifiedPressAfterAWrongClickAdvancesOnce() {
        let started = start()
        let wrong = observe(started.session, stimulus: .axPress(controlID: "share"), revision: started.session.machine.revision, extra: [share()])
        #expect(wrong.session.machine.receipts.isEmpty)
        let press = observe(wrong.session, stimulus: .axPress(controlID: "composer"), revision: wrong.session.machine.revision, extra: [share()])
        #expect(press.session.machine.receipts.count == 1)
        #expect(press.session.machine.index == 1)
    }

    @Test func anUnobservedStepDoesNotInventAClick() {
        var step = outline()
        step.observation = .unavailable
        let started = start(steps: [step])
        #expect(started.session.machine.phase == .awaitingConfirmation)
        let forged = observe(started.session, stimulus: .axPress(controlID: "composer"), revision: started.session.machine.revision)
        #expect(forged.session.machine.receipts.isEmpty)
        let confirmed = observe(started.session, stimulus: .confirm, revision: started.session.machine.revision)
        #expect(confirmed.session.machine.receipts == [WalkthroughMachine.Receipt(stepID: "outline", clickVerified: false, confirmedByUser: true, skipped: false)])
    }

    @Test func aDeviceJourneyStaysPutUntilTheRegroundedPress() {
        let composer = button("composer", frame: composerFrame)
        let send = button("send", frame: sendFrame, label: "Send")
        let device = shot(controls: [composer, send], voiceOver: true, reduceMotion: true)
        let started = WalkthroughAXVerifier.start(guide(), device: device)
        #expect(started.voiceOverAnnouncement == "Click the Message Zeus composer. Shown at once. Pause, skip, back, or cancel from the keyboard.")
        #expect(started.reduceMotionImmediate)
        var session = started.session
        let revision = session.machine.revision

        let hover = WalkthroughAXVerifier.observe(session, WalkthroughAXVerifier.Observation(
            before: device, after: device, stimulus: .hover(composerFrame.center), stepRevision: revision))
        session = hover.session
        #expect(session.machine.receipts.isEmpty)
        #expect(session.machine.index == 0)

        let wrong = observe(session, stimulus: .axPress(controlID: "share"), revision: revision, extra: [share()])
        session = wrong.session
        #expect(session.machine.receipts.isEmpty)

        let scrolled = observe(session, stimulus: .scroll, revision: revision, extra: [share()])
        session = scrolled.session
        #expect(session.machine.receipts.isEmpty)

        let window = WalkthroughAXVerifier.observe(session, WalkthroughAXVerifier.Observation(
            before: device, after: shot(controls: [composer, send], window: "other"),
            stimulus: .windowChanged("other"), stepRevision: revision))
        session = window.session
        #expect(session.machine.receipts.isEmpty)
        if case .recovering(.windowChanged) = session.machine.phase {} else { Issue.record("a window change stays on the step") }

        let duringWindow = observe(session, stimulus: .axPress(controlID: "composer"), revision: revision)
        session = duringWindow.session
        #expect(session.machine.receipts.isEmpty)
        #expect(session.machine.index == 0)

        let sideComposer = button("composer", frame: sideFrame, display: "side")
        let sideShot = shot(revision: 4, controls: [sideComposer, button("send", frame: sideFrame, display: "side", label: "Send")],
                            voiceOver: true, reduceMotion: true)
        let grounded = WalkthroughAXVerifier.observe(session, WalkthroughAXVerifier.Observation(
            before: sideShot, after: sideShot, stimulus: .settle, stepRevision: session.machine.revision))
        session = grounded.session
        #expect(session.machine.receipts.isEmpty)
        #expect(session.ground?.displayID == "side")
        #expect(session.machine.phase == .guiding)
        #expect(session.machine.current?.target?.captureRevision == 4)

        let press = WalkthroughAXVerifier.observe(session, WalkthroughAXVerifier.Observation(
            before: sideShot, after: sideShot, stimulus: .axPress(controlID: "composer"),
            stepRevision: session.machine.revision))
        #expect(press.session.machine.receipts.count == 1)
        #expect(press.session.machine.receipts.first?.clickVerified == true)
        #expect(press.session.machine.index == 1)
        #expect(press.voiceOverAnnouncement?.contains("Click Send.") == true)
        #expect(press.reduceMotionImmediate)

        let again = WalkthroughAXVerifier.observe(press.session, WalkthroughAXVerifier.Observation(
            before: sideShot, after: sideShot, stimulus: .axPress(controlID: "composer"),
            stepRevision: session.machine.revision))
        #expect(again.session.machine.receipts.count == 1)
        #expect(again.session.machine.index == 1)
    }

    @Test func ringToleranceIs24PointsOnRetinaAnd48On4K() {
        #expect(WalkthroughAXVerifier.ringPoints(scale: 2, width: 1440) == 24)
        #expect(WalkthroughAXVerifier.ringPoints(scale: 1, width: 1920) == 24)
        #expect(WalkthroughAXVerifier.ringPoints(scale: 1, width: 3840) == 48)
    }

    private var sendFrame: WalkthroughAXVerifier.Frame { WalkthroughAXVerifier.Frame(x: 560, y: 40, width: 80, height: 28) }

    private func outline() -> WalkthroughMachine.Step {
        WalkthroughMachine.Step(id: "outline", instruction: "Click the Message Zeus composer.",
                                target: .init(id: "composer", captureRevision: 3, windowID: "win"),
                                expected: .click, observation: .accessibilityEvent,
                                textAlternative: "Click the Message Zeus composer.")
    }

    private func sendStep() -> WalkthroughMachine.Step {
        WalkthroughMachine.Step(id: "send", instruction: "Click Send.",
                                target: .init(id: "send", captureRevision: 3, windowID: "win"),
                                expected: .click, observation: .accessibilityEvent,
                                textAlternative: "Click Send.")
    }

    private func guide(steps: [WalkthroughMachine.Step]? = nil, reduceMotion: Bool = false) -> WalkthroughMachine.Guide {
        WalkthroughMachine.Guide(id: "tour", steps: steps ?? [outline(), sendStep()], reduceMotion: reduceMotion)
    }

    private func button(_ id: String, frame: WalkthroughAXVerifier.Frame, display: String = "main",
                        label: String? = nil, focused: Bool = false, axRef: String? = nil,
                        window: String = "win") -> WalkthroughAXVerifier.Control {
        WalkthroughAXVerifier.Control(id: id, axRef: axRef, role: "AXButton", label: label ?? (id == "send" ? "Send" : "Composer"),
                                     windowID: window, displayID: display, frame: frame, focused: focused)
    }

    private func share() -> WalkthroughAXVerifier.Control {
        button("share", frame: WalkthroughAXVerifier.Frame(x: 700, y: 40, width: 80, height: 28), label: "Share")
    }

    private func shot(revision: Int = 3, controls: [WalkthroughAXVerifier.Control], window: String = "win",
                      voiceOver: Bool = false, reduceMotion: Bool = false, denied: Bool = false) -> WalkthroughAXVerifier.Snapshot {
        WalkthroughAXVerifier.Snapshot(captureRevision: revision, windowID: window, displays: [main, side], controls: controls,
                                      voiceOver: voiceOver, reduceMotion: reduceMotion, permissionDenied: denied)
    }

    private func start(steps: [WalkthroughMachine.Step]? = nil, reduceMotion: Bool = false) -> WalkthroughAXVerifier.Outcome {
        let controls = [button("composer", frame: composerFrame), button("send", frame: sendFrame, label: "Send")]
        return WalkthroughAXVerifier.start(guide(steps: steps, reduceMotion: reduceMotion), device: shot(controls: controls))
    }

    private func observe(_ session: WalkthroughAXVerifier.Session, stimulus: WalkthroughAXVerifier.Stimulus, revision: Int,
                         extra: [WalkthroughAXVerifier.Control] = []) -> WalkthroughAXVerifier.Outcome {
        let controls = [button("composer", frame: composerFrame), button("send", frame: sendFrame, label: "Send")] + extra
        let picture = shot(controls: controls)
        return WalkthroughAXVerifier.observe(session, WalkthroughAXVerifier.Observation(
            before: picture, after: picture, stimulus: stimulus, stepRevision: revision))
    }
}
