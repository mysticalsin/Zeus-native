import Testing
@testable import ZeusCore

@Suite struct SurfaceWalkthroughsTests {
    private let surfaces = SurfaceWalkthroughs.Surface.allCases

    private func started(_ surface: SurfaceWalkthroughs.Surface, reduceMotion: Bool = false) -> WalkthroughMachine.State {
        let guide = SurfaceWalkthroughs.guide(surface, reduceMotion: reduceMotion)
        #expect(guide != nil)
        return WalkthroughMachine.reduce(WalkthroughMachine.State(guide: guide!), .start).state
    }

    /// Walk every step the way the guide asks. A confirmation is not recorded as a click.
    /// `clickVerified` on a hover step means the test supplied that look. It is not a measured click.
    private func finish(_ surface: SurfaceWalkthroughs.Surface) -> WalkthroughMachine.State {
        var state = started(surface)
        for _ in 0..<WalkthroughMachine.maxSteps {
            if state.phase == .finished { return state }
            let revision = state.revision
            guard let step = state.current else {
                Issue.record("A running journey has no step")
                return state
            }
            if state.phase == .awaitingConfirmation {
                state = WalkthroughMachine.reduce(state, .userConfirmed(revision: revision)).state
            } else {
                guard let target = step.target else {
                    Issue.record("\(step.id) has no control")
                    return state
                }
                state = WalkthroughMachine.reduce(state, .verified(
                    action: step.expected, targetID: target.id, captureRevision: target.captureRevision,
                    method: step.observation, revision: revision)).state
            }
        }
        Issue.record("The journey did not finish")
        return state
    }

