import Foundation

/// Microphone and dictation capture. "Listening" is true only while a frame is being captured.
/// Granting permission does not start capture unless the person already asked for it.
public enum AssistantInputMachine {
    public enum Mode: String, Equatable, Sendable {
        case off, talk, type, dictate
    }

    public enum Phase: String, Equatable, Sendable {
        case off, requestingPermission, ready, capturing, finalizing, stopped
        case denied, revoked, deviceUnavailable
    }

    public struct State: Equatable, Sendable {
        public var mode: Mode
        public var phase: Phase
        public var userAskedToCapture: Bool
        public var partial: String
        public var finalText: String?
        public var reason: String?
        public var generation: UInt64
        /// True only after a grant, or after a ready, capturing, or finalizing phase lost its device.
        /// A device that returns before this stays off. It does not become ready to capture.
        public var microphoneGranted: Bool

        public init(mode: Mode = .off, phase: Phase = .off, userAskedToCapture: Bool = false,
                    partial: String = "", finalText: String? = nil, reason: String? = nil, generation: UInt64 = 0,
                    microphoneGranted: Bool = false) {
            self.mode = mode
            self.phase = phase
            self.userAskedToCapture = userAskedToCapture
            self.partial = partial
            self.finalText = finalText
            self.reason = reason
            self.generation = generation
            self.microphoneGranted = microphoneGranted
        }

        /// The words on screen. A final transcript replaces the partial; it is not appended.
        public var displayText: String { finalText ?? partial }

        public var showsListening: Bool { phase == .capturing }
    }

    public enum Event: Equatable, Sendable {
        case select(Mode)
        case requestPermission
        case userRequestCapture
        case permissionGranted
        case permissionDenied
        case permissionRevoked
        case deviceUnavailable
        case deviceReady
        case beginCapture
        case partial(String)
        case endOfSpeech
        case finalTranscript(String)
        case recognitionUnavailable
        case cancel
        case stop
    }

    public enum Effect: Equatable, Sendable {
        case askSystem
        case startCapture
        case stopCapture
        case offerTyping
        case truncated
        case noSubmit
        case blocked(String)
    }

