import Foundation

/// One product session. Child machines stay authoritative; this reducer keeps them from disagreeing.
/// The turn is not "listening" unless input capture is actually on.
public enum AssistantSession {
    public struct State: Equatable, Sendable {
        public var turn: AssistantTurnMachine.State
        public var input: AssistantInputMachine.State
        public var output: AssistantOutputMachine.State
        public var context: AssistantContextMachine.State
        public var approval: AssistantApprovalMachine.State
        public var job: AssistantJobMachine.State
        public var routine: AssistantRoutineMachine.State
        public var dictation: AssistantDictation.Decision?
        public var draft: String
        public var submitted: String
        public var shortcutChord: String
        public var shortcutLatched: Bool
        public var telemetry: AssistantTelemetry

        public init() {
            turn = AssistantTurnMachine.State()
            input = AssistantInputMachine.State()
            output = AssistantOutputMachine.State()
            context = AssistantContextMachine.State()
            approval = AssistantApprovalMachine.State()
            job = AssistantJobMachine.State()
            routine = AssistantRoutineMachine.State()
            dictation = nil
            draft = ""
            submitted = ""
            shortcutChord = ""
            shortcutLatched = false
            telemetry = AssistantTelemetry()
        }
    }

    public enum Event: Equatable, Sendable {
        case pressTalk
        case hotkey(AssistantHotkey, down: Bool)
        case permissionGranted
        case permissionDenied
        case permissionRevoked
        case deviceUnavailable
        case captureDidStart
        case partial(String)
        case endSpeech
        case finalTranscript(String)
        case recognitionUnavailable
        case submitTyped(text: String, connected: Bool)
        case providerFailed
        case planReady
        case audioReady
        case playbackFinished(partial: Bool)
        case pause
        case resume
        case cancel
        case interrupt
        case restart
        case dictate(AssistantDictation.Destination, method: AssistantDictation.Method, text: String)
        case output(AssistantOutputMachine.Event)
        case context(AssistantContextMachine.Event)
        case approval(AssistantApprovalMachine.Event)
        case job(AssistantJobMachine.Event)
        case routine(AssistantRoutineMachine.Event)
    }

