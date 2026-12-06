import Foundation

/// Approval bound to one proposal revision. A changed target, content hash, or revision
/// drops the approval. Execution runs once. An unknown outcome is checked against a
/// receipt before any retry, and a confirmed receipt exists only after a reported success
/// or a found receipt. A card that omits the destination, the terms, or the consequences
/// is not approved, and a missing receipt does not open another approval.
public struct ApprovalLedger: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case proposed
        case awaitingApproval
        case approved
        case executing
        case confirmed
        case denied
        case expired
        case failed
        case canceled
        case outcomeUnknown
    }

    public struct Record: Equatable, Sendable {
        public var binding: PolicyEngine.ApprovalBinding
        public var phase: Phase
        public var receipt: String?
        public var executed: Bool

        public init(binding: PolicyEngine.ApprovalBinding, phase: Phase, receipt: String? = nil, executed: Bool = false) {
            self.binding = binding
            self.phase = phase
            self.receipt = receipt
            self.executed = executed
        }
    }

    public enum Event: Equatable, Sendable {
        case propose(PolicyEngine.ApprovalBinding)
        case approve(PolicyEngine.ApprovalBinding)
        case deny
        case expire
        case cancel
        case timedOut
        case execute
        case succeed(receipt: String)
        case fail
        case unknown
        case retry
        case receiptFound(String)
        case receiptMissing
        case revise(PolicyEngine.ApprovalBinding)
    }

    public enum Effect: Equatable, Sendable {
        case requestApproval
        case executeOnce
        case checkDestination
        case report(Phase)
        case blocked(String)
    }

    public private(set) var record: Record?
    /// Idempotency keys that have already started. A rebuilt ledger still refuses them.
    public private(set) var spentKeys: [String]

    public init(record: Record? = nil, spentKeys: [String] = []) {
        self.record = record
        self.spentKeys = spentKeys
    }

    public static func reduce(_ ledger: ApprovalLedger, _ event: Event) -> (ledger: ApprovalLedger, effects: [Effect]) {
        var ledger = ledger
        let effects = apply(&ledger, event)
        return (ledger, effects)
    }

    private static func apply(_ ledger: inout ApprovalLedger, _ event: Event) -> [Effect] {
        switch event {
        case .propose(let binding):
            if let record = ledger.record, record.phase == .executing || record.phase == .outcomeUnknown {
                return [.blocked("An execution is still unresolved.")]
            }
            if let block = PolicyEngine.approvalBlock(for: binding) {
                return [.blocked(block)]
            }
            ledger.record = Record(binding: binding, phase: .awaitingApproval)
            return [.requestApproval, .report(.awaitingApproval)]
        case .approve(let binding):
            guard var record = ledger.record, record.phase == .awaitingApproval else {
                return [.blocked("Nothing is waiting for approval.")]
            }
            guard record.binding == binding else {
                return [.blocked("That approval is for a different action.")]
            }
            if let block = PolicyEngine.approvalBlock(for: binding) {
                return [.blocked(block)]
            }
            record.phase = .approved
            ledger.record = record
            return [.report(.approved)]
        case .deny:
            return finish(&ledger, from: .awaitingApproval, to: .denied)
        case .expire:
            return finish(&ledger, from: .awaitingApproval, to: .expired)
        case .cancel:
            guard var record = ledger.record else { return [.blocked("Nothing is open to cancel.")] }
            switch record.phase {
            case .awaitingApproval, .approved:
                record.phase = .canceled
                ledger.record = record
                return [.report(.canceled)]
            case .executing:
                // The idempotency key is already spent and executeOnce may have reached the destination.
                // Cancel is not a receipt. Check before treating the action as undone.
                record.phase = .outcomeUnknown
                ledger.record = record
                return [.checkDestination, .report(.outcomeUnknown)]
            case .proposed, .confirmed, .denied, .expired, .failed, .canceled, .outcomeUnknown:
                return [.blocked("That action can no longer be canceled.")]
            }
        case .timedOut:
            guard var record = ledger.record, record.phase == .executing else {
                return [.blocked("There is no execution to time out.")]
            }
            record.phase = .outcomeUnknown
            ledger.record = record
            return [.checkDestination, .report(.outcomeUnknown)]
        case .execute:
            guard var record = ledger.record else { return [.blocked("Nothing is approved.")] }
            guard !ledger.spentKeys.contains(record.binding.idempotencyKey) else {
                return [.blocked("This action already ran.")]
            }
            guard record.phase == .approved, !record.executed else {
                return [.blocked(record.executed ? "This action already ran." : "Approval is required again.")]
            }
            if let block = PolicyEngine.approvalBlock(for: record.binding) {
                return [.blocked(block)]
            }
            record.phase = .executing
            record.executed = true
            ledger.spentKeys.append(record.binding.idempotencyKey)
            ledger.record = record
            return [.executeOnce, .report(.executing)]
        case .succeed(let receipt):
            guard var record = ledger.record, record.phase == .executing else {
                return [.blocked("There is no execution to confirm.")]
            }
            guard !receipt.isEmpty else { return [.blocked("An empty receipt is not success.")] }
            record.phase = .confirmed
            record.receipt = receipt
            ledger.record = record
            return [.report(.confirmed)]
        case .fail:
            return finish(&ledger, from: .executing, to: .failed)
        case .unknown:
            guard var record = ledger.record, record.phase == .executing else {
                return [.blocked("There is no execution to check.")]
            }
            record.phase = .outcomeUnknown
            ledger.record = record
            return [.checkDestination, .report(.outcomeUnknown)]
        case .retry:
            guard ledger.record?.phase == .outcomeUnknown else {
                return [.blocked("There is no unknown outcome to retry.")]
            }
            return [.checkDestination, .blocked("Check the destination or receipt before retrying.")]
        case .receiptFound(let receipt):
            guard var record = ledger.record, record.phase == .outcomeUnknown else {
                return [.blocked("There is no unknown outcome to close.")]
            }
            guard !receipt.isEmpty else { return [.blocked("An empty receipt is not success.")] }
            record.phase = .confirmed
            record.receipt = receipt
            ledger.record = record
            return [.report(.confirmed)]
        case .receiptMissing:
            guard var record = ledger.record, record.phase == .outcomeUnknown else {
                return [.blocked("There is no unknown outcome to close.")]
            }
            record.phase = .failed
            ledger.record = record
            return [.report(.failed), .blocked("This action did not run. A new proposal is required.")]
        case .revise(let binding):
            guard var record = ledger.record else { return [.blocked("Nothing is open to revise.")] }
            guard record.phase == .awaitingApproval || record.phase == .approved else {
                return [.blocked("This action can no longer be revised in place.")]
            }
            guard binding.proposalID == record.binding.proposalID else {
                return [.blocked("That revision is a different proposal.")]
            }
            if let block = PolicyEngine.approvalBlock(for: binding) {
                return [.blocked(block)]
            }
            if binding == record.binding { return [.report(record.phase)] }
            record.binding = binding
            record.phase = .awaitingApproval
            record.executed = false
            ledger.record = record
            return [.requestApproval, .report(.awaitingApproval)]
        }
    }

    private static func finish(_ ledger: inout ApprovalLedger, from expected: Phase, to phase: Phase) -> [Effect] {
        guard var record = ledger.record, record.phase == expected else {
            return [.blocked("That outcome does not apply.")]
        }
        record.phase = phase
        ledger.record = record
        return [.report(phase)]
    }
}
