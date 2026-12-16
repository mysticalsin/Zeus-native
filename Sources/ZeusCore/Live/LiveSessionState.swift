import Foundation

// The Zeus Live session as a pure reducer (docs/zeus-plan/ZEUS-LIVE-DESIGN.md sections 1, 6 and 7).
// It decides states and names effects. It opens no socket, plays no sound and posts no event: the
// controller in Sources/Zeus/Live carries the effects out. Three rules hold for every state and event:
//   1. No path from a timeout to an approval. `performApprovedStep` follows `approve` and nothing else.
//   2. A takeover from any live state reaches `paused`.
//   3. There is no auto-resume. `paused` ends only on `resume`, `stop`, or the shortcut toggle.

/// The four ways in. All of them call the same `start`.
public enum LiveEntrySource: String, CaseIterable, Sendable {
    case shortcut, wakePhrase, menuBar, notchClick
}

/// The ways out: the stop button, the shortcut again, Escape twice, or "stop listening".
public enum LiveStopSource: String, CaseIterable, Sendable {
    case stopButton, shortcut, doubleEscape, voice
}

/// What the person did to approve. Voice is refused for classes that never accept it (pay, purchase, credentials).
public enum LiveApprovalAct: String, CaseIterable, Sendable {
    case click, keyboard, voice
}

/// The six moments that make a sound.
public enum LiveEarcon: String, CaseIterable, Sendable {
    case start, resumed, needsYou, done, error, stop
}

/// The seven live states. "No session" is `LiveSessionState.phase == nil`.
public enum LivePhase: String, CaseIterable, Sendable {
    case listening, preparing, acting, asking, paused, done, error
}

public struct LiveSessionState: Equatable, Sendable {
    /// Nil while no session is running.
    public var phase: LivePhase?
    /// Whether the open confirmation accepts a spoken "yes". False for pay, purchase and credential-adjacent steps.
    public var allowsVoiceApproval: Bool
    /// When the last single Escape was pressed, for the two-within-a-second rule.
    public var lastEscapeMs: Int?

    public init(phase: LivePhase? = nil, allowsVoiceApproval: Bool = true, lastEscapeMs: Int? = nil) {
        self.phase = phase
        self.allowsVoiceApproval = allowsVoiceApproval
        self.lastEscapeMs = lastEscapeMs
    }

    public static let off = LiveSessionState()
    public var isActive: Bool { phase != nil }
}

public enum LiveEvent: Equatable, Sendable {
    case start(LiveEntrySource)
    /// A partial transcript has been stable long enough to resolve.
    case stablePartial
    case commit
    case stepEnded(moreSteps: Bool)
    case postconditionsPassed
    case runFailed
    case retry
    case reviewRequired(allowsVoice: Bool)
    case approve(LiveApprovalAct, ownEventTag: Bool)
    /// The person cancelled the open confirmation (click or Cancel).
    case cancelConfirmation
    case approvalTimedOut
    case takeover
    case resume
    case stop(LiveStopSource)
    case escape(atMs: Int)
    /// Speech, typing or any sign the person is there. Re-arms the idle timer.
    case userActivity
    case idleTimeout
    case doneTimeout
    case errorTimeout
    case bargeIn
    case pushToTalkReleased
    case finalTranscript
    case typedLine

    public var caseName: String {
        switch self {
        case .start: "start"
        case .stablePartial: "stablePartial"
        case .commit: "commit"
        case .stepEnded: "stepEnded"
        case .postconditionsPassed: "postconditionsPassed"
        case .runFailed: "runFailed"
        case .retry: "retry"
        case .reviewRequired: "reviewRequired"
        case .approve: "approve"
        case .cancelConfirmation: "cancelConfirmation"
        case .approvalTimedOut: "approvalTimedOut"
        case .takeover: "takeover"
        case .resume: "resume"
        case .stop: "stop"
        case .escape: "escape"
        case .userActivity: "userActivity"
        case .idleTimeout: "idleTimeout"
        case .doneTimeout: "doneTimeout"
        case .errorTimeout: "errorTimeout"
        case .bargeIn: "bargeIn"
        case .pushToTalkReleased: "pushToTalkReleased"
        case .finalTranscript: "finalTranscript"
        case .typedLine: "typedLine"
        }
    }

    /// The number of cases. `caseName` is an exhaustive switch, so adding a case without updating it does not compile;
    /// the tests hold this count to the sample list.
    public static let caseCount = 23

    /// One or more representative values for every case, with every payload that changes the outcome.
    public static let samples: [LiveEvent] = buildSamples()

