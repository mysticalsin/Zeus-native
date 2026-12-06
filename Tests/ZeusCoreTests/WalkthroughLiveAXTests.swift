import Testing
@testable import ZeusCore

@Suite struct WalkthroughLiveAXTests {
    private let main = WalkthroughLiveAX.Display(id: 1, frame: WalkthroughLiveAX.Box(x: 0, y: 0, width: 1440, height: 900))
    private let left = WalkthroughLiveAX.Display(
        id: 2, frame: WalkthroughLiveAX.Box(x: -1920, y: 0, width: 1920, height: 1080))

    private func control(_ id: String, label: String, role: String = "AXButton", window: String = "Notes",
                         revision: Int = 4, display: Int = 1, frame: WalkthroughLiveAX.Box? = nil,
                         enabled: Bool = true, secure: Bool = false) -> WalkthroughLiveAX.Control {
        WalkthroughLiveAX.Control(
            id: id, role: role, label: label, windowID: window, captureRevision: revision, displayID: display,
            frame: frame ?? WalkthroughLiveAX.Box(x: 100, y: 200, width: 80, height: 30),
            enabled: enabled, secure: secure, value: "")
    }

    private func read(_ label: String, role: String = "AXButton", window: String = "Notes", revision: Int = 9,
                      display: Int = 1, frame: WalkthroughLiveAX.Box? = nil,
                      enabled: Bool = true, secure: Bool = false) -> WalkthroughLiveAX.Read {
        WalkthroughLiveAX.Read(
            id: "s\(revision):e1", role: role, label: label, windowID: window, captureRevision: revision,
            displayID: display, frame: frame ?? WalkthroughLiveAX.Box(x: 100, y: 200, width: 80, height: 30),
            enabled: enabled, secure: secure)
    }

    private func grounding(_ controls: [WalkthroughLiveAX.Control], trusted: Bool = true,
                           reduceMotion: Bool = false,
                           displays: [WalkthroughLiveAX.Display]? = nil) -> WalkthroughLiveAX.Grounding {
        WalkthroughLiveAX.Grounding(
            accessibilityTrusted: trusted, reduceMotion: reduceMotion, captureRevision: 4,
            displays: displays ?? [main, left], controls: controls)
    }

    private func click(_ label: String, wait: Bool = true, display: Int? = nil) -> WalkthroughLiveAX.LiveStep {
        WalkthroughLiveAX.LiveStep(say: "Click \(label)", targetLabel: label, waitForClick: wait, displayID: display)
    }

    private func notice(_ say: String, motion: String = "Guidance only.", moved: Bool = false) -> String {
        if moved {
            return "\(say) On another display. \(motion) Pause, skip, back, or cancel from the keyboard."
        }
        return "\(say) \(motion) Pause, skip, back, or cancel from the keyboard."
    }

    private func noted(_ state: WalkthroughLiveAX.State) -> WalkthroughLiveAX.State {
        WalkthroughLiveAX.reduce(state, .noticeRead(state.noticeText)).state
    }

