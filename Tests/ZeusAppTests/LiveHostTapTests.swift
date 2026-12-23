import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// The Zeus cursor follows today's executor through the `DesktopHost` seam: every posted event and every AX press
/// becomes a cursor cue, and the kill flag stops every event after it. All against `SyntheticDesktop`: no display,
/// no Accessibility, no events posted.
@MainActor
final class RecordingCursorSink: LiveCursorSink {
    private(set) var cues: [LiveCursorCue] = []
    private(set) var plans: [LiveCursorPlan] = []
    private(set) var hidTier = false
    var position = CGPoint(x: 100, y: 100)

    func perform(_ cue: LiveCursorCue, speed: LiveCursorSpeed, reduceMotion: Bool) -> LiveCursorPlan {
        cues.append(cue)
        let plan = LiveCursorPlanner.plan(cue: cue, from: position, speed: speed, reduceMotion: reduceMotion)
        plans.append(plan)
        position = plan.glide.to
        return plan
    }
    func setHIDTierActive(_ active: Bool) { hidTier = active }
}

@MainActor @Suite("Live host tap")
struct LiveHostTapTests {
    private func rig(speed: LiveCursorSpeed = .standard, reduce: Bool = false)
        -> (tap: LiveHostTap, desk: SyntheticDesktop, sink: RecordingCursorSink) {
        let desk = SyntheticDesktop()
        let sink = RecordingCursorSink()
        let tap = LiveHostTap(inner: desk, cursor: sink, speed: { speed }, reduceMotion: { reduce },
                              screenHeight: { 900 }, caretRect: { CGRect(x: 50, y: 60, width: 2, height: 16) })
        return (tap, desk, sink)
    }

    // MARK: Cues from posted input

    @Test func aClickGlidesToThePointAndRipplesInAppKitCoordinates() throws {
        let (tap, desk, sink) = rig()
        try tap.post(.click(at: DesktopPoint(x: 200, y: 300), rightButton: false, clickCount: 1))
        #expect(sink.cues == [.click(at: CGPoint(x: 200, y: 600), kind: .single)], "Quartz y 300 on a 900 high display is AppKit y 600")
        #expect(desk.postedEvents.count == 1)
    }

    @Test func doubleAndRightClicksKeepTheirKind() throws {
        let (tap, _, sink) = rig()
        try tap.post(.click(at: DesktopPoint(x: 10, y: 10), rightButton: false, clickCount: 2))
        try tap.post(.click(at: DesktopPoint(x: 10, y: 10), rightButton: true, clickCount: 1))
        let kinds: [LiveClickKind] = sink.cues.compactMap { cue in
            if case .click(_, let kind) = cue { return kind }
            return nil
        }
        #expect(kinds == [.double, .right])
    }

    @Test func aMoveGlidesAndAScrollShowsChevronsAndTextShowsACaret() throws {
        let (tap, _, sink) = rig()
        try tap.post(.mouseMove(to: DesktopPoint(x: 400, y: 450)))
        try tap.post(.scroll(dy: 300))
        try tap.post(.unicodeText("hello"))
        #expect(sink.cues[0] == .glide(to: CGPoint(x: 400, y: 450)))
        #expect(sink.cues[1] == .scroll(dy: 300))
        #expect(sink.cues[2] == .typing(caret: CGRect(x: 50, y: 60, width: 2, height: 16), secure: false))
    }

    @Test func typingIntoASecureFieldShowsALockAndNoCaret() throws {
        let (tap, desk, sink) = rig()
        desk.focusedElementIsSecureValue = true
        try tap.post(.unicodeText("x"))
        #expect(sink.cues == [.typing(caret: nil, secure: true)])
    }

    @Test func aChordIsForwardedWithoutACursorCue() throws {
        let (tap, desk, sink) = rig()
        try tap.post(.chord("cmd+s"))
        #expect(desk.postedEvents == [.chord("cmd+s")])
        #expect(sink.cues.isEmpty)
    }

    @Test func realPointerInputRaisesTheHIDTierAndAXPressDoesNot() async throws {
        let (tap, desk, sink) = rig()
        let target = DesktopControlTarget(windowID: desk.windowID, control: desk.controls[0])
        _ = await tap.accessibilityPress(target)
        #expect(!sink.hidTier, "an AXPress moves nothing")
        try tap.post(.mouseMove(to: DesktopPoint(x: 5, y: 5)))
        #expect(sink.hidTier)
        tap.kill()
        #expect(!sink.hidTier)
    }