    private static func buildSamples() -> [LiveEvent] {
        var out: [LiveEvent] = []
        for source in LiveEntrySource.allCases { out.append(.start(source)) }
        out.append(.stablePartial)
        out.append(.commit)
        out.append(.stepEnded(moreSteps: true))
        out.append(.stepEnded(moreSteps: false))
        out.append(.postconditionsPassed)
        out.append(.runFailed)
        out.append(.retry)
        out.append(.reviewRequired(allowsVoice: true))
        out.append(.reviewRequired(allowsVoice: false))
        for act in LiveApprovalAct.allCases {
            out.append(.approve(act, ownEventTag: false))
            out.append(.approve(act, ownEventTag: true))
        }
        out.append(.cancelConfirmation)
        out.append(.approvalTimedOut)
        out.append(.takeover)
        out.append(.resume)
        for source in LiveStopSource.allCases { out.append(.stop(source)) }
        out.append(.escape(atMs: 0))
        out.append(.userActivity)
        out.append(.idleTimeout)
        out.append(.doneTimeout)
        out.append(.errorTimeout)
        out.append(.bargeIn)
        out.append(.pushToTalkReleased)
        out.append(.finalTranscript)
        out.append(.typedLine)
        return out
    }
}

public enum LiveEffect: Equatable, Sendable {
    // Start: all of it local, before any socket opens.
    case showStrip
    case fadeCursorIn
    case showBadgeConnecting
    case playEarcon(LiveEarcon)
    case openTransports
    case armIdleTimer(seconds: Int)
    // End.
    case closeTransports
    case clearBadge
    case showEndedNotice(seconds: Double)
    case showIdleNotice(seconds: Int)
    case fadeCursorOut
    case clearGhosts
    // Stop and takeover: the kill flag is always the first effect.
    case setKillFlag
    case cancelRun
    case pauseRun
    case releaseHeldButtons
    case freezeCursorHollow
    // Confirmation.
    case holdConfirmation
    case armApprovalCountdown(seconds: Int)
    case cancelConfirmation
    case showNotSentNotice
    /// Runs the reviewed step. Produced by `approve` and by nothing else.
    case performApprovedStep
    // Turn flow.
    case commitAudio
    case resumeRun(recheckRevision: Bool)
    case retryLastRequest
    case holdNextStepAsGhost
    case duckSpeech
    case voidGhost
    case armDoneTimer(seconds: Double)
    case armErrorTimer(seconds: Double)
}

public struct LiveSessionStep: Equatable, Sendable {
    public var state: LiveSessionState
    public var effects: [LiveEffect]
}

public enum LiveSessionReducer {
    public static let idleSeconds = 90
    public static let approvalSeconds = 24
    public static let doubleEscapeWindowMs = 1_000

