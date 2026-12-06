import Foundation

/// Approval bound to one action, target, content, scope, and revision.
/// A changed binding needs a new approval. An unknown outcome is checked before any retry.
public enum AssistantApprovalMachine {
    public enum Phase: String, Equatable, Sendable {
        case proposed, awaitingApproval, approved, executing, confirmed
        case denied, expired, failed, outcomeUnknown
    }

    public struct Binding: Equatable, Sendable {
        public var action: String
        public var target: String
        public var contentHash: String
        public var scope: String
        public var revision: Int

        public init(action: String, target: String, contentHash: String, scope: String, revision: Int) {
            self.action = action
            self.target = target
            self.contentHash = contentHash
            self.scope = scope
            self.revision = revision
        }
    }

    public struct State: Equatable, Sendable {
        public var phase: Phase
        public var binding: Binding?
        public var executed: Bool
        public var receipt: String?
        public var reason: String?

        public init(phase: Phase = .proposed, binding: Binding? = nil, executed: Bool = false,
                    receipt: String? = nil, reason: String? = nil) {
            self.phase = phase
            self.binding = binding
            self.executed = executed
            self.receipt = receipt
            self.reason = reason
        }
    }

    public enum Event: Equatable, Sendable {
        case propose(Binding)
        case approve(Binding)
        case deny
        case expire
        case execute
        case succeed(receipt: String)
        case fail
        case unknown
        case retry
        case receiptFound(String)
        case receiptMissing
        case revise(Binding)
    }

    public enum Effect: Equatable, Sendable {
        case requestApproval
        case executeOnce
        case checkDestination
        case blocked(String)
    }

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        let effects = apply(&state, event)
        return (state, effects)
    }

    private static func apply(_ state: inout State, _ event: Event) -> [Effect] {
        switch event {
        case .propose(let binding):
            guard valid(binding) else { return [.blocked("The proposal is missing its action, target, or content.")] }
            if state.phase == .executing || state.phase == .outcomeUnknown {
                return [.blocked("An execution is still unresolved.")]
            }
            state.binding = binding
            state.phase = .awaitingApproval
            state.executed = false
            state.receipt = nil
            state.reason = nil
            return [.requestApproval]
        case .approve(let binding):
            guard state.phase == .awaitingApproval, let current = state.binding else {
                return [.blocked("Nothing is waiting for approval.")]
            }
            guard binding == current else { return [.blocked("That approval is for a different action.")] }
            state.phase = .approved
            return []
        case .deny:
            return finish(&state, from: .awaitingApproval, to: .denied, reason: "Declined.")
        case .expire:
            return finish(&state, from: .awaitingApproval, to: .expired, reason: "The approval expired.")
        case .execute:
            guard state.phase == .approved, state.binding != nil, !state.executed else {
                return [.blocked(state.executed ? "This action already ran." : "Approval is required again.")]
            }
            state.phase = .executing
            state.executed = true
            return [.executeOnce]
        case .succeed(let receipt):
            guard state.phase == .executing else { return [.blocked("There is no execution to confirm.")] }
            let text = receipt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return [.blocked("An empty receipt is not success.")] }
            state.phase = .confirmed
            state.receipt = text
            state.reason = nil
            return []
        case .fail:
            return finish(&state, from: .executing, to: .failed, reason: "The action failed.")
        case .unknown:
            guard state.phase == .executing else { return [.blocked("There is no execution to check.")] }
            state.phase = .outcomeUnknown
            state.reason = "The outcome is unknown until the destination or receipt is checked."
            return [.checkDestination]
        case .retry:
            guard state.phase == .outcomeUnknown else { return [.blocked("There is no unknown outcome to retry.")] }
            return [.checkDestination, .blocked("Check the destination or receipt before retrying.")]
        case .receiptFound(let receipt):
            guard state.phase == .outcomeUnknown else { return [.blocked("There is no unknown outcome to close.")] }
            let text = receipt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return [.blocked("An empty receipt is not success.")] }
            state.phase = .confirmed
            state.receipt = text
            state.reason = nil
            return []
        case .receiptMissing:
            guard state.phase == .outcomeUnknown else { return [.blocked("There is no unknown outcome to close.")] }
            state.phase = .failed
            state.reason = "No receipt was found."
            return [.requestApproval]
        case .revise(let binding):
            guard valid(binding) else { return [.blocked("The proposal is missing its action, target, or content.")] }
            guard state.phase == .awaitingApproval || state.phase == .approved, state.binding != nil else {
                return [.blocked("This action can no longer be revised in place.")]
            }
            if binding == state.binding { return [.blocked("That revision is the same action.")] }
            state.binding = binding
            state.phase = .awaitingApproval
            state.executed = false
            state.receipt = nil
            state.reason = "The action changed and needs approval again."
            return [.requestApproval]
        }
    }

    private static func valid(_ binding: Binding) -> Bool {
        !binding.action.isEmpty && !binding.target.isEmpty && !binding.contentHash.isEmpty
            && !binding.scope.isEmpty && binding.revision >= 0
    }

    private static func finish(_ state: inout State, from expected: Phase, to phase: Phase, reason: String) -> [Effect] {
        guard state.phase == expected else { return [.blocked("That outcome does not apply.")] }
        state.phase = phase
        state.reason = reason
        return []
    }
}
