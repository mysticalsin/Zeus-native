import Foundation

/// Spoken output for one generation. Visuals share that generation.
/// Canceling it drops late audio, cues, and asset callbacks from the old value.
public enum AssistantOutputMachine {
    public enum Phase: String, Equatable, Sendable {
        case waiting, buffering, playing, paused, completed
        case interrupted, canceled, failed, outputUnavailable
    }

    public struct State: Equatable, Sendable {
        public var phase: Phase
        public var generation: UInt64
        public var playhead: Double
        public var reason: String?

        public init(phase: Phase = .waiting, generation: UInt64 = 0, playhead: Double = 0, reason: String? = nil) {
            self.phase = phase
            self.generation = generation
            self.playhead = playhead
            self.reason = reason
        }
    }

    public enum Event: Equatable, Sendable {
        case begin(UInt64)
        case buffered
        case playhead(generation: UInt64, seconds: Double)
        case pause
        case resume
        case finished(generation: UInt64, partial: Bool)
        case interrupt
        case cancel
        case fail(String)
        case outputUnavailable(String)
        case lateCue(generation: UInt64)
        case lateAsset(generation: UInt64)
    }

    public enum Effect: Equatable, Sendable {
        case invalidate(UInt64)
        case dropLate(UInt64)
        case blocked(String)
    }

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        let effects = apply(&state, event)
        return (state, effects)
    }

    private static func apply(_ state: inout State, _ event: Event) -> [Effect] {
        switch event {
        case .begin(let generation):
            guard generation > state.generation else {
                return [.blocked("That generation is older than the current output.")]
            }
            guard state.phase == .waiting || state.phase == .completed || state.phase == .canceled
                    || state.phase == .failed || state.phase == .interrupted || state.phase == .outputUnavailable else {
                return [.blocked("Output is already \(state.phase.rawValue).")]
            }
            let old = state.generation
            state.generation = generation
            state.phase = .buffering
            state.playhead = 0
            state.reason = nil
            return old == 0 ? [] : [.invalidate(old)]
        case .buffered:
            guard state.phase == .buffering else { return [.blocked("Output is not buffering.")] }
            state.phase = .playing
            return []
        case .playhead(let generation, let seconds):
            guard generation == state.generation else { return [.dropLate(generation)] }
            guard seconds.isFinite, seconds >= 0 else { return [.blocked("The playhead is not a real time.")] }
            guard state.phase == .playing || state.phase == .paused || state.phase == .buffering else {
                return [.blocked("The playhead cannot move while output is \(state.phase.rawValue).")]
            }
            guard seconds + 0.000_1 >= state.playhead else {
                return [.blocked("The playhead cannot jump backwards. Seek is a separate request.")]
            }
            state.playhead = seconds
            return []
        case .pause:
            guard state.phase == .playing else {
                return [.blocked(state.phase == .paused ? "Output is already paused." : "Nothing is playing.")]
            }
            state.phase = .paused
            return []
        case .resume:
            guard state.phase == .paused else { return [.blocked("Output is not paused.")] }
            state.phase = .playing
            return []
        case .finished(let generation, let partial):
            guard generation == state.generation else { return [.dropLate(generation)] }
            guard state.phase == .playing || state.phase == .paused else {
                return [.blocked("Output is not playing.")]
            }
            if partial {
                state.reason = "A partial clip is not a completed reply."
                return [.blocked("A partial clip is not a completed reply.")]
            }
            state.phase = .completed
            state.reason = nil
            return []
        case .interrupt:
            return end(&state, phase: .interrupted, reason: "Speech was interrupted.")
        case .cancel:
            return end(&state, phase: .canceled, reason: "Speech was canceled.")
        case .fail(let reason):
            let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return [.blocked("A failure needs a reason.")] }
            return end(&state, phase: .failed, reason: text)
        case .outputUnavailable(let reason):
            let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            let shown = text.isEmpty ? "Audio output is unavailable." : text
            guard state.phase == .waiting || state.phase == .buffering else {
                return [.blocked("Output cannot be marked unavailable from \(state.phase.rawValue).")]
            }
            let old = state.generation
            state.phase = .outputUnavailable
            state.reason = shown
            if old > 0 { state.generation &+= 1 }
            return old > 0 ? [.invalidate(old)] : []
        case .lateCue(let generation), .lateAsset(let generation):
            guard generation == state.generation, state.phase == .playing || state.phase == .buffering || state.phase == .paused else {
                return [.dropLate(generation)]
            }
            return []
        }
    }

    private static func end(_ state: inout State, phase: Phase, reason: String) -> [Effect] {
        guard state.phase == .buffering || state.phase == .playing || state.phase == .paused else {
            return [.blocked(state.phase == phase ? "That already happened." : "Nothing is playing to \(phase.rawValue).")]
        }
        let old = state.generation
        state.phase = phase
        state.reason = reason
        state.generation &+= 1
        return [.invalidate(old)]
    }
}