    @Test func aFreshReadAfterTheNoticeAdvancesOnceOnThatDisplay() {
        let share = control("s4:e2", label: "Share")
        let started = WalkthroughLiveAX.start(
            [click("Share"), click("Send")],
            grounding: grounding([share, control("s4:e3", label: "Send", frame: WalkthroughLiveAX.Box(x: 300, y: 200, width: 80, height: 30))]))
        #expect(started.state.machine.phase == .guiding)
        #expect(started.state.noticeVerified == false)
        #expect(started.state.grounded["live-0"]?.displayID == 1)
        #expect(started.announcement?.spoken == "Step 1 of 2. Click Share")
        #expect(started.announcement?.accessibilityLabel == notice("Click Share"))
        let early = WalkthroughLiveAX.reduce(started.state, .clickedInside(read: read("Share"), at: WalkthroughLiveAX.center(share.frame)))
        #expect(early.state.machine.index == 0)
        #expect(early.state.machine.receipts.isEmpty)
        #expect(early.announcement == nil)
        let heard = WalkthroughLiveAX.reduce(started.state, .noticeRead(notice("Click Share")))
        #expect(heard.state.noticeVerified == true)
        #expect(heard.state.machine.index == 0)
        #expect(heard.state.machine.receipts.isEmpty)
        #expect(heard.announcement == nil)
        let first = WalkthroughLiveAX.reduce(heard.state, .clickedInside(read: read("Share"), at: WalkthroughLiveAX.center(share.frame)))
        #expect(first.state.machine.index == 1)
        #expect(first.state.noticeVerified == false)
        #expect(first.state.machine.receipts == [
            WalkthroughMachine.Receipt(stepID: "live-0", clickVerified: true, confirmedByUser: false, skipped: false)
        ])
        let again = WalkthroughLiveAX.reduce(first.state, .clickedInside(read: read("Share", revision: 10), at: WalkthroughLiveAX.center(share.frame)))
        #expect(again.state.machine.index == 1)
        #expect(again.state.machine.receipts.count == 1)
        let offDisplay = WalkthroughLiveAX.reduce(
            noted(first.state),
            .clickedInside(read: read("Send", revision: 11, frame: WalkthroughLiveAX.Box(x: 300, y: 200, width: 80, height: 30)),
                           at: WalkthroughLiveAX.Spot(x: -360, y: 215)))
        #expect(offDisplay.state.machine.receipts.count == 1)
        #expect(offDisplay.state.machine.phase != .finished)
    }

    @Test func aTimerPointerOrUnreadNoticeDoesNotAdvance() {
        let share = control("s4:e2", label: "Share")
        let started = WalkthroughLiveAX.start([click("Share")], grounding: grounding([share]))
        let point = WalkthroughLiveAX.center(share.frame)
        let signals: [WalkthroughLiveAX.Signal] = [
            .dwellElapsed, .speechEstimateElapsed, .pointerOnly, .scrolled, .timeout,
            .clickedInside(read: nil, at: point), .speechFinished, .keyboard(.confirm),
            .noticeRead("not the step notice"),
            .clickedInside(read: read("Share"), at: point),
            .clickedInside(read: read("File"), at: point),
            .clickedInside(read: read("Share", revision: 4), at: point),
        ]
        let heard = noted(started.state)
        #expect(heard.noticeVerified == true)
        #expect(heard.machine.index == 0)
        for signal in signals {
            let basis = signal == .clickedInside(read: read("Share", revision: 4), at: point) ? heard : started.state
            let next = WalkthroughLiveAX.reduce(basis, signal)
            #expect(next.state.machine.index == 0)
            #expect(next.state.machine.receipts.isEmpty)
            #expect(next.state.machine.phase == .guiding)
            #expect(next.announcement == nil)
        }
        let noticedOnly = WalkthroughLiveAX.reduce(heard, .noticeRead(heard.noticeText))
        #expect(noticedOnly.state.machine.receipts.isEmpty)
        #expect(noticedOnly.state.machine.index == 0)
        let stale = WalkthroughLiveAX.reduce(heard, .clickedInside(read: read("Share", revision: 4), at: point))
        #expect(stale.state.machine.index == 0)
        #expect(stale.state.machine.receipts.isEmpty)
        #expect(stale.announcement == nil)
    }

    @Test func aControlOnAnotherDisplayDoesNotAdvanceUntilItIsGroundedAgain() {
        let shareFrame = WalkthroughLiveAX.Box(x: 100, y: 200, width: 80, height: 30)
        let leftFrame = WalkthroughLiveAX.Box(x: -400, y: 200, width: 80, height: 30)
        #expect(WalkthroughLiveAX.contains(WalkthroughLiveAX.Spot(x: 0, y: 100), main.frame))
        #expect(!WalkthroughLiveAX.contains(WalkthroughLiveAX.Spot(x: 0, y: 100), left.frame))
        #expect(WalkthroughLiveAX.contains(WalkthroughLiveAX.Spot(x: -0.1, y: 100), left.frame))
        let crossing = WalkthroughLiveAX.Box(x: -20, y: 100, width: 40, height: 30)
        let clipped = WalkthroughLiveAX.intersection(crossing, main.frame)
        #expect(clipped == WalkthroughLiveAX.Box(x: 0, y: 100, width: 20, height: 30))
        #expect(clipped.map { WalkthroughLiveAX.contains(WalkthroughLiveAX.Spot(x: -1, y: 110), $0) } == false)

        let forged = control("s4:bad", label: "Share", display: 1, frame: leftFrame)
        let forgedStart = WalkthroughLiveAX.start([click("Share", display: 1)], grounding: grounding([forged]))
        #expect(forgedStart.state.machine.phase == .awaitingConfirmation)
        #expect(forgedStart.state.grounded.isEmpty)

        let started = WalkthroughLiveAX.start(
            [click("Share", display: 1), click("Send", display: 2)],
            grounding: grounding([
                control("s4:e2", label: "Share", frame: shareFrame),
                control("s4:e9", label: "Share", display: 2, frame: leftFrame),
                control("s4:e3", label: "Send", display: 2, frame: WalkthroughLiveAX.Box(x: -800, y: 200, width: 80, height: 30)),
            ]))
        #expect(started.state.grounded["live-0"]?.id == "s4:e2")
        #expect(started.state.grounded["live-1"]?.displayID == 2)
        let heard = noted(started.state)
        let other = WalkthroughLiveAX.reduce(
            heard,
            .clickedInside(read: read("Share", display: 2, frame: leftFrame), at: WalkthroughLiveAX.center(leftFrame)))
        #expect(other.state.machine.index == 0)
        #expect(other.state.machine.receipts.isEmpty)
        #expect(other.state.noticeVerified == false)
        #expect(other.state.grounded["live-0"]?.displayID == 2)
        #expect(other.announcement?.spoken == "Step 1 of 2. Click Share That control is on another display. The step stays here.")
        #expect(other.announcement?.accessibilityLabel == notice("Click Share", moved: true))
        let stillThere = WalkthroughLiveAX.reduce(
            noted(other.state),
            .clickedInside(read: read("Share", revision: 10, frame: shareFrame), at: WalkthroughLiveAX.center(shareFrame)))
        #expect(stillThere.state.machine.index == 0)
        #expect(stillThere.state.machine.receipts.isEmpty)
        let advanced = WalkthroughLiveAX.reduce(
            noted(other.state),
            .clickedInside(read: read("Share", revision: 10, display: 2, frame: leftFrame), at: WalkthroughLiveAX.center(leftFrame)))
        #expect(advanced.state.machine.index == 1)
        #expect(advanced.state.machine.receipts.count == 1)
        #expect(advanced.state.machine.receipts.first?.clickVerified == true)
        let repeatLeft = WalkthroughLiveAX.reduce(
            advanced.state,
            .clickedInside(read: read("Share", revision: 11, display: 2, frame: leftFrame), at: WalkthroughLiveAX.center(leftFrame)))
        #expect(repeatLeft.state.machine.index == 1)
        #expect(repeatLeft.state.machine.receipts.count == 1)

        let otherWindow = WalkthroughLiveAX.reduce(
            heard,
            .clickedInside(read: read("Share", window: "Mail", display: 2, frame: leftFrame), at: WalkthroughLiveAX.center(leftFrame)))
        #expect(otherWindow.state.machine.index == 0)
        #expect(otherWindow.state.machine.receipts.isEmpty)
        #expect(otherWindow.state.grounded["live-0"]?.displayID == 1)
        #expect(otherWindow.announcement == nil)
    }

    @Test func reducedMotionAnnouncesTheLiveStepAtOnce() {
        let started = WalkthroughLiveAX.start(
            [click("Share")],
            grounding: grounding([control("s4:e2", label: "Share")], reduceMotion: true))
        #expect(started.announcement?.immediate == true)
        #expect(started.announcement?.spoken == "Step 1 of 1. Click Share Shown at once.")
        #expect(started.announcement?.accessibilityLabel == notice("Click Share", motion: "Shown at once."))
        #expect(started.announcement?.accessibilityLabel.contains("Shown at once.") == true)
        #expect(started.announcement?.focusOrder == ["instruction", "confirm", "pause", "skip", "back", "cancel"])
        #expect(started.announcement?.keyboardActions == ["pause", "skip", "back", "cancel"])
        #expect(started.effects.contains(.showGuidance(
            stepID: "live-0", instruction: "Click Share",
            accessibilityLabel: notice("Click Share", motion: "Shown at once."),
            immediate: true)))
    }

    @Test func anUntrustedAmbiguousOrSecureControlAsksForConfirmation() {
        let share = control("s4:e2", label: "Share")
        let cases: [(WalkthroughLiveAX.Grounding, String)] = [
            (grounding([share], trusted: false), "Accessibility is off, so I can't see that control."),
            (grounding([share, control("s4:e3", label: "Share", frame: WalkthroughLiveAX.Box(x: 400, y: 200, width: 80, height: 30))]),
             "More than one control matches."),
            (grounding([control("s4:e2", label: "Share", role: "AXSecureTextField", secure: true)]), "That field is hidden."),
            (grounding([]), "I couldn't find that control."),
        ]
        for (ground, phrase) in cases {
            let started = WalkthroughLiveAX.start([click("Share")], grounding: ground)
            #expect(started.state.machine.phase == .awaitingConfirmation)
            #expect(started.state.grounded.isEmpty)
            #expect(started.announcement?.asksConfirmation == true)
            #expect(started.announcement?.spoken.contains(phrase) == true)
            let unread = WalkthroughLiveAX.reduce(started.state, .keyboard(.confirm))
            #expect(unread.state.machine.receipts.isEmpty)
            let forged = WalkthroughLiveAX.reduce(noted(started.state), .clickedInside(read: read("Share"), at: WalkthroughLiveAX.center(share.frame)))
            #expect(forged.state.machine.receipts.isEmpty)
            let confirmed = WalkthroughLiveAX.reduce(noted(started.state), .keyboard(.confirm))
            #expect(confirmed.state.machine.receipts == [
                WalkthroughMachine.Receipt(stepID: "live-0", clickVerified: false, confirmedByUser: true, skipped: false)
            ])
            #expect(confirmed.announcement?.spoken == WalkthroughLiveAX.finishedLine)
        }
    }

    @Test func aNarrationStepWaitsForTheNotice() {
        let started = WalkthroughLiveAX.start(
            [WalkthroughLiveAX.LiveStep(say: "Now look", targetLabel: nil, waitForClick: false)],
            grounding: grounding([control("s4:e2", label: "Share")]))
        #expect(started.state.machine.phase == .awaitingConfirmation)
        #expect(started.announcement?.spoken.contains("Press Return to continue") == true)
        let clock = WalkthroughLiveAX.reduce(noted(started.state), .speechEstimateElapsed)
        #expect(clock.state.machine.receipts.isEmpty)
        let unread = WalkthroughLiveAX.reduce(started.state, .speechFinished)
        #expect(unread.state.machine.receipts.isEmpty)
        let ended = WalkthroughLiveAX.reduce(noted(started.state), .speechFinished)
        #expect(ended.state.machine.receipts.first?.confirmedByUser == true)
        #expect(ended.state.machine.receipts.first?.clickVerified == false)
        #expect(ended.announcement?.spoken == WalkthroughLiveAX.finishedLine)
    }

    @Test func aVoiceNextSkipsAClickAndConfirmsAPrompt() {
        let started = WalkthroughLiveAX.start(
            [click("Share"), click("Send")],
            grounding: grounding([
                control("s4:e2", label: "Share"),
                control("s4:e3", label: "Send", frame: WalkthroughLiveAX.Box(x: 300, y: 200, width: 80, height: 30)),
            ]))
        let skipped = WalkthroughLiveAX.reduce(started.state, .voice("got it."))
        #expect(skipped.state.machine.receipts.first?.skipped == true)
        #expect(skipped.state.machine.receipts.first?.clickVerified == false)
        #expect(skipped.state.machine.index == 1)
        let missing = WalkthroughLiveAX.start([click("File")], grounding: grounding([]))
        let tooSoon = WalkthroughLiveAX.reduce(missing.state, .voice("next"))
        #expect(tooSoon.state.machine.receipts.isEmpty)
        let confirmed = WalkthroughLiveAX.reduce(noted(missing.state), .voice("next"))
        #expect(confirmed.state.machine.receipts.first?.confirmedByUser == true)
        #expect(confirmed.state.machine.receipts.first?.clickVerified == false)
        #expect(WalkthroughLiveAX.command(for: " next\u{200B}") == nil)
        #expect(WalkthroughLiveAX.reduce(started.state, .voice("hello")).state.machine.index == 0)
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
