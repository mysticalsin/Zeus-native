import Foundation

/// Conversation turn. The UI reads `phase`; only the effects start work.
/// A typed request skips listening and transcription. Speech that is off skips audio buffering.
/// A partial provider reply never becomes `completed`.
public enum AssistantTurnMachine {
    public enum Phase: String, Equatable, Sendable {
        case idle, activating, listening, composing, transcribing, planning, buffering, presenting
        case completed, paused, interrupted, canceled, failed
    }

    public struct State: Equatable, Sendable {
        public var phase: Phase
        public var generation: UInt64
        public var resume: Phase?
        public var speechEnabled: Bool
        public var reason: String?
        public var sawPartial: Bool

        public init(phase: Phase = .idle, generation: UInt64 = 0, resume: Phase? = nil,
                    speechEnabled: Bool = true, reason: String? = nil, sawPartial: Bool = false) {
            self.phase = phase
            self.generation = generation
            self.resume = resume
            self.speechEnabled = speechEnabled
            self.reason = reason
            self.sawPartial = sawPartial
        }

        public var acceptsNewTurn: Bool {
            switch phase {
            case .idle, .completed, .interrupted, .canceled, .failed: return true
            case .activating, .listening, .composing, .transcribing, .planning, .buffering, .presenting, .paused:
                return false
            }
        }
    }

    public enum Event: Equatable, Sendable {
        case activate(speechEnabled: Bool)
        case captureReady
        case compose
        case speechEnded
        case finalTranscript
        case submitTyped
        case planReady
        case audioReady
        case speechDisabled
        case presentFinished(partial: Bool)
        case pause
        case resume
        case interrupt
        case cancel
        case fail(String)
        case restart
    }

    public enum Effect: Equatable, Sendable {
        case acknowledge
        case beginCapture
        case transcribe
        case plan
        case bufferAudio
        case skipAudio
        case present
        case invalidate(UInt64)
        case blocked(String)
    }

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        let effects = apply(&state, event)
        return (state, effects)
    }

    private static func apply(_ state: inout State, _ event: Event) -> [Effect] {
        switch event {
        case .activate(let speechEnabled):
            guard state.acceptsNewTurn else {
                return [.blocked("Activation is already in progress.")]
            }
            state.generation &+= 1
            state.phase = .activating
            state.resume = nil
            state.speechEnabled = speechEnabled
            state.reason = nil
            state.sawPartial = false
            return [.acknowledge]
        case .captureReady:
            guard state.phase == .activating else {
                return [.blocked(state.phase == .listening
                    ? "The microphone is already on."
                    : "Capture cannot start before activation.")]
            }
            state.phase = .listening
            state.reason = nil
            return [.beginCapture]
        case .compose:
            switch state.phase {
            case .activating, .listening:
                state.phase = .composing
                state.reason = nil
                return []
            case .composing:
                return [.blocked("The composer is already open.")]
            default:
                return [.blocked("Typing is not available from \(state.phase.rawValue).")]
            }
        case .speechEnded:
            guard state.phase == .listening else {
                return [.blocked("There is no open microphone to finish.")]
            }
            state.phase = .transcribing
            return [.transcribe]
        case .finalTranscript:
            guard state.phase == .transcribing else {
                return [.blocked("A transcript can arrive only while transcribing.")]
            }
            state.phase = .planning
            state.reason = nil
            return [.plan]
        case .submitTyped:
            guard state.phase == .composing else {
                return [.blocked("A typed request starts from the composer, not from \(state.phase.rawValue).")]
            }
            state.phase = .planning
            state.reason = nil
            return [.plan]
        case .planReady:
            guard state.phase == .planning else {
                return [.blocked("There is no plan in progress.")]
            }
            if state.speechEnabled {
                state.phase = .buffering
                return [.bufferAudio]
            }
            state.phase = .presenting
            return [.skipAudio, .present]
        case .audioReady:
            guard state.phase == .buffering else {
                return [.blocked("Audio is not being buffered.")]
            }
            state.phase = .presenting
            return [.present]
        case .speechDisabled:
            state.speechEnabled = false
            if state.phase == .buffering {
                state.phase = .presenting
                return [.skipAudio, .present]
            }
            return []
        case .presentFinished(let partial):
            guard state.phase == .presenting else {
                return [.blocked(state.phase == .completed
                    ? "This turn already finished."
                    : "The turn is not presenting.")]
            }
            if partial {
                state.sawPartial = true
                state.reason = "A partial response is not a completed turn."
                return [.blocked("A partial response is not a completed turn.")]
            }
            state.phase = .completed
            state.reason = nil
            state.resume = nil
            return []
        case .pause:
            guard let resume = pausable(state.phase) else {
                return [.blocked(state.phase == .paused
                    ? "The turn is already paused."
                    : "Nothing is in progress to pause.")]
            }
            state.resume = resume
            state.phase = .paused
            return []
        case .resume:
            guard state.phase == .paused, let resume = state.resume else {
                return [.blocked("The turn is not paused.")]
            }
            state.phase = resume
            state.resume = nil
            return []
        case .interrupt:
            return end(&state, to: .interrupted, reason: "Interrupted.")
        case .cancel:
            return end(&state, to: .canceled, reason: "Canceled.")
        case .fail(let reason):
            let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return [.blocked("A failure needs a reason.")] }
            return end(&state, to: .failed, reason: text)
        case .restart:
            guard !state.acceptsNewTurn else { return [] }
            let old = state.generation
            state.phase = .interrupted
            state.resume = nil
            state.reason = "Zeus restarted before this turn finished."
            state.generation &+= 1
            return [.invalidate(old)]
        }
    }

    private static func pausable(_ phase: Phase) -> Phase? {
        switch phase {
        case .listening, .composing, .transcribing, .planning, .buffering, .presenting: return phase
        case .idle, .activating, .completed, .paused, .interrupted, .canceled, .failed: return nil
        }
    }

    private static func end(_ state: inout State, to phase: Phase, reason: String) -> [Effect] {
        if state.phase == .completed {
            return [.blocked("This turn already finished.")]
        }
        if state.phase == phase {
            return [.blocked("That already happened.")]
        }
        guard state.phase != .idle else {
            return [.blocked("Nothing is in progress to \(phase.rawValue).")]
        }
        if state.acceptsNewTurn && state.phase != .activating {
            return [.blocked("This turn already finished.")]
        }
        let old = state.generation
        state.phase = phase
        state.resume = nil
        state.reason = reason
        state.generation &+= 1
        return [.invalidate(old)]
    }
}
