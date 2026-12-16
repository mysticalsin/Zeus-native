import Foundation
import Testing
@testable import ZeusCore

/// The Zeus Live reducer table: every state against every event (docs/zeus-plan/ZEUS-LIVE-DESIGN.md sections 1, 6, 7).
@Suite("Live session reducer")
struct LiveSessionStateTests {
    private func state(_ phase: LivePhase?, allowsVoice: Bool = true) -> LiveSessionState {
        LiveSessionState(phase: phase, allowsVoiceApproval: allowsVoice)
    }

    private func run(_ start: LiveSessionState, _ events: [LiveEvent]) -> (LiveSessionState, [LiveEffect]) {
        var current = start
        var effects: [LiveEffect] = []
        for event in events {
            let step = LiveSessionReducer.reduce(current, event)
            current = step.state
            effects += step.effects
        }
        return (current, effects)
    }

    // MARK: Shape

    @Test func thereAreSevenLiveStates() {
        #expect(LivePhase.allCases.count == 7)
        #expect(Set(LivePhase.allCases.map(\.rawValue)) ==
                ["listening", "preparing", "acting", "asking", "paused", "done", "error"])
    }

    @Test func theSampleListCoversEveryEventCase() {
        let names = Set(LiveEvent.samples.map(\.caseName))
        #expect(names.count == LiveEvent.caseCount)
        #expect(LiveEvent.samples.count >= LiveEvent.caseCount)
    }

    // MARK: Start

    @Test func startFromEveryEntryPointListensAndAcknowledgesLocallyFirst() {
        for source in LiveEntrySource.allCases {
            let step = LiveSessionReducer.reduce(state(nil), .start(source))
            #expect(step.state.phase == .listening)
            let kinds = step.effects
            let showIndex = kinds.firstIndex(of: .showStrip)
            let socketIndex = kinds.firstIndex(of: .openTransports)
            #expect(showIndex != nil && socketIndex != nil)
            #expect(showIndex! < socketIndex!, "the strip shows before any socket opens (\(source))")
            #expect(kinds.contains(.fadeCursorIn))
            #expect(kinds.contains(.showBadgeConnecting))
            #expect(kinds.contains(.playEarcon(.start)))
        }
    }

    @Test func theShortcutTogglesAnActiveSessionOff() {
        let step = LiveSessionReducer.reduce(state(.listening), .start(.shortcut))
        #expect(step.state.phase == nil)
        #expect(step.effects.contains(.closeTransports))
    }

    @Test func otherEntryPointsDoNothingWhileASessionIsActive() {
        for source in [LiveEntrySource.menuBar, .notchClick, .wakePhrase] {
            let step = LiveSessionReducer.reduce(state(.acting), .start(source))
            #expect(step.state.phase == .acting)
            #expect(step.effects.isEmpty)
        }
    }

    // MARK: Phase flow

    @Test func theNormalTurnWalksListeningPreparingActingDoneListening() {
        var current = state(nil)
        let events: [(LiveEvent, LivePhase)] = [
            (.start(.menuBar), .listening), (.stablePartial, .preparing), (.commit, .acting),
            (.stepEnded(moreSteps: true), .acting), (.postconditionsPassed, .done), (.doneTimeout, .listening),
        ]
        for (event, expected) in events {
            current = LiveSessionReducer.reduce(current, event).state
            #expect(current.phase == expected, "after \(event.caseName)")
        }
    }

    @Test func aFailedPredicateEntersErrorAndRetryPreparesAgain() {
        let failed = LiveSessionReducer.reduce(state(.acting), .runFailed)
        #expect(failed.state.phase == .error)
        #expect(failed.effects.contains(.playEarcon(.error)))
        let retried = LiveSessionReducer.reduce(failed.state, .retry)
        #expect(retried.state.phase == .preparing)
        #expect(retried.effects.contains(.retryLastRequest))
        #expect(LiveSessionReducer.reduce(failed.state, .errorTimeout).state.phase == .listening)
    }

    @Test func reviewEntersAskingWithTheCountdownAndNeedsYouSound() {
        let step = LiveSessionReducer.reduce(state(.acting), .reviewRequired(allowsVoice: false))
        #expect(step.state.phase == .asking)
        #expect(step.state.allowsVoiceApproval == false)
        #expect(step.effects.contains(.holdConfirmation))
        #expect(step.effects.contains(.armApprovalCountdown(seconds: 24)))
        #expect(step.effects.contains(.playEarcon(.needsYou)))
    }

    @Test func pushToTalkReleaseInsideASessionCommitsAtKeyUp() {
        let step = LiveSessionReducer.reduce(state(.listening), .pushToTalkReleased)
        #expect(step.effects.contains(.commitAudio))
        #expect(step.state.phase == .preparing)
        // Outside a session the reducer does nothing: push-to-talk keeps its own path.
        let outside = LiveSessionReducer.reduce(state(nil), .pushToTalkReleased)
        #expect(outside.effects.isEmpty)
        #expect(outside.state.phase == nil)
    }

    @Test func typedLinesFollowTheFinalTranscriptPathWithoutEndingTheSession() {
        let typed = LiveSessionReducer.reduce(state(.listening), .typedLine)
        let spoken = LiveSessionReducer.reduce(state(.listening), .finalTranscript)
        #expect(typed.state.phase == spoken.state.phase)
        #expect(typed.state.phase == .preparing)
        #expect(!typed.effects.contains(.closeTransports))
    }

    // MARK: Approval

    @Test func onlyAnExplicitUserActApproves() {
        let acts: [LiveApprovalAct] = [.click, .keyboard, .voice]
        for act in acts {
            let step = LiveSessionReducer.reduce(state(.asking), .approve(act, ownEventTag: false))
            #expect(step.effects.contains(.performApprovedStep))
            #expect(step.state.phase == .acting)
        }
    }

    @Test func anEventCarryingZeusOwnTagNeverApproves() {
        for act in LiveApprovalAct.allCases {
            let step = LiveSessionReducer.reduce(state(.asking), .approve(act, ownEventTag: true))
            #expect(!step.effects.contains(.performApprovedStep))
            #expect(step.state.phase == .asking)
        }
    }

    @Test func voiceApprovalIsRefusedForClassesThatNeverAcceptVoice() {
        let step = LiveSessionReducer.reduce(state(.asking, allowsVoice: false), .approve(.voice, ownEventTag: false))
        #expect(!step.effects.contains(.performApprovedStep))
        #expect(step.state.phase == .asking)
        let click = LiveSessionReducer.reduce(state(.asking, allowsVoice: false), .approve(.click, ownEventTag: false))
        #expect(click.effects.contains(.performApprovedStep))
    }

    @Test func approvalOutsideAskingDoesNothing() {
        for phase in LivePhase.allCases where phase != .asking {
            let step = LiveSessionReducer.reduce(state(phase), .approve(.click, ownEventTag: false))
            #expect(!step.effects.contains(.performApprovedStep), "approve in \(phase)")
        }
        #expect(!LiveSessionReducer.reduce(state(nil), .approve(.click, ownEventTag: false)).effects.contains(.performApprovedStep))
    }

    @Test func noTimeoutEverApprovesAcrossTheWholeTable() {
        let timeouts: [LiveEvent] = [.approvalTimedOut, .idleTimeout, .doneTimeout, .errorTimeout]
        for phase in [LivePhase?.none] + LivePhase.allCases.map({ Optional($0) }) {
            for event in timeouts {
                let step = LiveSessionReducer.reduce(state(phase), event)
                #expect(!step.effects.contains(.performApprovedStep), "\(event.caseName) in \(String(describing: phase))")
                #expect(step.state.phase != .acting || phase == .acting, "a timeout must not start acting from \(String(describing: phase))")
            }
        }
    }

    @Test func approvalTimeoutCancelsAndPausesAndNeverProceeds() {
        let step = LiveSessionReducer.reduce(state(.asking), .approvalTimedOut)
        #expect(step.state.phase == .paused)
        #expect(step.effects.contains(.cancelConfirmation))
        #expect(step.effects.contains(.showNotSentNotice))
        #expect(!step.effects.contains(.performApprovedStep))
    }

    @Test func approvalIsOnlyEverProducedByAnApproveEvent() {
        for phase in [LivePhase?.none] + LivePhase.allCases.map({ Optional($0) }) {
            for event in LiveEvent.samples {
                let step = LiveSessionReducer.reduce(state(phase), event)
                if step.effects.contains(.performApprovedStep) {
                    guard case .approve(_, let own) = event else {
                        Issue.record("\(event.caseName) produced an approval in \(String(describing: phase))")
                        continue
                    }
                    #expect(own == false)
                    #expect(phase == .asking)
                }
            }
        }
    }

    @Test func cancelAndEscapeCancelAnOpenConfirmation() {
        let cancel = LiveSessionReducer.reduce(state(.asking), .cancelConfirmation)
        #expect(cancel.state.phase == .listening)
        #expect(cancel.effects.contains(.cancelConfirmation))
        let escape = LiveSessionReducer.reduce(state(.asking), .escape(atMs: 1_000))
        #expect(escape.effects.contains(.cancelConfirmation))
        #expect(escape.state.phase == .listening)
    }

    // MARK: Takeover, resume

    @Test func takeoverFromEveryLiveStateReachesPaused() {
        for phase in LivePhase.allCases {
            let step = LiveSessionReducer.reduce(state(phase), .takeover)
            #expect(step.state.phase == .paused, "takeover from \(phase)")
            #expect(step.effects.contains(.setKillFlag))
            #expect(step.effects.contains(.releaseHeldButtons))
            #expect(step.effects.contains(.freezeCursorHollow))
        }
    }

    @Test func takeoverWithNoSessionDoesNothing() {
        let step = LiveSessionReducer.reduce(state(nil), .takeover)
        #expect(step.state.phase == nil)
        #expect(step.effects.isEmpty)
    }

    @Test func pausedLeavesOnlyThroughResumeOrStop() {
        let leaving = LiveEvent.samples.filter { LiveSessionReducer.reduce(state(.paused), $0).state.phase != .paused }
        let names = Set(leaving.map(\.caseName))
        #expect(names == ["resume", "stop", "start"], "paused left through \(names)")
    }

    @Test func thereIsNoAutoResume() {
        let timersAndSignals: [LiveEvent] = [
            .approvalTimedOut, .idleTimeout, .doneTimeout, .errorTimeout, .stablePartial, .finalTranscript,
            .typedLine, .pushToTalkReleased, .stepEnded(moreSteps: false), .postconditionsPassed, .commit, .userActivity,
            .bargeIn, .retry, .runFailed,
        ]
        for event in timersAndSignals {
            let step = LiveSessionReducer.reduce(state(.paused), event)
            #expect(step.state.phase == .paused, "\(event.caseName) must not leave paused")
            #expect(!step.effects.contains(.resumeRun(recheckRevision: true)), "\(event.caseName) resumed")
        }
    }

    @Test func resumeRechecksTheWorldRevisionAndListens() {
        let step = LiveSessionReducer.reduce(state(.paused), .resume)
        #expect(step.state.phase == .listening)
        #expect(step.effects.contains(.resumeRun(recheckRevision: true)))
        #expect(step.effects.contains(.playEarcon(.resumed)))
    }

    @Test func resumeOutsidePausedDoesNothing() {
        for phase in LivePhase.allCases where phase != .paused {
            let step = LiveSessionReducer.reduce(state(phase), .resume)
            #expect(step.state.phase == phase)
            #expect(!step.effects.contains(.resumeRun(recheckRevision: true)))
        }
    }

    // MARK: Stop and idle

    @Test func everyStopSourceEndsTheSessionFromEveryState() {
        for phase in LivePhase.allCases {
            for source in LiveStopSource.allCases {
                let step = LiveSessionReducer.reduce(state(phase), .stop(source))
                #expect(step.state.phase == nil, "\(source) from \(phase)")
                #expect(step.effects.contains(.setKillFlag))
                #expect(step.effects.contains(.cancelRun))
                #expect(step.effects.contains(.closeTransports))
                #expect(step.effects.contains(.playEarcon(.stop)))
                #expect(step.effects.contains(.showEndedNotice(seconds: 1.2)))
            }
        }
    }

    @Test func theKillFlagComesBeforeAnythingElseOnStop() {
        let step = LiveSessionReducer.reduce(state(.acting), .stop(.stopButton))
        #expect(step.effects.first == .setKillFlag)
    }

    @Test func escapeTwiceWithinASecondStops() {
        let (first, firstEffects) = run(state(.acting), [.escape(atMs: 10_000)])
        #expect(first.phase == .acting)
        #expect(!firstEffects.contains(.closeTransports))
        let (second, secondEffects) = run(first, [.escape(atMs: 10_900)])
        #expect(second.phase == nil)
        #expect(secondEffects.contains(.closeTransports))
    }

    @Test func escapeTwiceMoreThanASecondApartDoesNotStop() {
        let (end, effects) = run(state(.listening), [.escape(atMs: 10_000), .escape(atMs: 11_200)])
        #expect(end.phase == .listening)
        #expect(!effects.contains(.closeTransports))
    }

    @Test func idleEndsAnIdleSessionWithATenSecondNotice() {
        for phase in [LivePhase.listening, .done] {
            let step = LiveSessionReducer.reduce(state(phase), .idleTimeout)
            #expect(step.state.phase == nil)
            #expect(step.effects.contains(.showIdleNotice(seconds: 10)))
            #expect(step.effects.contains(.closeTransports))
        }
    }

    @Test func idleNeverEndsASessionWithARunningTaskOrAnOpenQuestion() {
        for phase in [LivePhase.preparing, .acting, .asking, .paused] {
            let step = LiveSessionReducer.reduce(state(phase), .idleTimeout)
            #expect(step.state.phase == phase, "idle must not end \(phase)")
        }
    }

    @Test func theIdleTimerIsNinetySecondsAndRearmsOnActivity() {
        #expect(LiveSessionReducer.idleSeconds == 90)
        let start = LiveSessionReducer.reduce(state(nil), .start(.shortcut))
        #expect(start.effects.contains(.armIdleTimer(seconds: 90)))
        let active = LiveSessionReducer.reduce(state(.listening), .userActivity)
        #expect(active.effects.contains(.armIdleTimer(seconds: 90)))
    }

    // MARK: Steering

    @Test func bargeInDuringActingHoldsTheNextStepAndSteers() {
        let step = LiveSessionReducer.reduce(state(.acting), .bargeIn)
        #expect(step.state.phase == .preparing)
        #expect(step.effects.contains(.holdNextStepAsGhost))
        #expect(step.effects.contains(.duckSpeech))
    }

    @Test func aSingleEscapeVoidsTheCurrentGhostWhilePreparing() {
        let step = LiveSessionReducer.reduce(state(.preparing), .escape(atMs: 5_000))
        #expect(step.effects.contains(.voidGhost))
        #expect(step.state.phase == .preparing)
    }

    // MARK: Sequences keep the invariants

    @Test func noSequenceOfNonUserEventsLeavesPausedOrReachesActing() {
        // Everything except the explicit user acts (resume, stop, the shortcut toggle, approve, Escape twice).
        let passive = LiveEvent.samples.filter { !["resume", "stop", "start", "approve", "escape"].contains($0.caseName) }
        var frontier = [state(.paused)]
        for _ in 0..<4 {
            var next: [LiveSessionState] = []
            for current in frontier {
                for event in passive {
                    let step = LiveSessionReducer.reduce(current, event)
                    #expect(step.state.phase == .paused, "\(event.caseName) moved paused to \(String(describing: step.state.phase))")
                    next.append(step.state)
                }
            }
            frontier = Array(next.prefix(40))
        }
    }
}