    public enum Effect: Equatable, Sendable {
        case turn(AssistantTurnMachine.Effect)
        case input(AssistantInputMachine.Effect)
        case output(AssistantOutputMachine.Effect)
        case context(AssistantContextMachine.Effect)
        case approval(AssistantApprovalMachine.Effect)
        case job(AssistantJobMachine.Effect)
        case routine(AssistantRoutineMachine.Effect)
        case preserveDraft(String)
        case retainDictation(String)
        case blocked(String)
    }

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        var effects: [Effect] = []
        switch event {
        case .hotkey(let hotkey, let down):
            var current = hotkey
            if hotkey.chord == state.shortcutChord {
                current.latched = state.shortcutLatched
            }
            let (next, result) = current.press(down: down)
            state.shortcutChord = next.chord
            state.shortcutLatched = next.latched
            switch result {
            case .once:
                return reduce(state, .pressTalk)
            case .released:
                return (state, [])
            case .blocked(let reason):
                return (state, [.blocked(reason)])
            }
        case .pressTalk:
            // Activate the turn before capture. A typed turn that is already in flight
            // must not emit startCapture and then leave it with no turn to finish.
            guard state.turn.acceptsNewTurn else {
                effects.append(.blocked("A turn is already in progress."))
                break
            }
            effects += applyTurn(&state, .activate(speechEnabled: true))
            if state.input.mode != .talk,
               state.input.phase != .capturing, state.input.phase != .finalizing {
                let (selected, _) = AssistantInputMachine.reduce(state.input, .select(.talk))
                state.input = selected
            }
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .userRequestCapture)
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.input.showsListening {
                effects += applyTurn(&state, .captureReady)
            }
            _ = state.telemetry.record("activation")
        case .permissionGranted:
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .permissionGranted)
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.input.showsListening {
                effects += applyTurn(&state, .captureReady)
                _ = state.telemetry.record("capture")
            }
        case .permissionDenied:
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .permissionDenied)
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.turn.phase == .activating {
                effects += applyTurn(&state, .fail("Microphone access is off. You can type instead."))
            }
        case .permissionRevoked:
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .permissionRevoked)
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.turn.phase == .listening {
                effects += applyTurn(&state, .fail("Microphone access was revoked. You can type instead."))
            }
        case .deviceUnavailable:
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .deviceUnavailable)
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.turn.phase == .listening || state.turn.phase == .activating || state.turn.phase == .transcribing {
                let reason = state.input.reason ?? "The selected input device is unavailable."
                effects += applyTurn(&state, .fail(reason))
            }
        case .captureDidStart:
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .beginCapture)
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.input.showsListening { effects += applyTurn(&state, .captureReady) }
        case .partial(let text):
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .partial(text))
            state.input = input
            effects += inputEffects.map(Effect.input)
        case .endSpeech:
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .endOfSpeech)
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.input.phase == .finalizing {
                effects += applyTurn(&state, .speechEnded)
            } else if inputEffects.contains(.noSubmit) {
                effects += releaseHeardNothing(&state, reason: state.input.reason ?? "No speech was heard.")
            }
        case .finalTranscript(let text):
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .finalTranscript(text))
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.input.finalText != nil {
                if state.turn.phase == .listening {
                    effects += applyTurn(&state, .speechEnded)
                }
                effects += applyTurn(&state, .finalTranscript)
                _ = state.telemetry.record("transcript")
            } else if inputEffects.contains(.noSubmit) {
                effects += releaseHeardNothing(&state, reason: state.input.reason ?? "No speech was recognized.")
            }
        case .recognitionUnavailable:
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .recognitionUnavailable)
            state.input = input
            effects += inputEffects.map(Effect.input)
            if state.turn.phase == .listening || state.turn.phase == .activating || state.turn.phase == .transcribing {
                effects += applyTurn(&state, .fail("Speech recognition is unavailable. You can type instead."))
            }
        case .submitTyped(let text, let connected):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return (state, [.blocked("The composer is empty.")]) }
            if !connected {
                state.draft = AssistantTypedComposer.restore(current: state.draft, submitted: trimmed, providerAccepted: false)
                effects.append(.preserveDraft(state.draft))
                return (state, effects)
            }
            // A second send while planning (or any open turn) must not clear the
            // composer or replace the line already accepted.
            guard state.turn.acceptsNewTurn else {
                state.draft = AssistantTypedComposer.restore(current: state.draft, submitted: trimmed, providerAccepted: false)
                effects.append(.preserveDraft(state.draft))
                effects.append(.blocked("A turn is already in progress."))
                return (state, effects)
            }
            if state.turn.acceptsNewTurn {
                if state.input.phase != .capturing, state.input.phase != .finalizing {
                    let (selected, _) = AssistantInputMachine.reduce(state.input, .select(.type))
                    state.input = selected
                }
                effects += applyTurn(&state, .activate(speechEnabled: state.turn.speechEnabled))
            }
            effects += applyTurn(&state, .compose)
            effects += applyTurn(&state, .submitTyped)
            if state.turn.phase == .planning {
                state.submitted = trimmed
                state.draft = ""
                _ = state.telemetry.record("plan")
            } else {
                state.draft = AssistantTypedComposer.restore(current: state.draft, submitted: trimmed, providerAccepted: false)
                effects.append(.preserveDraft(state.draft))
            }
        case .providerFailed:
            state.draft = AssistantTypedComposer.restore(current: state.draft, submitted: state.submitted, providerAccepted: false)
            if !state.submitted.isEmpty { effects.append(.preserveDraft(state.draft)) }
            effects += applyTurn(&state, .fail("The provider did not accept the request."))
            _ = state.telemetry.record("failure")
        case .planReady:
            effects += applyTurn(&state, .planReady)
            _ = state.telemetry.record("plan")
        case .audioReady:
            if state.turn.phase == .buffering {
                let generation = state.output.generation + 1
                let (output, outputEffects) = AssistantOutputMachine.reduce(state.output, .begin(generation))
                state.output = output
                effects += outputEffects.map(Effect.output)
                let (playing, playEffects) = AssistantOutputMachine.reduce(state.output, .buffered)
                state.output = playing
                effects += playEffects.map(Effect.output)
            }
            effects += applyTurn(&state, .audioReady)
            _ = state.telemetry.record("audio")
        case .playbackFinished(let partial):
            effects += applyTurn(&state, .presentFinished(partial: partial))
            if !partial, state.output.phase == .playing || state.output.phase == .paused {
                let (output, outputEffects) = AssistantOutputMachine.reduce(
                    state.output, .finished(generation: state.output.generation, partial: false))
                state.output = output
                effects += outputEffects.map(Effect.output)
            }
        case .pause:
            effects += applyTurn(&state, .pause)
            if state.output.phase == .playing {
                let (output, outputEffects) = AssistantOutputMachine.reduce(state.output, .pause)
                state.output = output
                effects += outputEffects.map(Effect.output)
            }
        case .resume:
            effects += applyTurn(&state, .resume)
            if state.output.phase == .paused {
                let (output, outputEffects) = AssistantOutputMachine.reduce(state.output, .resume)
                state.output = output
                effects += outputEffects.map(Effect.output)
            }
        case .cancel:
            if state.turn.phase == .planning || state.turn.phase == .composing {
                let restored = AssistantTypedComposer.restore(
                    current: state.draft, submitted: state.submitted, providerAccepted: false)
                if restored != state.draft {
                    state.draft = restored
                    effects.append(.preserveDraft(state.draft))
                }
            }
            if state.input.phase == .capturing || state.input.phase == .finalizing || state.input.phase == .requestingPermission {
                let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .cancel)
                state.input = input
                effects += inputEffects.map(Effect.input)
            }
            effects += applyTurn(&state, .cancel)
            if state.output.phase == .playing || state.output.phase == .buffering || state.output.phase == .paused {
                let (output, outputEffects) = AssistantOutputMachine.reduce(state.output, .cancel)
                state.output = output
                effects += outputEffects.map(Effect.output)
            }
            _ = state.telemetry.record("cancel")
        case .interrupt:
            stopOpenInput(&state, effects: &effects)
            effects += applyTurn(&state, .interrupt)
            if state.output.phase == .playing || state.output.phase == .buffering || state.output.phase == .paused {
                let (output, outputEffects) = AssistantOutputMachine.reduce(state.output, .interrupt)
                state.output = output
                effects += outputEffects.map(Effect.output)
            }
        case .restart:
            stopOpenInput(&state, effects: &effects)
            effects += applyTurn(&state, .restart)
        case .dictate(let destination, let method, let text):
            let decision = AssistantDictation.decide(destination: destination, method: method)
            state.dictation = decision
            if state.input.phase != .capturing, state.input.phase != .finalizing {
                let (selected, _) = AssistantInputMachine.reduce(state.input, .select(.dictate))
                state.input = selected
            }
            if decision.inserts {
                state.draft = ""
            } else {
                state.draft = text
                effects.append(.retainDictation(decision.reason))
            }
        case .output(let child):
            let (output, outputEffects) = AssistantOutputMachine.reduce(state.output, child)
            state.output = output
            effects += outputEffects.map(Effect.output)
        case .context(let child):
            let (context, contextEffects) = AssistantContextMachine.reduce(state.context, child)
            state.context = context
            effects += contextEffects.map(Effect.context)
        case .approval(let child):
            let (approval, approvalEffects) = AssistantApprovalMachine.reduce(state.approval, child)
            state.approval = approval
            effects += approvalEffects.map(Effect.approval)
        case .job(let child):
            let (job, jobEffects) = AssistantJobMachine.reduce(state.job, child)
            state.job = job
            effects += jobEffects.map(Effect.job)
        case .routine(let child):
            let (routine, routineEffects) = AssistantRoutineMachine.reduce(state.routine, child)
            state.routine = routine
            effects += routineEffects.map(Effect.routine)
        }
        enforceListening(&state, effects: &effects)
        return (state, effects)
    }

    public static func presence(_ state: State, hasHardwareNotch: Bool, onExternalDisplay: Bool) -> AssistantPresence.Readout {
        AssistantPresence.make(turn: state.turn, input: state.input,
                               hasHardwareNotch: hasHardwareNotch, onExternalDisplay: onExternalDisplay)
    }

    private static func applyTurn(_ state: inout State, _ event: AssistantTurnMachine.Event) -> [Effect] {
        let (turn, effects) = AssistantTurnMachine.reduce(state.turn, event)
        state.turn = turn
        return effects.map(Effect.turn)
    }

    /// Silence and an empty transcript leave the turn, so the next press can start.
    private static func releaseHeardNothing(_ state: inout State, reason: String) -> [Effect] {
        switch state.turn.phase {
        case .listening, .activating, .transcribing:
            return applyTurn(&state, .fail(reason))
        case .idle, .composing, .planning, .buffering, .presenting, .completed, .paused, .interrupted, .canceled, .failed:
            return []
        }
    }

    /// Stops a capture that is still open, including one that is only finishing or waiting on a prompt.
    private static func stopOpenInput(_ state: inout State, effects: inout [Effect]) {
        switch state.input.phase {
        case .capturing, .finalizing, .requestingPermission:
            let (input, inputEffects) = AssistantInputMachine.reduce(state.input, .cancel)
            state.input = input
            effects += inputEffects.map(Effect.input)
        case .off, .ready, .stopped, .denied, .revoked, .deviceUnavailable:
            break
        }
    }

    /// A turn must not advertise listening while capture is stopped.
    private static func enforceListening(_ state: inout State, effects: inout [Effect]) {
        guard state.turn.phase == .listening, !state.input.showsListening else { return }
        state.turn.phase = .activating
        state.turn.reason = "Listening waits until the microphone is capturing."
        effects.append(.blocked("Listening waits until the microphone is capturing."))
    }
}