    public static let partialLimit = 16_000

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        let effects = apply(&state, event)
        return (state, effects)
    }

    private static func apply(_ state: inout State, _ event: Event) -> [Effect] {
        switch event {
        case .select(let mode):
            guard state.phase != .capturing && state.phase != .finalizing else {
                return [.blocked("Finish or cancel capture before changing input mode.")]
            }
            state.mode = mode
            if mode == .off {
                state.phase = .off
                state.userAskedToCapture = false
            }
            // Choosing talk, type, or dictate is not a microphone grant.
            return []
        case .requestPermission:
            guard state.phase == .off || state.phase == .ready || state.phase == .denied || state.phase == .stopped else {
                return [.blocked("Permission is already \(state.phase.rawValue).")]
            }
            state.phase = .requestingPermission
            state.userAskedToCapture = false
            state.reason = nil
            return [.askSystem]
        case .userRequestCapture:
            if state.mode == .type {
                return [.blocked("Typing does not use the microphone.")]
            }
            switch state.phase {
            case .ready:
                state.phase = .capturing
                state.mode = state.mode == .off ? .talk : state.mode
                state.userAskedToCapture = true
                state.microphoneGranted = true
                state.generation &+= 1
                state.partial = ""
                state.finalText = nil
                state.reason = nil
                return [.startCapture]
            case .off, .denied, .stopped, .deviceUnavailable, .revoked:
                state.phase = .requestingPermission
                state.userAskedToCapture = true
                state.mode = state.mode == .off ? .talk : state.mode
                state.reason = nil
                return [.askSystem]
            case .requestingPermission:
                state.userAskedToCapture = true
                return [.blocked("Waiting for the system permission answer.")]
            case .capturing:
                return [.blocked("The microphone is already on.")]
            case .finalizing:
                return [.blocked("Transcription is still finishing.")]
            }
        case .permissionGranted:
            guard state.phase == .requestingPermission else {
                return [.blocked("No permission request is open.")]
            }
            state.microphoneGranted = true
            if state.userAskedToCapture {
                state.phase = .capturing
                state.generation &+= 1
                state.partial = ""
                state.finalText = nil
                state.reason = nil
                return [.startCapture]
            }
            state.phase = .ready
            state.reason = nil
            return []
        case .permissionDenied:
            guard state.phase == .requestingPermission else {
                return [.blocked("No permission request is open.")]
            }
            state.phase = .denied
            state.userAskedToCapture = false
            state.microphoneGranted = false
            state.reason = "Microphone access is off. You can type instead."
            return [.offerTyping]
        case .permissionRevoked:
            guard state.phase == .ready || state.phase == .capturing || state.phase == .finalizing else {
                return [.blocked("There is no granted microphone to revoke.")]
            }
            state.microphoneGranted = false
            return stop(&state, phase: .revoked, reason: "Microphone access was revoked. You can type instead.",
                        extra: [.offerTyping])
        case .deviceUnavailable:
            if state.phase == .ready || state.phase == .capturing || state.phase == .finalizing {
                state.microphoneGranted = true
                return stop(&state, phase: .deviceUnavailable, reason: "The selected input device is unavailable.")
            }
            state.phase = .deviceUnavailable
            state.reason = "The selected input device is unavailable."
            return []
        case .deviceReady:
            guard state.phase == .deviceUnavailable else {
                return [.blocked("No input device is missing.")]
            }
            state.phase = state.microphoneGranted ? .ready : .off
            state.reason = nil
            return []
        case .beginCapture:
            if state.mode == .type {
                return [.blocked("Typing does not use the microphone.")]
            }
            guard state.phase == .ready else {
                return [.blocked(state.phase == .capturing
                    ? "The microphone is already on."
                    : "Capture waits until microphone permission is ready.")]
            }
            state.phase = .capturing
            state.generation &+= 1
            state.partial = ""
            state.finalText = nil
            state.userAskedToCapture = true
            state.reason = nil
            return [.startCapture]
        case .partial(let text):
            guard state.phase == .capturing else {
                return [.blocked("Partials arrive only while the microphone is capturing.")]
            }
            guard state.finalText == nil else {
                return [.blocked("The final transcript already replaced the partial.")]
            }
            var effects: [Effect] = []
            var next = text
            if next.count > partialLimit {
                next = String(next.prefix(partialLimit))
                effects.append(.truncated)
            }
            state.partial = next
            return effects
        case .endOfSpeech:
            guard state.phase == .capturing else {
                return [.blocked("There is no open capture to finish.")]
            }
            let heard = (state.finalText ?? state.partial).trimmingCharacters(in: .whitespacesAndNewlines)
            if heard.isEmpty {
                return stop(&state, phase: .stopped, reason: "No speech was heard.", extra: [.noSubmit])
            }
            state.phase = .finalizing
            return []
        case .finalTranscript(let text):
            guard state.phase == .capturing || state.phase == .finalizing else {
                return [.blocked("A final transcript arrives only after capture.")]
            }
            let bounded = String(text.prefix(partialLimit))
            let trimmed = bounded.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return stop(&state, phase: .stopped, reason: "No speech was recognized.", extra: [.noSubmit])
            }
            state.finalText = bounded
            state.partial = ""
            state.phase = .stopped
            state.userAskedToCapture = false
            state.reason = nil
            return [.stopCapture]
        case .recognitionUnavailable:
            let extra: [Effect] = state.phase == .capturing || state.phase == .finalizing ? [.stopCapture] : []
            state.phase = .stopped
            state.userAskedToCapture = false
            state.reason = "Speech recognition is unavailable. You can type instead."
            return extra + [.offerTyping]
        case .cancel, .stop:
            guard state.phase == .capturing || state.phase == .finalizing || state.phase == .requestingPermission else {
                return [.blocked("Nothing is capturing.")]
            }
            return stop(&state, phase: .stopped, reason: "Capture stopped.")
        }
    }

    private static func stop(_ state: inout State, phase: Phase, reason: String, extra: [Effect] = []) -> [Effect] {
        let wasLive = state.phase == .capturing || state.phase == .finalizing
        state.phase = phase
        state.userAskedToCapture = false
        state.reason = reason
        state.generation &+= 1
        return (wasLive ? [.stopCapture] : []) + extra
    }
}