    // MARK: AX press

    @Test func anAXPressGlidesToTheControlThenRipples() async {
        let (tap, desk, sink) = rig()
        let control = desk.controls[0]
        let target = DesktopControlTarget(windowID: desk.windowID, control: control)
        // R2: a press resolves against the world model, so the control is read (snapshot) before it is pressed.
        _ = await tap.accessibilitySnapshot()
        let pressed = await tap.accessibilityPress(target)
        #expect(pressed)
        let center = CGPoint(x: control.x + control.width / 2, y: 900 - (control.y + control.height / 2))
        #expect(sink.cues == [.glide(to: center), .click(at: center, kind: .single)])
        #expect(desk.pressedControlIDs == [control.id])
    }

    @Test func theCursorReachesTheTargetOfEveryCommittedStepAtWatch() async {
        let (tap, desk, sink) = rig(speed: .watch)
        for control in desk.controls {
            // A press resolves against the world model: read it first (each press invalidates it).
            _ = await tap.accessibilitySnapshot()
            _ = await tap.accessibilityPress(DesktopControlTarget(windowID: desk.windowID, control: control))
            let center = CGPoint(x: control.x + control.width / 2, y: 900 - (control.y + control.height / 2))
            #expect(sink.position == center, "the cursor ended on \(control.id)")
        }
        #expect(desk.pressedControlIDs.count == desk.controls.count)
    }

    // MARK: Does the action wait?

    @Test func watchWaitsForTheGlideAndTheDwellBeforeAnAXPress() async {
        let (tap, desk, sink) = rig(speed: .watch)
        _ = await tap.accessibilitySnapshot()
        _ = await tap.accessibilityPress(DesktopControlTarget(windowID: desk.windowID, control: desk.controls[0]))
        let glideMs = sink.plans[0].glide.durationMs
        #expect(desk.sleepRequestsMs == [glideMs + 150])
        #expect(glideMs >= 450 && glideMs <= 900)
    }

    @Test func aValueChangeDuringTheWatchDwellStillLetsThePressLandThroughAReWalk() async {
        let (tap, desk, _) = rig(speed: .watch)
        let control = desk.controls[0]
        _ = await tap.accessibilitySnapshot()
        await desk.runLoopTurn()
        let walksBefore = desk.accessibilityWalkCount
        // The app says something changed while the cursor is still dwelling on the control.
        desk.onSleep = {
            desk.emit(.valueChanged("note-body"))
            await desk.runLoopTurn()
        }
        let pressed = await tap.accessibilityPress(DesktopControlTarget(windowID: desk.windowID, control: control))
        #expect(pressed, "the press lands: the map is read again, the same control is still there")
        #expect(desk.pressedControlIDs == [control.id])
        #expect(desk.accessibilityWalkCount > walksBefore, "it landed through a re-walk, not the stale map")
    }

    @Test func defaultAndFastestNeverSleepBeforeAnAction() async {
        for speed in [LiveCursorSpeed.standard, .fastest] {
            let (tap, desk, _) = rig(speed: speed)
            _ = await tap.accessibilitySnapshot()
            _ = await tap.accessibilityPress(DesktopControlTarget(windowID: desk.windowID, control: desk.controls[0]))
            #expect(desk.sleepRequestsMs.isEmpty, "\(speed)")
        }
    }

    @Test func reduceMotionAtWatchKeepsOnlyTheDwell() async {
        let (tap, desk, sink) = rig(speed: .watch, reduce: true)
        _ = await tap.accessibilityPress(DesktopControlTarget(windowID: desk.windowID, control: desk.controls[0]))
        #expect(desk.sleepRequestsMs == [150])
        #expect(sink.plans[0].glide.pathSamples(frameMs: 16).isEmpty)
        #expect(sink.plans[0].ripples.isEmpty)
    }

    // MARK: Kill flag

    @Test func nothingIsPostedAfterTheKillFlag() throws {
        let (tap, desk, sink) = rig()
        try tap.post(.scroll(dy: 100))
        tap.kill()
        for _ in 0..<5 { _ = try? tap.post(.scroll(dy: 100)) }
        _ = try? tap.post(.click(at: DesktopPoint(x: 1, y: 1), rightButton: false, clickCount: 1))
        #expect(desk.postedEvents.count == 1, "zero events after the kill flag")
        #expect(sink.cues.count == 1)
    }

