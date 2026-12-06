import Testing
@testable import ZeusCore

@Suite struct WalkthroughLiveAXTests {
    private func control(_ id: String, label: String, role: String = "AXButton", window: String = "Notes",
                         revision: Int = 4, enabled: Bool = true, secure: Bool = false) -> WalkthroughLiveAX.Control {
        WalkthroughLiveAX.Control(id: id, role: role, label: label, windowID: window, captureRevision: revision,
                                  enabled: enabled, secure: secure, value: "")
    }

    private func read(_ label: String, role: String = "AXButton", window: String = "Notes", revision: Int = 9,
                      secure: Bool = false) -> WalkthroughLiveAX.Read {
        WalkthroughLiveAX.Read(id: "s\(revision):e1", role: role, label: label, windowID: window,
                               captureRevision: revision, valueChanged: false, focused: true, secure: secure)
    }

    private func grounding(_ controls: [WalkthroughLiveAX.Control], trusted: Bool = true,
                           reduceMotion: Bool = false) -> WalkthroughLiveAX.Grounding {
        WalkthroughLiveAX.Grounding(accessibilityTrusted: trusted, reduceMotion: reduceMotion,
                                    captureRevision: 4, controls: controls)
    }

    private func click(_ label: String, wait: Bool = true) -> WalkthroughLiveAX.LiveStep {
        WalkthroughLiveAX.LiveStep(say: "Click \(label)", targetLabel: label, waitForClick: wait)
    }

