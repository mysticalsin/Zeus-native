import Testing
@testable import ZeusCore

@Suite struct WalkthroughDeviceSessionTests {
    private let main = WalkthroughDeviceSession.Display(id: "main", originX: 0, originY: 0, width: 1440, height: 900, scale: 2)
    private let side = WalkthroughDeviceSession.Display(id: "side", originX: -1920, originY: 0, width: 1920, height: 1080, scale: 1)
    private var composerFrame: WalkthroughDeviceSession.Frame { .init(x: 400, y: 40, width: 120, height: 28) }
    private var sideFrame: WalkthroughDeviceSession.Frame { .init(x: -1500, y: 80, width: 120, height: 28) }
    private var sendFrame: WalkthroughDeviceSession.Frame { .init(x: 560, y: 40, width: 80, height: 28) }
    private var sideSendFrame: WalkthroughDeviceSession.Frame { .init(x: -1200, y: 80, width: 80, height: 28) }

    @Test func aLiveDeviceWalkthroughAdvancesOnceAcrossDisplays() {
        let composer = button("composer", axRef: "s3:e1", frame: composerFrame)
        let send = button("send", axRef: "s3:e2", frame: sendFrame, label: "Send")
        let opening = tree(elements: [composer, send], voiceOver: true, reduceMotion: true)
        let started = WalkthroughDeviceSession.start(guide(), observing: opening)
        #expect(started.voiceOverAnnouncement == "Click the Message Zeus composer. Shown at once. Pause, skip, back, or cancel from the keyboard.")
        #expect(started.reduceMotionImmediate)
        #expect(started.session.ground?.displayID == "main")
        var session = started.session

        let mouse = ingest(&session, name: "NSEventLeftMouseDown", ref: "composer", tree: opening)
        #expect(mouse.session.machine.receipts.isEmpty)
        #expect(mouse.session.machine.index == 0)

        let noise = ingest(&session, name: "AXLayoutChanged", tree: opening)
        #expect(noise.session.machine.receipts.isEmpty)

        var share = button("share", axRef: "s3:e4", frame: .init(x: 700, y: 40, width: 80, height: 28), label: "Share")
        share.focused = true
        let wrong = ingest(&session, name: "AXFocusedUIElementChanged", ref: "share", tree: tree(elements: [composer, send, share], voiceOver: true, reduceMotion: true))
        #expect(wrong.session.machine.receipts.isEmpty)
        if case .recovering(.wrongAction) = session.machine.phase {} else { Issue.record("a wrong control stays on the step") }

        var shifted = composer
        shifted.frame = .init(x: 400, y: 240, width: 120, height: 28)
        let scrolled = ingest(&session, name: "AXLayoutChanged", tree: tree(elements: [shifted, send], voiceOver: true, reduceMotion: true))
        #expect(scrolled.session.machine.receipts.isEmpty)
        if case .recovering(.scrolledAway) = session.machine.phase {} else { Issue.record("a scroll stays on the step") }

        let other = tree(elements: [composer, send], window: "other", voiceOver: true, reduceMotion: true)
        let window = ingest(&session, name: "AXWindowCreated", tree: other)
        #expect(window.session.machine.receipts.isEmpty)
        if case .recovering(.windowChanged) = session.machine.phase {} else { Issue.record("a window change stays on the step") }

        var focusedDuring = composer
        focusedDuring.focused = true
        let during = ingest(&session, name: "AXFocusedUIElementChanged", ref: "s3:e1",
                            tree: tree(elements: [focusedDuring, send], window: "other", voiceOver: true, reduceMotion: true))
        #expect(during.session.machine.receipts.isEmpty)
        #expect(during.session.machine.index == 0)

        let sideComposer = button("", axRef: "s4:e9", frame: sideFrame, label: "Composer")
        let sideSend = button("send", axRef: "s4:e2", frame: sideSendFrame, label: "Send")
        let sideTree = tree(elements: [sideComposer, sideSend], voiceOver: true, reduceMotion: true)
        let grounded = ingest(&session, name: "AXLayoutChanged", tree: sideTree)
        #expect(grounded.session.machine.receipts.isEmpty)
        #expect(grounded.session.ground?.displayID == "side")
        #expect(grounded.session.machine.phase == .guiding)
        #expect(grounded.session.machine.current?.target?.captureRevision == 3)

        var pressed = sideComposer
        pressed.focused = true
        let pressTree = tree(elements: [pressed, sideSend], voiceOver: true, reduceMotion: true)
        let press = ingest(&session, name: "AXFocusedUIElementChanged", ref: "s4:e9", tree: pressTree)
        #expect(press.session.machine.receipts == [WalkthroughMachine.Receipt(stepID: "outline", clickVerified: true, confirmedByUser: false, skipped: false)])
        #expect(press.session.machine.index == 1)
        #expect(press.voiceOverAnnouncement == "Click Send. Shown at once. Pause, skip, back, or cancel from the keyboard.")
        #expect(press.reduceMotionImmediate)
        #expect(press.session.ground?.displayID == "side")

        let again = ingest(&session, name: "AXFocusedUIElementChanged", ref: "s4:e9", tree: pressTree)
        #expect(again.session.machine.receipts.count == 1)
        #expect(again.session.machine.index == 1)

        var sent = sideSend
        sent.value = "1"
        let finished = ingest(&session, name: "AXValueChanged", ref: "send", tree: tree(elements: [pressed, sent], voiceOver: true, reduceMotion: true))
        #expect(finished.session.machine.phase == .finished)
        #expect(finished.session.machine.receipts == [
            WalkthroughMachine.Receipt(stepID: "outline", clickVerified: true, confirmedByUser: false, skipped: false),
            WalkthroughMachine.Receipt(stepID: "send", clickVerified: true, confirmedByUser: false, skipped: false),
        ])
        let late = ingest(&session, name: "AXValueChanged", ref: "send", tree: tree(elements: [pressed, sent], voiceOver: true, reduceMotion: true))
        #expect(late.session.machine.receipts.count == 2)
        #expect(late.session.machine.phase == .finished)
    }

    @Test func aMouseDownNameDoesNotAdvance() {
        let started = start()
        var focused = button("composer", axRef: "s3:e1", frame: composerFrame)
        focused.focused = true
        let mouse = ingest(started.session, name: "NSEventLeftMouseDown", ref: "composer",
                           tree: tree(elements: [focused, button("send", axRef: "s3:e2", frame: sendFrame, label: "Send")]))
        #expect(mouse.session.machine.receipts.isEmpty)
        #expect(mouse.session.machine.index == 0)
        #expect(mouse.session.machine.phase == .guiding)
        #expect(mouse.effects.contains(.blocked("A pointer position is not a completed step.")))
    }

    @Test func aStaleCaptureDoesNotAdvanceUntilRegrounded() {
        let started = start(steps: [outline()])
        var focused = button("composer", axRef: "s4:e1", frame: composerFrame)
        focused.focused = true
        let stale = ingest(started.session, name: "AXFocusedUIElementChanged", ref: "composer",
                           tree: tree(revision: 4, elements: [focused]))
        #expect(stale.session.machine.receipts.isEmpty)
        if case .recovering(.staleCapture) = stale.session.machine.phase {} else { Issue.record("a stale capture stays on the step") }
        let settled = ingest(stale.session, name: "AXLayoutChanged", tree: tree(revision: 4, elements: [button("composer", axRef: "s4:e1", frame: composerFrame)]))
        #expect(settled.session.machine.receipts.isEmpty)
        #expect(settled.session.machine.phase == .guiding)
        #expect(settled.session.machine.current?.target?.captureRevision == 4)
        let press = ingest(settled.session, name: "AXFocusedUIElementChanged", ref: "s4:e1", tree: tree(revision: 4, elements: [focused]))
        #expect(press.session.machine.receipts.count == 1)
        #expect(press.session.machine.phase == .finished)
    }

    @Test func aFocusOnTheMovedDisplayDoesNotAdvanceInThatNotice() {
        #expect(WalkthroughDeviceSession.display(containing: .init(x: -1440, y: 94), displays: [main, side])?.id == "side")
        #expect(WalkthroughDeviceSession.display(containing: .init(x: 460, y: 54), displays: [main, side])?.id == "main")
        #expect(WalkthroughDeviceSession.display(containing: .init(x: 10, y: 10), displays: [side]) == nil)
        let started = start(steps: [outline()])
        var moved = button("composer", axRef: "s3:e1", frame: sideFrame)
        moved.focused = true
        let jumped = ingest(started.session, name: "AXFocusedUIElementChanged", ref: "composer", tree: tree(elements: [moved]))
        #expect(jumped.session.machine.receipts.isEmpty)
        if case .recovering(.staleCapture) = jumped.session.machine.phase {} else { Issue.record("a display move stays on the step") }
        var resting = button("composer", axRef: "s3:e1", frame: sideFrame)
        let grounded = ingest(jumped.session, name: "AXLayoutChanged", tree: tree(elements: [resting]))
        #expect(grounded.session.machine.receipts.isEmpty)
        #expect(grounded.session.ground?.displayID == "side")
        #expect(grounded.session.machine.phase == .guiding)
        resting.focused = true
        let press = ingest(grounded.session, name: "AXFocusedUIElementChanged", ref: "composer", tree: tree(elements: [resting]))
        #expect(press.session.machine.receipts.count == 1)
        #expect(press.session.machine.phase == .finished)
    }

    @Test func anUntrustedTreeDoesNotAdvance() {
        let started = start(steps: [outline()])
        var focused = button("composer", axRef: "s3:e1", frame: composerFrame)
        focused.focused = true
        let denied = ingest(started.session, name: "AXFocusedUIElementChanged", ref: "composer",
                            tree: tree(elements: [focused], trusted: false))
        #expect(denied.session.machine.receipts.isEmpty)
        #expect(denied.session.machine.index == 0)
        if case .recovering(.permissionDenied) = denied.session.machine.phase {} else { Issue.record("a denied observation stays on the step") }
    }

    @Test func twoControlsWithTheSameIdentityDoNotAdvance() {
        let started = start(steps: [outline()])
        let twin = button("composer", axRef: "s3:e8", frame: .init(x: 700, y: 40, width: 80, height: 28), label: "Composer")
        var focused = button("composer", axRef: "s3:e1", frame: composerFrame)
        focused.focused = true
        let ambiguous = ingest(started.session, name: "AXFocusedUIElementChanged", ref: "composer",
                               tree: tree(elements: [focused, twin]))
        #expect(ambiguous.session.machine.receipts.isEmpty)
        #expect(ambiguous.session.machine.index == 0)
        if case .recovering(.ambiguous) = ambiguous.session.machine.phase {} else { Issue.record("two controls stay on the step") }
    }

    @Test func aDestroyedControlDoesNotAdvance() {
        let started = start(steps: [outline()])
        let gone = ingest(started.session, name: "AXUIElementDestroyed", ref: "composer", tree: tree(elements: []))
        #expect(gone.session.machine.receipts.isEmpty)
        #expect(gone.session.machine.index == 0)
        if case .recovering(.targetGone) = gone.session.machine.phase {} else { Issue.record("a destroyed control stays on the step") }
    }

    @Test func aFocusNoticeWithoutAStateChangeDoesNotAdvance() {
        let started = start(steps: [outline()])
        let same = tree(elements: [button("composer", axRef: "s3:e1", frame: composerFrame)])
        let still = ingest(started.session, name: "AXFocusedUIElementChanged", ref: "composer", tree: same)
        #expect(still.session.machine.receipts.isEmpty)
        #expect(still.session.machine.phase == .guiding)
        #expect(still.effects.contains(.blocked("A pointer position is not a completed step.")))
    }

    @Test func aScrollStepAdvancesWhenItsFrameMoves() {
        let step = WalkthroughMachine.Step(id: "list", instruction: "Scroll the message list.",
                                           target: .init(id: "list", captureRevision: 3, windowID: "win"),
                                           expected: .scroll, observation: .resultingState,
                                           textAlternative: "Scroll the message list.")
        let list = button("list", axRef: "s3:e3", frame: composerFrame, label: "Messages")
        let started = WalkthroughDeviceSession.start(guide(steps: [step]), observing: tree(elements: [list]))
        var shifted = list
        shifted.frame = .init(x: 400, y: 240, width: 120, height: 28)
        let scrolled = ingest(started.session, name: "AXLayoutChanged", tree: tree(elements: [shifted]))
        #expect(scrolled.session.machine.receipts.count == 1)
        #expect(scrolled.session.machine.receipts.first?.clickVerified == true)
        #expect(scrolled.session.machine.phase == .finished)
        let extra = ingest(scrolled.session, name: "AXLayoutChanged", tree: tree(elements: [shifted]))
        #expect(extra.session.machine.receipts.count == 1)
    }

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

    private func guide(steps: [WalkthroughMachine.Step]? = nil) -> WalkthroughMachine.Guide {
        WalkthroughMachine.Guide(id: "tour", steps: steps ?? [outline(), sendStep()])
    }

    private func button(_ id: String, axRef: String, frame: WalkthroughDeviceSession.Frame, label: String? = nil,
                        focused: Bool = false) -> WalkthroughDeviceSession.Element {
        WalkthroughDeviceSession.Element(id: id, axRef: axRef, role: "AXButton",
                                         label: label ?? (id == "send" ? "Send" : "Composer"),
                                         windowID: "win", frame: frame, focused: focused)
    }

    private func tree(revision: Int = 3, elements: [WalkthroughDeviceSession.Element], window: String = "win",
                      voiceOver: Bool = false, reduceMotion: Bool = false, trusted: Bool = true) -> WalkthroughDeviceSession.Tree {
        WalkthroughDeviceSession.Tree(captureRevision: revision, focusedWindowID: window, displays: [main, side],
                                     elements: elements, trusted: trusted, voiceOver: voiceOver, reduceMotion: reduceMotion)
    }

    private func start(steps: [WalkthroughMachine.Step]? = nil) -> WalkthroughDeviceSession.Outcome {
        let controls = [button("composer", axRef: "s3:e1", frame: composerFrame),
                        button("send", axRef: "s3:e2", frame: sendFrame, label: "Send")]
        return WalkthroughDeviceSession.start(guide(steps: steps), observing: tree(elements: controls))
    }

    @discardableResult
    private func ingest(_ session: inout WalkthroughDeviceSession.Session, name: String, ref: String? = nil,
                        tree: WalkthroughDeviceSession.Tree) -> WalkthroughDeviceSession.Outcome {
        let outcome = WalkthroughDeviceSession.ingest(session, .init(name: name, elementRef: ref, tree: tree))
        session = outcome.session
        return outcome
    }

    private func ingest(_ session: WalkthroughDeviceSession.Session, name: String, ref: String? = nil,
                        tree: WalkthroughDeviceSession.Tree) -> WalkthroughDeviceSession.Outcome {
        WalkthroughDeviceSession.ingest(session, .init(name: name, elementRef: ref, tree: tree))
    }
}
