import Foundation
import Testing
import ZeusCore
@testable import Zeus

// Doubles for the Zeus Live controller. Nothing here opens a socket, a microphone, a window or a sound:
// the transport, run control, cursor, earcons and clock are all fakes sharing one ordered log.

@MainActor
final class LiveTestLog {
    var lines: [String] = []
    func add(_ line: String) { lines.append(line) }
    func index(of line: String) -> Int? { lines.firstIndex(of: line) }
}

@MainActor
final class FakeLiveTransport: LiveTransport {
    let log: LiveTestLog
    var openCount = 0
    var closeCount = 0
    var committedAudio = 0
    var sentTexts: [String] = []
    var cumulative = LiveTransportReading.zero
    var openResult = true
    var lastOpenStreamsScreen: Bool?
    var lastOpenWithMicrophone: Bool?
    var microphoneClosedCount = 0
    /// While true, `open` does not return: a connect that is still in flight.
    var holdOpen = false
    var onInputTranscript: (@MainActor (String, Bool) -> Void)?
    var onTurnComplete: (@MainActor () -> Void)?
    var onClosed: (@MainActor () -> Void)?
    var onReplyText: (@MainActor (String) -> Void)?

    init(log: LiveTestLog) { self.log = log }

    func open(startIn: LiveStartMode, withMicrophone: Bool, streamsScreen: LiveScreenAllowance) async -> Bool {
        log.add("transport.open")
        openCount += 1
        lastOpenStreamsScreen = streamsScreen.isAllowed
        lastOpenWithMicrophone = withMicrophone
        while holdOpen { await Task.yield() }
        return openResult
    }
    func close() { log.add("transport.close"); closeCount += 1 }
    func closeMicrophone() { microphoneClosedCount += 1 }
    func sendText(_ text: String) { sentTexts.append(text) }
    func commitAudio() { log.add("transport.commitAudio"); committedAudio += 1 }
    func reading() -> LiveTransportReading { cumulative }
}

@MainActor
final class FakeLiveRunControl: LiveRunControl {
    let log: LiveTestLog
    var taskRunning = false
    var approvedSteps = 0
    /// False makes the review refuse the approval (nothing waiting, not painted, or Zeus's own click).
    var approveResult = true
    var kills = 0
    var onTakeover: (@MainActor () -> Void)?
    var onGlobalEscape: (@MainActor () -> Void)?

    init(log: LiveTestLog) { self.log = log }

    var isTaskRunning: Bool { taskRunning }
    func setKillFlag() { log.add("run.kill"); kills += 1 }
    func cancelRun() { log.add("run.cancel") }
    func pauseRun() { log.add("run.pause") }
    func releaseHeldButtons() { log.add("run.release") }
    func resumeRun(recheckRevision: Bool) { log.add("run.resume") }
    func performApprovedStep() -> Bool {
        log.add("run.approved")
        if approveResult { approvedSteps += 1 }
        return approveResult
    }
    func cancelConfirmation() { log.add("run.cancelConfirmation") }
    func undoLast() { log.add("run.undo") }
}

@MainActor
final class FakeLiveCursor: LiveCursorControl {
    let log: LiveTestLog
    init(log: LiveTestLog) { self.log = log }
    func fadeIn() { log.add("cursor.in") }
    func fadeOut() { log.add("cursor.out") }
    func freezeHollow() { log.add("cursor.hollow") }
}

@MainActor
final class FakeLiveEarcons: LiveEarconPlaying {
    var played: [SoundSlot] = []
    let log: LiveTestLog
    init(log: LiveTestLog) { self.log = log }
    func play(_ decision: LiveEarconDecision) { log.add("earcon.\(decision.slot.rawValue)"); played.append(decision.slot) }
}

/// A clock that moves a fixed step on every read and never fires a timer: for timing the controller against an
/// injected clock instead of the wall.
@MainActor
final class SteppingLiveClock: LiveClock {
    private var now = 0.0
    private let stepMs: Double
    init(stepMs: Double) { self.stepMs = stepMs }
    func nowMs() -> Double { now += stepMs; return now }
    func schedule(afterMs delay: Double, _ work: @escaping @MainActor () -> Void) -> LiveTimer { LiveTimer {} }
}

