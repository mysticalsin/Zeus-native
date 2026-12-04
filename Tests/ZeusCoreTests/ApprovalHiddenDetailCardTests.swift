import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Approval hidden-detail card")
struct ApprovalHiddenDetailCardTests {
    @Test func privacyPlanOrQuestionShowsAcceptWithDeny() {
        #expect(ApprovalHiddenDetailCard.showsAcceptWithDeny(detailsHidden: true, hasOwnActions: true))
        #expect(!ApprovalHiddenDetailCard.showsAcceptWithDeny(detailsHidden: false, hasOwnActions: true))
        #expect(!ApprovalHiddenDetailCard.showsAcceptWithDeny(detailsHidden: true, hasOwnActions: false))
        #expect(ApprovalHiddenDetailCard.acceptTitle == "Accept")
        #expect(ApprovalHiddenDetailCard.denyTitle == "Deny")
        #expect(ApprovalHiddenDetailCard.body.contains("Accept or Deny here"))
        #expect(!ApprovalHiddenDetailCard.body.contains("Answer in the terminal"))
    }

    @Test func privacyOwnActionsDropRichDetailHeight() {
        let tall: CGFloat = 220
        #expect(ApprovalHiddenDetailCard.extraHeight(detailsHidden: true, hasOwnActions: true,
                                                     detailHeight: tall, previewHeight: 40) == 0)
        #expect(ApprovalHiddenDetailCard.extraHeight(detailsHidden: false, hasOwnActions: true,
                                                     detailHeight: tall, previewHeight: 0) == tall)
        #expect(ApprovalHiddenDetailCard.extraHeight(detailsHidden: true, hasOwnActions: false,
                                                     detailHeight: 0, previewHeight: 40) == 40)
    }
}