    @Test func aKilledTapThrowsCancelledInsteadOfDroppingTheEventSilently() {
        let (tap, desk, _) = rig()
        tap.kill()
        #expect(throws: DesktopExecutorError.cancelled) { try tap.post(.scroll(dy: 100)) }
        #expect(desk.postedEvents.isEmpty)
        tap.revive()
        #expect(throws: Never.self) { try tap.post(.scroll(dy: 100)) }
        #expect(desk.postedEvents.count == 1, "a revived tap posts again")
    }

    @Test func aKilledTapDoesNotPressControls() async {
        let (tap, desk, _) = rig()
        tap.kill()
        let pressed = await tap.accessibilityPress(DesktopControlTarget(windowID: desk.windowID, control: desk.controls[0]))
        #expect(!pressed)
        #expect(desk.pressedControlIDs.isEmpty)
    }

    @Test func reviveLetsEventsThroughAgain() throws {
        let (tap, desk, _) = rig()
        tap.kill()
        tap.revive()
        try tap.post(.scroll(dy: 1))
        #expect(desk.postedEvents.count == 1)
    }

    // MARK: Pass-through

    @Test func everythingElseDelegatesToTheInnerHost() async {
        let (tap, desk, _) = rig()
        #expect(tap.nowMs() == desk.nowMs())
        #expect(tap.pointerLocation() == desk.pointerLocation())
        let frame = await tap.captureDisplayFrame()
        #expect(frame != nil)
        #expect(desk.captureCount == 1)
        await tap.sleep(milliseconds: 7)
        #expect(desk.sleepRequestsMs == [7])
        // The R2 world-model members must reach the inner host, not fall to the protocol's default no-ops.
        tap.noteSyntheticInput()
        tap.accessibilityInvalidate()
        tap.accessibilityCancelInFlight()
        #expect(desk.syntheticInputNotes == 1, "noteSyntheticInput reaches the inner host")
        #expect(desk.accessibilityInvalidateCount == 1, "accessibilityInvalidate reaches the inner host")
        #expect(desk.accessibilityCancelCount == 1, "accessibilityCancelInFlight reaches the inner host")
    }
}

/// Nested in the Desktop Copilot suite on purpose: these drive the shared executor and agent singletons, and the
/// serialized parent keeps them from running beside the bench and the other integration tests.
extension DesktopCopilotAppTests {
    @MainActor @Suite("Live host tap on the shared executor", .serialized)
    struct LiveHostTapExecutorTests {
        @Test func theProductionDecoratorSeamWrapsAndRestoresTheExecutorHost() throws {
            let executor = DesktopCopilotExecutor.shared
            let desk = SyntheticDesktop()
            let sink = RecordingCursorSink()
            let prior = executor.host
            executor.testingInstallHost(desk)
            defer { executor.testingInstallHost(prior) }
            var tap: LiveHostTap?
            let wrapped = executor.installHostDecorator { inner in
                let made = LiveHostTap(inner: inner, cursor: sink, speed: { .standard }, reduceMotion: { false },
                                       screenHeight: { 900 }, caretRect: { nil })
                tap = made
                return made
            }
            #expect(wrapped === desk)
            let installed = try #require(tap)
            #expect(executor.host === installed)
            executor.removeHostDecorator(installed)
            #expect(executor.host === desk)
        }

        @Test func removingATapRestoresWhatItWrapsNowNotWhatItWrappedAtInstall() throws {
            let executor = DesktopCopilotExecutor.shared
            let desk = SyntheticDesktop()
            let replacement = SyntheticDesktop()
            let sink = RecordingCursorSink()
            let prior = executor.host
            executor.testingInstallHost(desk)
            defer { executor.testingInstallHost(prior) }
            var tap: LiveHostTap?
            _ = executor.installHostDecorator { inner in
                let made = LiveHostTap(inner: inner, cursor: sink, speed: { .standard }, reduceMotion: { false },
                                       screenHeight: { 900 }, caretRect: { nil })
                tap = made
                return made
            }
            let installed = try #require(tap)
            // Something below the tap was changed after it was installed.
            installed.wrappedHost = replacement
            executor.removeHostDecorator(installed)
            #expect(executor.host === replacement, "the host captured at install is stale: the tap's own wrapped host is the truth")
            #expect(!executor.hostChainContains(installed))
        }

