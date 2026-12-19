import Foundation
import ZeusCore

/// Shows the user exactly what is about to happen and reports whether they pressed Allow.
@MainActor
protocol AffordanceReviewPresenting: AnyObject {
    func present(title: String, fullText: String, cannotUndo: Bool) async -> Bool
}

/// The only place approval tokens are minted. A token comes out of here only after the user has seen the full
/// text of what it covers and pressed Allow: the plan's review lines (every typed text, URL, name and
/// parameter), or a script's plain-words summary followed by its complete source. Anything the card could not
/// show in full, a script that does something it does not name, and a script aimed at a computed app name get no
/// card and no token. The two `mintAfterUserAllowed(for:)` methods are `package` access; a whole-word source scan in the app tests keeps
/// this file the only caller.
@MainActor
final class AffordanceReviewGate {
    /// The one pair of authorities in the app. The actuator and the script runner redeem against these, so a
    /// token minted here is the only kind either will accept.
    let approvals: AffordanceApprovalAuthority
    let scripts: ScriptApprovalAuthority
    private let presenter: any AffordanceReviewPresenting

    init(approvals: AffordanceApprovalAuthority, scripts: ScriptApprovalAuthority, presenter: any AffordanceReviewPresenting) {
        self.approvals = approvals
        self.scripts = scripts
        self.presenter = presenter
    }

    convenience init(presenter: any AffordanceReviewPresenting) {
        self.init(approvals: AffordanceApprovalAuthority(), scripts: ScriptApprovalAuthority(), presenter: presenter)
    }

    /// nil when the plan needs no review (nothing to approve) or the user declined.
    func requestApproval(for plan: AffordancePlan) async -> AffordanceApprovalToken? {
        guard plan.requiresReview else { return nil }
        let cannotUndo = plan.steps.contains { $0.risk.cannotUndo }
        guard await presenter.present(title: "Allow this?", fullText: plan.reviewLines.joined(separator: "\n"), cannotUndo: cannotUndo) else {
            return nil
        }
        return approvals.mintAfterUserAllowed(for: plan)
    }

    /// nil when the script is blocked, has a computed target, or the user declined.
    func requestApproval(for request: ScriptReviewRequest) async -> ScriptApprovalToken? {
        guard request.blockedCapabilities.isEmpty, !request.hasNonLiteralTarget else { return nil }
        let text = request.plainWordsSummary + "\n\n" + request.source
        guard await presenter.present(title: "Run this script?", fullText: text, cannotUndo: request.cannotUndo) else { return nil }
        return try? scripts.mintAfterUserAllowed(for: request)
    }
}

/// Adapts the Desktop Copilot review card. That card shows a step's text on two lines at most, so this adapter
/// fails closed: text it cannot show in full is refused without a card, never shown shortened. Until the card
/// lane renders full text, long or multi-line reviews are refused here.
///
/// WIRING PRECONDITION: do not route plans or scripts through this presenter in production until
/// `DesktopActionReviewPanel` renders `fullText` unabridged (all lines, scrollable). Until then script review
/// is effectively unavailable, which is the safe direction: no card, no token, nothing runs.
@MainActor
final class DesktopCardReviewPresenter: AffordanceReviewPresenting {
    static let maxFullTextCharacters = 80
    private let controller: DesktopActionReviewController

    init(controller: DesktopActionReviewController = .shared) {
        self.controller = controller
    }

    func present(title: String, fullText: String, cannotUndo: Bool) async -> Bool {
        guard fullText.count <= Self.maxFullTextCharacters, !fullText.contains(where: { $0.isNewline }) else { return false }
        let request = DesktopActionReviewRequest(
            step: DesktopActionStep(action: .type, text: fullText), controlName: nil, previewImage: nil, markerPoint: nil, previewSize: nil
        )
        return await controller.requestApproval(request)
    }
}