    public static func reduce(_ state: LiveSessionState, _ event: LiveEvent) -> LiveSessionStep {
        var next = state
        var effects: [LiveEffect] = []

        func ignore() -> LiveSessionStep { LiveSessionStep(state: state, effects: []) }
        /// `source` nil is the idle end: no stop sound and no "Session ended" notice, the idle notice replaces them.
        func end(_ source: LiveStopSource?) -> LiveSessionStep {
            var out: [LiveEffect] = [.setKillFlag, .cancelRun, .clearGhosts, .closeTransports, .fadeCursorOut, .clearBadge]
            if source != nil { out += [.playEarcon(.stop), .showEndedNotice(seconds: 1.2)] }
            return LiveSessionStep(state: .off, effects: out)
        }

        // No session: only a start does anything.
        guard let phase = state.phase else {
            guard case .start = event else { return ignore() }
            next.phase = .listening
            next.lastEscapeMs = nil
            effects = [.showStrip, .fadeCursorIn, .showBadgeConnecting, .playEarcon(.start), .openTransports,
                       .armIdleTimer(seconds: idleSeconds)]
            return LiveSessionStep(state: next, effects: effects)
        }

        switch event {
        case .start(let source):
            // The shortcut is a toggle. The other entry points do nothing mid-session.
            return source == .shortcut ? end(.shortcut) : ignore()

        case .stop(let source):
            return end(source)

        case .takeover:
            next.phase = .paused
            effects = [.setKillFlag, .pauseRun, .releaseHeldButtons, .freezeCursorHollow]
            if phase == .asking { effects.append(.cancelConfirmation) }
            return LiveSessionStep(state: next, effects: effects)

        case .resume:
            guard phase == .paused else { return ignore() }
            next.phase = .listening
            return LiveSessionStep(state: next, effects: [.resumeRun(recheckRevision: true), .playEarcon(.resumed),
                                                          .armIdleTimer(seconds: idleSeconds)])

        case .escape(let atMs):
            if let last = state.lastEscapeMs, atMs - last >= 0, atMs - last <= doubleEscapeWindowMs {
                return end(.doubleEscape)
            }
            next.lastEscapeMs = atMs
            switch phase {
            case .asking:
                next.phase = .listening
                return LiveSessionStep(state: next, effects: [.cancelConfirmation, .armIdleTimer(seconds: idleSeconds)])
            case .preparing, .acting:
                return LiveSessionStep(state: next, effects: [.voidGhost])
            default:
                return LiveSessionStep(state: next, effects: [])
            }

        case .approve(let act, let ownEventTag):
            guard phase == .asking, !ownEventTag else { return ignore() }
            if act == .voice, !state.allowsVoiceApproval { return ignore() }
            next.phase = .acting
            return LiveSessionStep(state: next, effects: [.performApprovedStep])

        case .cancelConfirmation:
            guard phase == .asking else { return ignore() }
            next.phase = .listening
            return LiveSessionStep(state: next, effects: [.cancelConfirmation, .armIdleTimer(seconds: idleSeconds)])

        case .approvalTimedOut:
            // A timer is never consent: the card cancels and the program pauses until the person acts.
            guard phase == .asking else { return ignore() }
            next.phase = .paused
            return LiveSessionStep(state: next, effects: [.cancelConfirmation, .showNotSentNotice, .pauseRun])

        case .reviewRequired(let allowsVoice):
            guard phase == .preparing || phase == .acting || phase == .listening else { return ignore() }
            next.phase = .asking
            next.allowsVoiceApproval = allowsVoice
            return LiveSessionStep(state: next, effects: [.holdConfirmation, .armApprovalCountdown(seconds: approvalSeconds),
                                                          .playEarcon(.needsYou)])

        case .stablePartial:
            guard phase == .listening || phase == .done || phase == .error else { return ignore() }
            next.phase = .preparing
            return LiveSessionStep(state: next, effects: [])

        case .finalTranscript, .typedLine:
            switch phase {
            case .listening, .done, .error:
                next.phase = .preparing
                return LiveSessionStep(state: next, effects: [.armIdleTimer(seconds: idleSeconds)])
            case .preparing, .acting:
                return LiveSessionStep(state: next, effects: [.armIdleTimer(seconds: idleSeconds)])
            case .asking, .paused:
                return ignore()
            }

        case .commit:
            guard phase == .preparing || phase == .listening else { return ignore() }
            next.phase = .acting
            return LiveSessionStep(state: next, effects: [])

        case .stepEnded(let moreSteps):
            guard phase == .acting else { return ignore() }
            if moreSteps { return LiveSessionStep(state: next, effects: []) }
            next.phase = .listening
            return LiveSessionStep(state: next, effects: [.armIdleTimer(seconds: idleSeconds)])

        case .postconditionsPassed:
            guard phase == .acting || phase == .preparing else { return ignore() }
            next.phase = .done
            return LiveSessionStep(state: next, effects: [.playEarcon(.done), .armDoneTimer(seconds: 1.5)])

        case .doneTimeout:
            guard phase == .done else { return ignore() }
            next.phase = .listening
            return LiveSessionStep(state: next, effects: [.armIdleTimer(seconds: idleSeconds)])

        case .runFailed:
            guard phase == .preparing || phase == .acting || phase == .listening else { return ignore() }
            next.phase = .error
            return LiveSessionStep(state: next, effects: [.playEarcon(.error), .fadeCursorOut, .armErrorTimer(seconds: 8)])

        case .retry:
            guard phase == .error else { return ignore() }
            next.phase = .preparing
            return LiveSessionStep(state: next, effects: [.retryLastRequest])

        case .errorTimeout:
            guard phase == .error else { return ignore() }
            next.phase = .listening
            return LiveSessionStep(state: next, effects: [.armIdleTimer(seconds: idleSeconds)])

        case .idleTimeout:
            // Only a quiet session with no running task ends. A question or a pause waits for the person.
            guard phase == .listening || phase == .done else { return ignore() }
            var ending = end(nil)
            ending.effects += [.showIdleNotice(seconds: 10)]
            return ending

        case .userActivity:
            return LiveSessionStep(state: next, effects: [.armIdleTimer(seconds: idleSeconds)])

        case .bargeIn:
            guard phase == .acting else { return ignore() }
            next.phase = .preparing
            return LiveSessionStep(state: next, effects: [.duckSpeech, .holdNextStepAsGhost])

        case .pushToTalkReleased:
            switch phase {
            case .listening, .done, .error, .preparing:
                next.phase = .preparing
                return LiveSessionStep(state: next, effects: [.commitAudio, .armIdleTimer(seconds: idleSeconds)])
            case .acting, .asking, .paused:
                return ignore()
            }
        }
    }
}