    @Test func journeysCoverTopBarMusicWhiteboardAndHeyClicky() {
        #expect(surfaces.map(\.rawValue) == ["top-bar", "music", "whiteboard", "heyclicky"])
        for surface in surfaces {
            let guide = SurfaceWalkthroughs.guide(surface)
            #expect(guide?.id == surface.rawValue)
            let steps = guide?.steps ?? []
            #expect(!steps.isEmpty)
            #expect(steps.count <= WalkthroughMachine.maxSteps)
            #expect(Set(steps.map(\.id)).count == steps.count)
            #expect(steps.allSatisfy { !$0.textAlternative.isEmpty && !$0.allowsAutomation && !$0.needsAccessibility })
            let state = started(surface)
            #expect(state.phase == .guiding || state.phase == .awaitingConfirmation)
        }
        let whiteboard = SurfaceWalkthroughs.guide(.whiteboard)?.steps ?? []
        #expect(whiteboard.map(\.id) == ["whiteboard.ring", "whiteboard.arrow", "whiteboard.ink", "whiteboard.card"])
        #expect(whiteboard.allSatisfy { $0.target?.windowID == "annotation-overlay" })
        let hey = SurfaceWalkthroughs.guide(.heyClicky)?.steps ?? []
        #expect(hey.map(\.id) == [
            "heyclicky.ring", "heyclicky.next", "heyclicky.card",
            "heyclicky.secure", "heyclicky.moved", "heyclicky.permission",
        ])
        #expect(hey.allSatisfy { $0.target?.windowID == "pointing-overlay" })
        let music = SurfaceWalkthroughs.guide(.music)?.steps.map(\.id) ?? []
        #expect(music == [
            "notch.tab.music", "music.playPause", "music.previous", "music.next", "music.scrub", "music.output",
        ])
        #expect(!SurfaceWalkthroughs.controls.contains { SurfaceWalkthroughs.heldFault($0.id) != nil })
        #expect(!SurfaceWalkthroughs.controls.contains { $0.handsOff && $0.expected == .click })
    }

    @Test func aVerifiedJourneyFinishesOnce() {
        for surface in surfaces {
            let state = finish(surface)
            let steps = state.guide.steps
            #expect(state.phase == .finished)
            #expect(state.receipts.map(\.stepID) == steps.map(\.id))
            #expect(state.receipts.allSatisfy { !$0.skipped })
            for (receipt, step) in zip(state.receipts, steps) {
                if step.success == .userConfirmation {
                    #expect(receipt.confirmedByUser)
                    #expect(!receipt.clickVerified)
                } else {
                    #expect(receipt.clickVerified)
                    #expect(!receipt.confirmedByUser)
                }
            }
            let again = WalkthroughMachine.reduce(state, .userConfirmed(revision: state.revision))
            #expect(again.state.receipts.count == state.receipts.count)
            #expect(!again.effects.contains { if case .performAutomation = $0 { return true }; return false })
        }
    }

    @Test func aPointerGuessDoesNotFinishMusicWhiteboardOrHeyClicky() {
        for surface in [SurfaceWalkthroughs.Surface.music, .whiteboard, .heyClicky] {
            let state = started(surface)
            let guess = WalkthroughMachine.reduce(state, .pointerGuess(revision: state.revision))
            #expect(guess.state.index == 0)
            #expect(guess.state.receipts.isEmpty)
            #expect(guess.state.phase != .finished)
            #expect(guess.effects.contains(.blocked("A pointer position is not a completed step.")))
        }
    }

    @Test func aClickDoesNotPlaySkipEraseCaptureOrPoint() {
        let music = started(.music)
        let opened = WalkthroughMachine.reduce(music, .verified(
            action: .click, targetID: "notch.tab.music", captureRevision: SurfaceWalkthroughs.captureRevision,
            method: .accessibilityEvent, revision: music.revision))
        #expect(opened.state.current?.id == "music.playPause")
        let pressed = WalkthroughMachine.reduce(opened.state, .verified(
            action: .click, targetID: "music.playPause", captureRevision: SurfaceWalkthroughs.captureRevision,
            method: .accessibilityEvent, revision: opened.state.revision))
        #expect(pressed.state.current?.id == "music.playPause")
        #expect(pressed.state.receipts.map(\.stepID) == ["notch.tab.music"])
        #expect(pressed.effects.contains(.blocked("This step needs you to confirm it. A click was not observed.")))

        for id in ["music.playPause", "music.previous", "music.next", "music.scrub", "music.output"] {
            let built = SurfaceWalkthroughs.step(surface: .music, controlID: id, expected: .click)
            #expect(built == .failure(.handsOffClick(id)))
        }

        let scrub = finishUntil("music.scrub", on: .music)
        let dragged = WalkthroughMachine.reduce(scrub, .verified(
            action: .click, targetID: "music.scrub", captureRevision: SurfaceWalkthroughs.captureRevision,
            method: .resultingState, revision: scrub.revision))
        #expect(dragged.state.current?.id == "music.scrub")
        #expect(dragged.state.receipts.allSatisfy { $0.stepID != "music.scrub" })

        let ring = started(.heyClicky)
        let clicked = WalkthroughMachine.reduce(ring, .verified(
            action: .click, targetID: "heyclicky.ring", captureRevision: SurfaceWalkthroughs.captureRevision,
            method: .resultingState, revision: ring.revision))
        #expect(clicked.state.current?.id == "heyclicky.ring")
        #expect(clicked.state.receipts.isEmpty)
        #expect(clicked.state.phase != .finished)
        #expect(SurfaceWalkthroughs.step(surface: .heyClicky, controlID: "heyclicky.ring", expected: .click)
                == .failure(.handsOffClick("heyclicky.ring")))
        #expect(SurfaceWalkthroughs.step(surface: .heyClicky, controlID: "heyclicky.card", expected: .click)
                == .failure(.handsOffClick("heyclicky.card")))

        let held = [
            "soft-digest", "soft digests", "softdigest", "754", "#754", "zeus-desk", "zeus desk",
            "whiteboard.capture", "whiteboard.erase", "music.seek", "music.command.playPause",
            "heyclicky.capture", "heyclicky.accept", "heyclicky.type", "heyclicky.click",
            "pointing.capture", "capture", "erase", "playpause",
        ]
        for name in held {
            #expect(SurfaceWalkthroughs.heldFault(name) == .held(name))
            #expect(SurfaceWalkthroughs.step(surface: .whiteboard, controlID: name) == .failure(.held(name)))
            #expect(SurfaceWalkthroughs.step(surface: .heyClicky, controlID: name) == .failure(.held(name)))
        }
    }

    @Test func decliningTheHeyClickyCardDoesNotFinish() {
        let state = finishUntil("heyclicky.card", on: .heyClicky)
        let before = state.receipts.map(\.stepID)
        let declined = WalkthroughMachine.reduce(state, .userDeclined(revision: state.revision))
        #expect(declined.state.current?.id == "heyclicky.card")
        #expect(declined.state.phase != .finished)
        #expect(declined.state.receipts.map(\.stepID) == before)
        #expect(declined.state.receipts.allSatisfy { !$0.clickVerified || $0.stepID != "heyclicky.card" })
        #expect(!declined.effects.contains { if case .performAutomation = $0 { return true }; return false })
    }

    @Test func automationDoesNotPressASurfaceControl() {
        for surface in surfaces {
            var state = started(surface)
            for _ in 0..<WalkthroughMachine.maxSteps {
                if state.phase == .finished || state.phase == .cancelled { break }
                guard let step = state.current, let target = step.target else {
                    Issue.record("Missing control")
                    break
                }
                let armed = WalkthroughMachine.reduce(state, .authorizeAutomation).state
                let ran = WalkthroughMachine.reduce(armed, .revalidateAutomation(
                    targetID: target.id, captureRevision: target.captureRevision, revision: armed.revision))
                #expect(ran.effects.contains(.refuseAutomation("This walkthrough only guides. It does not press the control.")))
                #expect(!ran.effects.contains { if case .performAutomation = $0 { return true }; return false })
                #expect(ran.state.receipts == state.receipts)
                if state.phase == .awaitingConfirmation {
                    state = WalkthroughMachine.reduce(state, .userConfirmed(revision: state.revision)).state
                } else {
                    state = WalkthroughMachine.reduce(state, .verified(
                        action: step.expected, targetID: target.id, captureRevision: target.captureRevision,
                        method: step.observation, revision: state.revision)).state
                }
            }
        }
    }

    @Test func aControlFromAnotherSurfaceIsRefused() {
        #expect(SurfaceWalkthroughs.step(surface: .topBar, controlID: "music.playPause") == .failure(.wrongSurface("music.playPause", .topBar)))
        #expect(SurfaceWalkthroughs.step(surface: .music, controlID: "whiteboard.ink") == .failure(.wrongSurface("whiteboard.ink", .music)))
        #expect(SurfaceWalkthroughs.step(surface: .whiteboard, controlID: "heyclicky.ring") == .failure(.wrongSurface("heyclicky.ring", .whiteboard)))
        #expect(SurfaceWalkthroughs.step(surface: .heyClicky, controlID: "notch.open") == .failure(.wrongSurface("notch.open", .heyClicky)))
        #expect(SurfaceWalkthroughs.step(surface: .heyClicky, controlID: "notch.missing") == .failure(.unknownControl("notch.missing")))
    }

    @Test func reducedMotionShowsTheTopBarAtOnce() {
        let guide = SurfaceWalkthroughs.guide(.topBar, reduceMotion: true)
        let started = WalkthroughMachine.reduce(WalkthroughMachine.State(guide: guide!), .start)
        #expect(started.effects.contains(.showGuidance(
            stepID: "notch.open",
            instruction: "Move the pointer to the top of the screen until the bar opens.",
            accessibilityLabel: "The top bar opens when the pointer reaches the top of the screen. Shown at once. Pause, skip, back, or cancel from the keyboard.",
            immediate: true)))
        let hey = SurfaceWalkthroughs.guide(.heyClicky, reduceMotion: true)
        let heyStarted = WalkthroughMachine.reduce(WalkthroughMachine.State(guide: hey!), .start)
        #expect(heyStarted.effects.contains(.showGuidance(
            stepID: "heyclicky.ring",
            instruction: "Look at the pointing ring. Do not click the control under it.",
            accessibilityLabel: "The ring is guidance on the pointing overlay. A look does not click the app underneath. Shown at once. Pause, skip, back, or cancel from the keyboard.",
            immediate: true)))
    }

    @Test func cancelLeavesMusicAndHeyClickyUnpressed() {
        for surface in [SurfaceWalkthroughs.Surface.music, .heyClicky] {
            let state = started(surface)
            let cancelled = WalkthroughMachine.reduce(state, .cancel)
            #expect(cancelled.state.phase == .cancelled)
            #expect(cancelled.state.receipts.isEmpty)
            #expect(cancelled.effects.contains(.clearGuidance))
            #expect(cancelled.effects.contains(.speak("Walkthrough cancelled.")))
            #expect(!cancelled.effects.contains { if case .performAutomation = $0 { return true }; return false })
        }
    }

    /// Advance until the named step is current. The journey must actually reach it.
    private func finishUntil(_ id: String, on surface: SurfaceWalkthroughs.Surface) -> WalkthroughMachine.State {
        var state = started(surface)
        for _ in 0..<WalkthroughMachine.maxSteps {
            if state.current?.id == id { return state }
            let revision = state.revision
            guard let step = state.current, let target = step.target else { break }
            if state.phase == .awaitingConfirmation {
                state = WalkthroughMachine.reduce(state, .userConfirmed(revision: revision)).state
            } else {
                state = WalkthroughMachine.reduce(state, .verified(
                    action: step.expected, targetID: target.id, captureRevision: target.captureRevision,
                    method: step.observation, revision: revision)).state
            }
        }
        Issue.record("Did not reach \(id)")
        return state
    }
}