    @Test func aFreshReadOfTheSameControlAdvancesOnce() {
        let started = WalkthroughLiveAX.start(
            [click("Share"), click("Send")],
            grounding: grounding([control("s4:e2", label: "Share"), control("s4:e3", label: "Send")]))
        #expect(started.state.machine.phase == .guiding)
        #expect(started.state.grounded["live-0"]?.id == "s4:e2")
        #expect(started.announcement?.spoken == "Step 1 of 2. Click Share")
        let first = WalkthroughLiveAX.reduce(started.state, .clickedInside(read: read("Share")))
        #expect(first.state.machine.index == 1)
        #expect(first.state.machine.receipts == [
            WalkthroughMachine.Receipt(stepID: "live-0", clickVerified: true, confirmedByUser: false, skipped: false)
        ])
        #expect(first.effects.contains(.showGuidance(
            stepID: "live-1", instruction: "Click Send",
            accessibilityLabel: "Click Send Guidance only. Pause, skip, back, or cancel from the keyboard.",
            immediate: false)))
        let again = WalkthroughLiveAX.reduce(first.state, .clickedInside(read: read("Share")))
        #expect(again.state.machine.index == 1)
        #expect(again.state.machine.receipts.count == 1)
        #expect(again.state.machine.receipts.first?.clickVerified == true)
    }

    @Test func aTimerOrAPointerDoesNotAdvanceTheLiveWalkthrough() {
        let started = WalkthroughLiveAX.start(
            [click("Share")],
            grounding: grounding([control("s4:e2", label: "Share")]))
        let signals: [WalkthroughLiveAX.Signal] = [
            .dwellElapsed, .speechEstimateElapsed, .pointerOnly, .clickedInside(read: nil), .speechFinished,
            .keyboard(.confirm),
        ]
        for signal in signals {
            let next = WalkthroughLiveAX.reduce(started.state, signal)
            #expect(next.state.machine.index == 0)
            #expect(next.state.machine.receipts.isEmpty)
            #expect(next.state.machine.phase == .guiding)
            #expect(next.announcement == nil)
        }
        let missed = WalkthroughLiveAX.reduce(started.state, .clickedInside(read: read("File")))
        #expect(missed.state.machine.receipts.isEmpty)
        #expect(missed.state.machine.index == 0)
    }

    @Test func anUntrustedAmbiguousOrSecureControlAsksForConfirmation() {
        let share = control("s4:e2", label: "Share")
        let cases: [(WalkthroughLiveAX.Grounding, String)] = [
            (grounding([share], trusted: false), "Accessibility is off, so I can't see that control."),
            (grounding([share, control("s4:e3", label: "Share")]), "More than one control matches."),
            (grounding([control("s4:e2", label: "Share", role: "AXSecureTextField", secure: true)]), "That field is hidden."),
            (grounding([]), "I couldn't find that control."),
        ]
        for (ground, phrase) in cases {
            let started = WalkthroughLiveAX.start([click("Share")], grounding: ground)
            #expect(started.state.machine.phase == .awaitingConfirmation)
            #expect(started.state.grounded.isEmpty)
            #expect(started.announcement?.asksConfirmation == true)
            #expect(started.announcement?.spoken.contains(phrase) == true)
            let forged = WalkthroughLiveAX.reduce(started.state, .clickedInside(read: read("Share")))
            #expect(forged.state.machine.receipts.isEmpty)
            #expect(forged.state.machine.index == 0)
            let confirmed = WalkthroughLiveAX.reduce(started.state, .keyboard(.confirm))
            #expect(confirmed.state.machine.receipts == [
                WalkthroughMachine.Receipt(stepID: "live-0", clickVerified: false, confirmedByUser: true, skipped: false)
            ])
            #expect(confirmed.announcement?.spoken == WalkthroughLiveAX.finishedLine)
        }
    }

    @Test func reducedMotionAnnouncesTheLiveStepAtOnce() {
        let started = WalkthroughLiveAX.start(
            [click("Share")],
            grounding: grounding([control("s4:e2", label: "Share")], reduceMotion: true))
        #expect(started.announcement?.immediate == true)
        #expect(started.announcement?.spoken == "Step 1 of 1. Click Share Shown at once.")
        #expect(started.announcement?.accessibilityLabel.contains("Shown at once.") == true)
        #expect(started.announcement?.focusOrder == ["instruction", "confirm", "pause", "skip", "back", "cancel"])
        #expect(started.announcement?.keyboardActions == ["pause", "skip", "back", "cancel"])
        #expect(started.effects.contains(.showGuidance(
            stepID: "live-0", instruction: "Click Share",
            accessibilityLabel: "Click Share Shown at once. Pause, skip, back, or cancel from the keyboard.",
            immediate: true)))
    }

    @Test func aVoiceNextSkipsAClickAndConfirmsAPrompt() {
        let started = WalkthroughLiveAX.start(
            [click("Share"), click("Send")],
            grounding: grounding([control("s4:e2", label: "Share"), control("s4:e3", label: "Send")]))
        let skipped = WalkthroughLiveAX.reduce(started.state, .voice("got it."))
        #expect(skipped.state.machine.receipts.first?.skipped == true)
        #expect(skipped.state.machine.receipts.first?.clickVerified == false)
        #expect(skipped.state.machine.index == 1)
        let missing = WalkthroughLiveAX.start([click("File")], grounding: grounding([]))
        let confirmed = WalkthroughLiveAX.reduce(missing.state, .voice("next"))
        #expect(confirmed.state.machine.receipts.first?.confirmedByUser == true)
        #expect(confirmed.state.machine.receipts.first?.clickVerified == false)
        #expect(WalkthroughLiveAX.command(for: " next\u{200B}") == nil)
        #expect(WalkthroughLiveAX.reduce(started.state, .voice("hello")).state.machine.index == 0)
    }

    @Test func aNarrationStepWaitsForThePerson() {
        let started = WalkthroughLiveAX.start(
            [WalkthroughLiveAX.LiveStep(say: "Now look", targetLabel: nil, waitForClick: false)],
            grounding: grounding([control("s4:e2", label: "Share")]))
        #expect(started.state.machine.phase == .awaitingConfirmation)
        #expect(started.announcement?.spoken.contains("Press Return to continue") == true)
        let clock = WalkthroughLiveAX.reduce(started.state, .speechEstimateElapsed)
        #expect(clock.state.machine.receipts.isEmpty)
        let ended = WalkthroughLiveAX.reduce(started.state, .speechFinished)
        #expect(ended.state.machine.receipts.first?.confirmedByUser == true)
        #expect(ended.state.machine.receipts.first?.clickVerified == false)
        let clickStep = WalkthroughLiveAX.start(
            [click("Share")],
            grounding: grounding([control("s4:e2", label: "Share")]))
        let finishedSpeech = WalkthroughLiveAX.reduce(clickStep.state, .speechFinished)
        #expect(finishedSpeech.state.machine.receipts.isEmpty)
        #expect(finishedSpeech.state.machine.phase == .guiding)
    }

    @Test func aDifferentWindowDoesNotAdvance() {
        let started = WalkthroughLiveAX.start(
            [click("Share")],
            grounding: grounding([control("s4:e2", label: "Share", window: "Notes")]))
        let moved = WalkthroughLiveAX.reduce(started.state, .clickedInside(read: read("Share", window: "Mail")))
        #expect(moved.state.machine.receipts.isEmpty)
        #expect(moved.state.machine.index == 0)
        if case .recovering(.windowChanged) = moved.state.machine.phase {} else {
            Issue.record("a different window should hold the step")
        }
        let stopped = WalkthroughLiveAX.reduce(started.state, .keyboard(.cancel))
        #expect(stopped.state.machine.phase == .cancelled)
        #expect(stopped.announcement?.spoken == WalkthroughLiveAX.cancelledLine)
    }

    @Test func anEmptyLineDoesNotStart() {
        let started = WalkthroughLiveAX.start(
            [WalkthroughLiveAX.LiveStep(say: "  ", targetLabel: "Share", waitForClick: true)],
            grounding: grounding([control("s4:e2", label: "Share")]))
        #expect(started.state.running == false)
        #expect(started.state.machine.phase == .idle)
        #expect(started.state.machine.receipts.isEmpty)
    }
}
