import Foundation

/// Screen context and overlay lease. A stale or low-confidence target is not confidently actionable.
/// A mark never authorizes a click.
public enum AssistantContextMachine {
    public static let minimumConfidence = 0.6

    public enum Phase: String, Equatable, Sendable {
        case noContext, permissionCheck, capturing, grounded, displayed, stale, reacquiring, cleared
    }

    public struct State: Equatable, Sendable {
        public var phase: Phase
        public var revision: UInt64
        public var confidence: Double
        public var reason: String?

        public init(phase: Phase = .noContext, revision: UInt64 = 0, confidence: Double = 0, reason: String? = nil) {
            self.phase = phase
            self.revision = revision
            self.confidence = confidence
            self.reason = reason
        }

        public var confidentlyActionable: Bool {
            phase == .displayed && confidence >= AssistantContextMachine.minimumConfidence
        }

        /// A ring, frame, or highlight is guidance. It does not click.
        public var authorizesClick: Bool { false }
    }

    public enum Event: Equatable, Sendable {
        case request
        case permissionGranted
        case permissionDenied
        case captured
        case ground(revision: UInt64, confidence: Double)
        case display
        case invalidate(String)
        case reacquire
        case clear
    }

    public enum Effect: Equatable, Sendable {
        case askScreenPermission
        case keepConversation
        case hideMarks
        case blocked(String)
    }

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        let effects = apply(&state, event)
        return (state, effects)
    }

    private static func apply(_ state: inout State, _ event: Event) -> [Effect] {
        switch event {
        case .request:
            guard state.phase == .noContext || state.phase == .cleared else {
                return [.blocked("Screen context is already \(state.phase.rawValue).")]
            }
            state.phase = .permissionCheck
            state.confidence = 0
            state.reason = nil
            return [.askScreenPermission]
        case .permissionGranted:
            guard state.phase == .permissionCheck else { return [.blocked("No screen permission check is open.")] }
            state.phase = .capturing
            state.reason = nil
            return []
        case .permissionDenied:
            guard state.phase == .permissionCheck else { return [.blocked("No screen permission check is open.")] }
            state.phase = .cleared
            state.confidence = 0
            state.reason = "Screen capture is off. Conversation without the screen still works."
            return [.keepConversation, .hideMarks]
        case .captured:
            guard state.phase == .capturing || state.phase == .reacquiring else {
                return [.blocked("Nothing is capturing the screen.")]
            }
            state.phase = .capturing
            return []
        case .ground(let revision, let confidence):
            guard state.phase == .capturing || state.phase == .reacquiring || state.phase == .grounded else {
                return [.blocked("Grounding needs a fresh capture.")]
            }
            guard revision > 0, revision >= state.revision else {
                return [.blocked("That capture revision is stale.")]
            }
            guard confidence.isFinite, confidence >= 0, confidence <= 1 else {
                return [.blocked("Confidence must be between 0 and 1.")]
            }
            state.revision = revision
            state.confidence = confidence
            if confidence < minimumConfidence {
                state.phase = .grounded
                state.reason = "The target is not confident enough to act on."
                return [.hideMarks]
            }
            state.phase = .grounded
            state.reason = nil
            return []
        case .display:
            guard state.phase == .grounded, state.confidence >= minimumConfidence else {
                return [.blocked(state.confidence < minimumConfidence
                    ? "A low-confidence target is not shown as actionable."
                    : "Nothing is grounded to display.")]
            }
            state.phase = .displayed
            state.reason = nil
            return []
        case .invalidate(let reason):
            guard state.phase == .capturing || state.phase == .reacquiring
                    || state.phase == .grounded || state.phase == .displayed else {
                return [.blocked("There is no target to invalidate.")]
            }
            let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            state.phase = .stale
            state.confidence = 0
            state.reason = text.isEmpty ? "The target moved." : text
            return [.hideMarks]
        case .reacquire:
            guard state.phase == .stale else { return [.blocked("The target is not stale.")] }
            state.phase = .reacquiring
            state.reason = nil
            return []
        case .clear:
            state.phase = .cleared
            state.confidence = 0
            state.reason = nil
            return [.hideMarks]
        }
    }
}
