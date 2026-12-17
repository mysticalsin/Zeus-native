import Foundation
import ZeusCore

@MainActor
protocol AffordanceReviewPresenting: AnyObject {
    func present(title: String, fullText: String, cannotUndo: Bool) async -> Bool
}

@MainActor
final class AffordanceReviewGate {
    init(approvals: AffordanceApprovalAuthority, scripts: ScriptApprovalAuthority, presenter: any AffordanceReviewPresenting) {}
    func requestApproval(for plan: AffordancePlan) async -> AffordanceApprovalToken? { nil }
    func requestApproval(for request: ScriptReviewRequest) async -> ScriptApprovalToken? { nil }
}

@MainActor
final class DesktopCardReviewPresenter: AffordanceReviewPresenting {
    static let maxFullTextCharacters = 80
    init(controller: DesktopActionReviewController = .shared) {}
    func present(title: String, fullText: String, cannotUndo: Bool) async -> Bool { false }
}