/// A clock the test advances by hand. Timers fire in order of their due time.
@MainActor
final class FakeLiveClock: LiveClock {
    private var now = 1_000.0
    private var timers: [(id: Int, due: Double, work: @MainActor () -> Void)] = []
    private var nextID = 0

    func nowMs() -> Double { now }

    func schedule(afterMs delay: Double, _ work: @escaping @MainActor () -> Void) -> LiveTimer {
        nextID += 1
        let id = nextID
        timers.append((id, now + delay, work))
        return LiveTimer { [weak self] in self?.timers.removeAll { $0.id == id } }
    }

    func advance(byMs milliseconds: Double) {
        let target = now + milliseconds
        while let next = timers.filter({ $0.due <= target }).min(by: { $0.due < $1.due }) {
            now = max(now, next.due)
            timers.removeAll { $0.id == next.id }
            next.work()
        }
        now = target
    }
}

@MainActor
struct LiveRig {
    let log = LiveTestLog()
    let transport: FakeLiveTransport
    let run: FakeLiveRunControl
    let cursor: FakeLiveCursor
    let earcons: FakeLiveEarcons
    let clock = FakeLiveClock()
    let controller: LiveSessionController

    init(settings: LiveSettingsValues = LiveSettingsValues(), modelBytes: @escaping @MainActor () -> Int = { 0 },
         screenAllowed: (@Sendable () -> Bool)? = nil) {
        let log = log
        transport = FakeLiveTransport(log: log)
        run = FakeLiveRunControl(log: log)
        cursor = FakeLiveCursor(log: log)
        earcons = FakeLiveEarcons(log: log)
        controller = LiveSessionController(
            transport: transport, run: run, cursor: cursor, earcons: earcons, clock: clock,
            settings: { settings }, modelBytes: modelBytes, screenAllowed: screenAllowed)
    }

    /// Lets the controller's start-up task (the transport open) run.
    func settle() async {
        for _ in 0..<5 { await Task.yield() }
    }
}

@MainActor @Suite("Live session controller")
struct LiveSessionControllerTests {
    // MARK: Start