        @Test func theKillFlagStopsARealExecutorRunMidStream() async throws {
            let desk = SyntheticDesktop()
            let sink = RecordingCursorSink()
            let tap = LiveHostTap(inner: desk, cursor: sink, speed: { .standard }, reduceMotion: { false },
                                  screenHeight: { 900 }, caretRect: { nil })
            let executor = DesktopCopilotExecutor.shared
            let agent = DesktopCopilotAgent.shared
            let suite = NSTemporaryDirectory() + "zeus.live.tap.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let settings = DesktopCopilotSettings(defaults: defaults)
            settings.enabled = true
            let priorSettings = agent.settings
            let priorHost = executor.host
            agent.settings = settings
            executor.resetSession()
            agent.resetConversation()
            executor.testingInstallHost(tap)
            executor.accessibilityTrustedOverride = { true }
            executor.screenPermissionOverride = { true }
            executor.physicalPointerEnabledOverride = { true }
            executor.counters = DesktopRunCounters()
            defer {
                agent.stop()
                agent.resetConversation()
                agent.settings = priorSettings
                executor.testingInstallHost(priorHost)
                executor.accessibilityTrustedOverride = nil
                executor.screenPermissionOverride = nil
                executor.physicalPointerEnabledOverride = nil
                DesktopOverlayMarksController.shared.clear()
                defaults.removePersistentDomain(forName: suite)
            }
            desk.modelReplies = [
                "\"steps\":[{\"action\":\"scroll\",\"dy\":300}]}",
                "\"steps\":[{\"action\":\"scroll\",\"dy\":300}]}",
                "\"steps\":[{\"action\":\"scroll\",\"dy\":300}]}",
                "\"steps\":[]}",
            ]
            desk.onPost = { _ in
                desk.onPost = nil
                tap.kill()
                agent.stop()
            }
            _ = await agent.run("scroll the synthetic note", fromVoice: false)
            #expect(desk.postedEvents.count == 1, "only the event that triggered the stop reached the system")
            #expect(sink.cues.count == 1)
        }

        /// Builds a tap over whatever the executor's host is now.
        private func installTap(_ executor: DesktopCopilotExecutor, _ sink: RecordingCursorSink) -> (tap: LiveHostTap, wrapped: any DesktopHost) {
            var made: LiveHostTap?
            let wrapped = executor.installHostDecorator { inner in
                let tap = LiveHostTap(inner: inner, cursor: sink, speed: { .standard }, reduceMotion: { false },
                                      screenHeight: { 900 }, caretRect: { nil })
                made = tap
                return tap
            }
            return (made!, wrapped)
        }

        @Test func aTapBuriedUnderALaterOneIsUnlinkedByIdentityAndNeverLeftInstalled() throws {
            let executor = DesktopCopilotExecutor.shared
            let desk = SyntheticDesktop()
            let sink = RecordingCursorSink()
            let prior = executor.host
            executor.testingInstallHost(desk)
            defer { executor.testingInstallHost(prior) }
            let (first, firstWrapped) = installTap(executor, sink)
            let (second, secondWrapped) = installTap(executor, sink)
            #expect(executor.host === second && secondWrapped === first)
            first.kill()
            executor.removeHostDecorator(first)
            #expect(!executor.hostChainContains(first), "the buried tap is out of the chain")
            #expect(executor.hostChainContains(second))
            #expect(second.wrappedHost === desk, "the one above now wraps what the removed one wrapped")
            try second.post(.scroll(dy: 10))
            #expect(desk.postedEvents.count == 1, "input still reaches the machine through the rest of the chain")
            executor.removeHostDecorator(second)
            #expect(executor.host === desk)
        }

        @Test func aDecoratorThatIsNotInTheChainChangesNothing() {
            let executor = DesktopCopilotExecutor.shared
            let desk = SyntheticDesktop()
            let prior = executor.host
            executor.testingInstallHost(desk)
            defer { executor.testingInstallHost(prior) }
            let stranger = LiveHostTap(inner: SyntheticDesktop(), cursor: RecordingCursorSink(), speed: { .standard },
                                       reduceMotion: { false }, screenHeight: { 900 }, caretRect: { nil })
            executor.removeHostDecorator(stranger)
            #expect(executor.host === desk)
            #expect(!executor.hostChainContains(stranger))
        }
    }
}