    @Test func startShowsTheStripAndCursorBeforeAnySocketOpens() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        let strip = rig.log.index(of: "cursor.in")
        #expect(strip != nil)
        #expect(rig.controller.strip.isVisible)
        #expect(rig.controller.strip.phase == .listening)
        #expect(rig.transport.openCount == 0, "the socket opens after the local acknowledgement, never before")
        await rig.settle()
        let open = rig.log.index(of: "transport.open")
        #expect(open != nil)
        #expect(open! > strip!)
        #expect(rig.log.index(of: "earcon.listenStart")! < open!)
    }

    @Test func theAcknowledgementTakesUnderFiftyMillisecondsOnAnInjectedClock() async {
        func acknowledgement(stepMs: Double) -> Double? {
            let log = LiveTestLog()
            let controller = LiveSessionController(
                transport: FakeLiveTransport(log: log), run: FakeLiveRunControl(log: log), cursor: FakeLiveCursor(log: log),
                earcons: FakeLiveEarcons(log: log), clock: SteppingLiveClock(stepMs: stepMs), settings: { LiveSettingsValues() },
                modelBytes: { 0 })
            controller.start(source: .menuBar)
            defer { controller.stop(source: .stopButton) }
            return controller.lastAcknowledgementMs
        }
        // The controller reads only the injected clock: a 4 ms tick stays under 50, a 60 ms tick does not.
        #expect((acknowledgement(stepMs: 4) ?? 999) < 50)
        #expect((acknowledgement(stepMs: 60) ?? 0) >= 60)
    }

    @Test func everyEntryPointStartsTheSameSession() async {
        for source in LiveEntrySource.allCases {
            let rig = LiveRig()
            rig.controller.start(source: source)
            #expect(rig.controller.strip.phase == .listening, "\(source)")
            await rig.settle()
            #expect(rig.transport.openCount == 1)
        }
    }

    @Test func theBadgeSaysConnectingUntilABytePlays() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        #expect(rig.controller.strip.privacyLabel == "Connecting")
        await rig.settle()
        rig.transport.cumulative = LiveTransportReading(audioBytes: 3_200)
        rig.clock.advance(byMs: 600)
        #expect(rig.controller.strip.privacyLabel == "Live")
        #expect(rig.controller.strip.privacy == .live([.mic]))
    }

    @Test func aFailedConnectionShowsTheErrorStateAndNeverLive() async {
        let rig = LiveRig()
        rig.transport.openResult = false
        rig.controller.start(source: .shortcut)
        await rig.settle()
        #expect(rig.controller.strip.phase == .error)
        #expect(rig.controller.strip.privacy == .onThisMac)
    }

    @Test func textOnlyModeOpensNoMicrophoneOrScreenStream() async {
        var settings = LiveSettingsValues()
        settings.liveStream = false
        let rig = LiveRig(settings: settings)
        rig.controller.start(source: .shortcut)
        await rig.settle()
        #expect(rig.transport.lastOpenStreamsScreen == false)
        #expect(rig.transport.lastOpenWithMicrophone == false)
    }

    // MARK: Stop

    @Test func eachStopPathEndsTheSessionKillFlagFirst() async {
        let stops: [(String, @MainActor (LiveSessionController) -> Void)] = [
            ("button", { $0.stop(source: .stopButton) }),
            ("shortcut", { $0.start(source: .shortcut) }),
            ("voice", { $0.inputTranscript("Stop listening.", isFinal: true) }),
            ("escape twice", { $0.escapePressed(); $0.escapePressed() }),
        ]
        for (name, stop) in stops {
            let rig = LiveRig()
            rig.controller.start(source: .menuBar)
            await rig.settle()
            stop(rig.controller)
            #expect(rig.controller.strip.phase == nil, Comment(rawValue: name))
            #expect(rig.transport.closeCount == 1, Comment(rawValue: name))
            let kill = rig.log.index(of: "run.kill")
            let close = rig.log.index(of: "transport.close")
            #expect(kill != nil && close != nil && kill! < close!, "\(name): the kill flag precedes the close")
            #expect(rig.earcons.played.contains(.listenStop), Comment(rawValue: name))
            #expect(rig.log.index(of: "cursor.out") != nil, Comment(rawValue: name))
        }
    }

    @Test func endedShowsForOnePointTwoSecondsThenTheStripLeaves() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.stop(source: .stopButton)
        #expect(rig.controller.strip.notice == "Session ended")
        #expect(rig.controller.strip.isVisible)
        rig.clock.advance(byMs: 1_300)
        #expect(!rig.controller.strip.isVisible)
    }

    // MARK: Idle

    @Test func ninetySecondsOfSilenceEndsTheSessionWithATenSecondNotice() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.clock.advance(byMs: 89_000)
        #expect(rig.controller.strip.phase == .listening)
        rig.clock.advance(byMs: 1_500)
        #expect(rig.controller.strip.phase == nil)
        #expect(rig.controller.strip.notice?.contains("no activity") == true)
        #expect(rig.controller.strip.isVisible)
        rig.clock.advance(byMs: 10_100)
        #expect(!rig.controller.strip.isVisible)
        #expect(rig.run.approvedSteps == 0, "an idle end never approves anything")
    }

    @Test func activityRestartsTheIdleClock() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.clock.advance(byMs: 80_000)
        rig.controller.inputTranscript("hello", isFinal: false)
        rig.clock.advance(byMs: 80_000)
        #expect(rig.controller.strip.phase != nil)
    }

    @Test func aRunningTaskNeverIdlesOut() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.statusChanged("Clicking...")
        rig.run.taskRunning = true
        rig.clock.advance(byMs: 300_000)
        #expect(rig.controller.strip.phase == .acting)
    }

    // MARK: Voice and text in one session

    @Test func voiceAndTextShareOneSessionWithNoReconnect() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.inputTranscript("open the", isFinal: false)
        rig.controller.submitText("rename the file")
        rig.controller.inputTranscript("and scroll down", isFinal: true)
        rig.controller.submitText("then stop")
        #expect(rig.transport.openCount == 1)
        #expect(rig.transport.closeCount == 0)
        #expect(rig.transport.sentTexts == ["rename the file", "then stop"])
        #expect(rig.controller.strip.phase != nil)
    }

    @Test func aTypedLineTakesTheSamePathAsAFinalTranscript() async {
        let typed = LiveRig(), spoken = LiveRig()
        for rig in [typed, spoken] { rig.controller.start(source: .shortcut) }
        await typed.settle(); await spoken.settle()
        typed.controller.submitText("scroll down")
        spoken.controller.inputTranscript("scroll down", isFinal: true)
        #expect(typed.controller.strip.phase == spoken.controller.strip.phase)
        #expect(typed.controller.strip.phase == .preparing)
    }

    @Test func theStripShowsTheLastEightWordsOfAPartial() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.inputTranscript("one two three four five six seven eight nine ten", isFinal: false)
        #expect(rig.controller.strip.partialTranscript == "three four five six seven eight nine ten")
        #expect(LiveStripModel.tail(of: "a b c", words: 8) == "a b c")
    }

    @Test func aTurnThatEndsWithNoTaskReturnsToListening() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.inputTranscript("what time is it", isFinal: true)
        #expect(rig.controller.strip.phase == .preparing)
        rig.controller.turnCompleted()
        #expect(rig.controller.strip.phase == .listening)
    }

    // MARK: Push to talk inside Live

    @Test func pushToTalkReleaseInsideASessionCommitsAtKeyUp() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.pushToTalkReleased()
        #expect(rig.transport.committedAudio == 1)
        #expect(rig.controller.strip.phase == .preparing)
    }

    @Test func pushToTalkOutsideASessionOpensNothing() async {
        let rig = LiveRig()
        rig.controller.pushToTalkReleased()
        await rig.settle()
        #expect(rig.transport.openCount == 0)
        #expect(rig.transport.committedAudio == 0)
        #expect(!rig.controller.strip.isVisible)
    }

    // MARK: Takeover, approval

    @Test func aTakeoverPausesFreezesTheCursorAndNeverAutoResumes() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.statusChanged("Clicking...")
        rig.run.onTakeover?()
        #expect(rig.controller.strip.phase == .paused)
        #expect(rig.controller.strip.statusWord == "You have control")
        #expect(rig.log.index(of: "run.kill") != nil)
        #expect(rig.log.index(of: "run.release") != nil)
        #expect(rig.log.index(of: "cursor.hollow") != nil)
        rig.clock.advance(byMs: 3_600_000)
        #expect(rig.controller.strip.phase == .paused, "an hour later it is still paused")
        rig.controller.inputTranscript("something else entirely", isFinal: true)
        #expect(rig.controller.strip.phase == .paused)
        rig.controller.inputTranscript("continue", isFinal: true)
        #expect(rig.controller.strip.phase == .listening)
    }

    @Test func theTodayStatusStringForATakeoverPauses() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.statusChanged("Paused · You took control.")
        #expect(rig.controller.strip.phase == .paused)
    }

    @Test func anApprovalNeedsAnExplicitActAndATimeoutNeverApproves() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.reviewRequired(allowsVoice: true)
        #expect(rig.controller.strip.phase == .asking)
        #expect(rig.controller.strip.statusWord == "Needs you")
        rig.clock.advance(byMs: 23_000)
        #expect(rig.controller.strip.phase == .asking)
        rig.clock.advance(byMs: 2_000)
        #expect(rig.controller.strip.phase == .paused)
        #expect(rig.run.approvedSteps == 0)
        #expect(rig.log.index(of: "run.cancelConfirmation") != nil)
    }

    @Test func aClickApprovesOnceAndZeusOwnEventsNeverDo() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.reviewRequired(allowsVoice: false)
        rig.controller.approve(.click, ownEventTag: true)
        #expect(rig.run.approvedSteps == 0)
        rig.controller.approve(.voice, ownEventTag: false)
        #expect(rig.run.approvedSteps == 0, "this class never accepts voice")
        rig.controller.approve(.click, ownEventTag: false)
        #expect(rig.run.approvedSteps == 1)
    }

    @Test func theApprovalCountdownIsShownOnTheStrip() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.reviewRequired(allowsVoice: true)
        #expect(rig.controller.strip.approvalSecondsLeft == 24)
        rig.clock.advance(byMs: 4_100)
        #expect(rig.controller.strip.approvalSecondsLeft == 20)
    }

    // MARK: Earcons

    @Test func earconsFollowTheMomentsAndOneSwitchTurnsThemOff() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.reviewRequired(allowsVoice: true)
        rig.controller.approve(.click, ownEventTag: false)
        rig.controller.statusChanged("Done")
        #expect(rig.earcons.played == [.listenStart, .request, .voiceDone])

        var off = LiveSettingsValues()
        off.earconsOn = false
        let quiet = LiveRig(settings: off)
        quiet.controller.start(source: .shortcut)
        await quiet.settle()
        quiet.controller.stop(source: .stopButton)
        #expect(quiet.earcons.played.isEmpty)
    }

    // MARK: Review findings: a run that ends (typed, never a sentence)

    /// Every real outcome of a Live tool call, with the status text the agent really emits for it.
    private func drive(_ rig: LiveRig, status: String, outcome: LiveRunOutcome) async {
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.statusChanged("Clicking...")
        #expect(rig.controller.strip.phase == .acting)
        rig.controller.statusChanged(status)
        rig.controller.runEnded(outcome)
    }

    @Test func theLiveToolPathsRealStringsAloneNeverLeaveActing() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.statusChanged("Clicking...")
        rig.controller.statusChanged("Done.")
        #expect(rig.controller.strip.phase == .acting, "the agent says Done. with a period, which the status reader never matched")
        rig.controller.statusChanged(DesktopActionGuardPolicy.changedMessage)
        #expect(rig.controller.strip.phase == .acting)
    }

    @Test func everyRealRunOutcomeLeavesActingSoTheIdleTimeoutEndsTheSession() async {
        let outcomes: [(String, String, LiveRunOutcome)] = [
            ("success", "Done.", .succeeded),
            ("guard refusal", DesktopActionGuardPolicy.uncertainMessage, .guardRefused),
            ("error", "Paused · That action had no visible effect.", .failed),
            ("stop", "Stopped.", .stopped),
        ]
        for (name, status, outcome) in outcomes {
            let rig = LiveRig()
            await drive(rig, status: status, outcome: outcome)
            #expect(rig.controller.strip.phase != .acting, Comment(rawValue: name))
            var waited = 0
            while rig.controller.strip.phase != nil, waited < 200 {
                rig.clock.advance(byMs: 1_000)
                waited += 1
            }
            #expect(rig.controller.strip.phase == nil, "\(name): ninety quiet seconds end the session")
            #expect(rig.controller.strip.notice?.contains("no activity") == true, Comment(rawValue: name))
            #expect(rig.transport.closeCount == 1, Comment(rawValue: name))
        }
    }

    @Test func eachOutcomeLandsOnItsOwnPhase() async {
        let success = LiveRig()
        await drive(success, status: "Done.", outcome: .succeeded)
        #expect(success.controller.strip.phase == .done)
        let refused = LiveRig()
        await drive(refused, status: DesktopActionGuardPolicy.uncertainMessage, outcome: .guardRefused)
        #expect(refused.controller.strip.phase == .listening, "the model was told and may try again")
        let failed = LiveRig()
        await drive(failed, status: "Paused · That action had no visible effect.", outcome: .failed)
        #expect(failed.controller.strip.phase == .error)
        let stopped = LiveRig()
        await drive(stopped, status: "Stopped.", outcome: .stopped)
        #expect(stopped.controller.strip.phase == .listening)
    }

    @Test func aTakeoverOutcomeIsLeftToTheTakeoverPath() async {
        let rig = LiveRig()
        await drive(rig, status: "Paused · You took control.", outcome: .tookControl)
        #expect(rig.controller.strip.phase == .paused)
    }

    @Test func aTurnThatEndsWhileActingWithNothingRunningReturnsToListening() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.statusChanged("Clicking...")
        rig.controller.turnCompleted()
        #expect(rig.controller.strip.phase == .listening)
        rig.controller.statusChanged("Clicking...")
        rig.run.taskRunning = true
        rig.controller.turnCompleted()
        #expect(rig.controller.strip.phase == .acting, "a task still running keeps the turn open")
    }

    // MARK: Review findings: Retry and a dropped socket

    @Test func retryAfterAFailedConnectReopensTheTransportAndListens() async {
        let rig = LiveRig()
        rig.transport.openResult = false
        rig.controller.start(source: .shortcut)
        await rig.settle()
        #expect(rig.controller.strip.phase == .error)
        rig.transport.openResult = true
        rig.controller.retry()
        #expect(rig.controller.strip.phase == .preparing)
        await rig.settle()
        #expect(rig.transport.openCount == 2, "Retry opens the connection again")
        #expect(rig.controller.strip.phase == .listening, "and does not stick on Thinking")
    }

    @Test func retryAfterALostRequestSendsItAgainOnceReconnected() async {
        let rig = LiveRig()
        rig.transport.openResult = false
        rig.controller.start(source: .shortcut)
        rig.controller.submitText("rename the file")
        await rig.settle()
        #expect(rig.controller.strip.phase == .error)
        rig.transport.openResult = true
        rig.controller.retry()
        await rig.settle()
        #expect(rig.transport.sentTexts == ["rename the file", "rename the file"])
        #expect(rig.controller.strip.phase == .preparing, "the model is working on the resent request")
    }

    @Test func aDroppedSocketShowsTheErrorNotListeningAndRetryReconnects() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        #expect(rig.controller.strip.phase == .listening)
        rig.transport.onClosed?()
        #expect(rig.controller.strip.phase == .error)
        rig.controller.retry()
        await rig.settle()
        #expect(rig.transport.openCount == 2)
        #expect(rig.controller.strip.phase == .listening)
    }

    @Test func aSocketThatDiesWhilePausedIsNotResumedOnto() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.run.onTakeover?()
        rig.transport.onClosed?()
        #expect(rig.controller.strip.phase == .paused)
        rig.controller.resumeByPerson()
        #expect(rig.controller.strip.phase == .error, "resuming onto a dead socket would say Listening to nobody")
    }

    // MARK: Review findings: a refused approval

    @Test func aRefusedApprovalStaysOnNeedsYouAndKeepsTheCountdown() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.reviewRequired(allowsVoice: true)
        rig.run.approveResult = false
        rig.controller.approve(.click, ownEventTag: false)
        #expect(rig.controller.strip.phase == .asking, "the step did not run, so the strip must not say Working")
        #expect(rig.run.approvedSteps == 0)
        #expect(rig.controller.strip.approvalSecondsLeft != nil, "the countdown is still running")
        rig.run.approveResult = true
        rig.controller.approve(.click, ownEventTag: false)
        #expect(rig.controller.strip.phase == .acting)
        #expect(rig.run.approvedSteps == 1)
    }

    // MARK: Review findings: the request spoken with the wake phrase

    @Test func theRequestSpokenWithTheWakePhraseOpensTheSessionAndIsSent() async {
        let rig = LiveRig()
        rig.controller.start(source: .wakePhrase, initialRequest: "  open notes  ")
        #expect(rig.transport.sentTexts.isEmpty, "nothing goes out before the connection is open")
        await rig.settle()
        #expect(rig.transport.sentTexts == ["open notes"])
        #expect(rig.controller.strip.phase == .preparing)
        let blank = LiveRig()
        blank.controller.start(source: .wakePhrase, initialRequest: "   ")
        await blank.settle()
        #expect(blank.transport.sentTexts.isEmpty)
        #expect(blank.controller.strip.phase == .listening)
    }

    // MARK: Re-review: a dead socket never goes back to Listening

    @Test func aDroppedSocketStaysOnTheErrorInsteadOfReturningToListeningOnADeadTransport() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.transport.onClosed?()
        #expect(rig.controller.strip.phase == .error)
        rig.clock.advance(byMs: 60_000)
        #expect(rig.controller.strip.phase == .error, "the error timer must not say Listening to a socket that is gone")
        rig.controller.submitText("rename the file")
        #expect(rig.controller.strip.phase != .preparing, "typed text must not stick on Thinking with nothing to answer it")
        rig.controller.retry()
        await rig.settle()
        #expect(rig.transport.openCount == 2, "Retry still reconnects")
        #expect(rig.transport.sentTexts == ["rename the file"], "and sends the request that had nowhere to go")
        #expect(rig.controller.strip.phase == .preparing)
    }

    @Test func aFailedStepStillReturnsToListeningOnALiveTransport() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.runEnded(.failed)
        #expect(rig.controller.strip.phase == .error)
        rig.clock.advance(byMs: 60_000)
        #expect(rig.controller.strip.phase == .listening, "the connection is fine, so the error timer returns to Listening")
    }

    // MARK: Re-review: what the session said does not outlive it

    @Test func endingASessionClearsTheExchangesAndTheRequestRetryWouldResend() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.controller.submitText("rename the file")
        #expect(rig.controller.strip.exchanges == ["rename the file"])
        rig.controller.stop(source: .stopButton)
        #expect(rig.controller.strip.exchanges.isEmpty, "the hover list must not carry the last session's words")
        rig.transport.openResult = false
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.transport.openResult = true
        rig.controller.retry()
        await rig.settle()
        #expect(rig.transport.sentTexts == ["rename the file"], "Retry in a new session never resends the old one's request")
    }

    // MARK: Re-review: the microphone, not the session, owns the talk key

    @Test func theMicrophoneIsOpenOnlyInAVoiceSessionThatHasConnected() async {
        let voice = LiveRig()
        #expect(voice.controller.microphoneOpen == false)
        voice.controller.start(source: .shortcut)
        await voice.settle()
        #expect(voice.controller.microphoneOpen, "a voice session has the microphone open")
        voice.controller.stop(source: .stopButton)
        #expect(voice.controller.microphoneOpen == false)

        var text = LiveSettingsValues()
        text.startIn = .text
        let typed = LiveRig(settings: text)
        typed.controller.start(source: .shortcut)
        await typed.settle()
        #expect(typed.controller.isActive)
        #expect(typed.controller.microphoneOpen == false, "a text session has no microphone, so it must not swallow the talk key")
    }

    // MARK: Re-review 2: a dead transport ends the session after a bounded wait

    @Test func aTransportThatStaysDeadEndsTheSessionAfterABoundedWait() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.transport.onClosed?()
        #expect(rig.controller.strip.phase == .error)
        rig.clock.advance(byMs: 60_000)
        #expect(rig.controller.isActive, "still waiting for Retry a minute in")
        rig.clock.advance(byMs: 120_000)
        #expect(rig.controller.isActive == false, "an error on a dead connection must not hold the strip and the keys forever")
    }

    // MARK: Re-review 3

    @Test func retryWhileTheReconnectIsStillOpeningDoesNotEndTheSession() async {
        let rig = LiveRig()
        rig.controller.start(source: .shortcut)
        await rig.settle()
        rig.transport.onClosed?()
        rig.clock.advance(byMs: 60_000)
        rig.transport.holdOpen = true
        rig.controller.retry()
        await rig.settle()
        rig.clock.advance(byMs: 130_000)
        #expect(rig.controller.isActive, "a Retry that is still connecting must not be cut by the dead-transport timer")
        rig.transport.holdOpen = false
        await rig.settle()
        #expect(rig.controller.isActive)
    }

    @Test func switchingLiveStreamOffMidSessionClosesTheMicrophone() async {
        let on = LiveSwitch(true)
        let rig = LiveRig(screenAllowed: { on.value })
        rig.controller.start(source: .shortcut)
        await rig.settle()
        #expect(rig.controller.microphoneOpen, "voice mode starts with the microphone open")
        rig.controller.applyLiveStreamSetting()
        #expect(rig.controller.microphoneOpen && rig.transport.microphoneClosedCount == 0, "switch still on: nothing closes")
        on.value = false
        rig.controller.applyLiveStreamSetting()
        #expect(!rig.controller.microphoneOpen, "the setting says voice and screen: off stops the voice too")
        #expect(rig.transport.microphoneClosedCount == 1)
        rig.controller.applyLiveStreamSetting()
        #expect(rig.transport.microphoneClosedCount == 1, "closed once, not on every poll")
        #expect(rig.controller.isActive, "the session itself carries on as text")
    }
}

/// A switch a test flips while a closure that reads it is already installed.
final class LiveSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool
    init(_ value: Bool) { stored = value }
    var value: Bool {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
