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
        #expect(ApprovalHiddenDetailCard.primaryTitle == "Accept")
        #expect(ApprovalHiddenDetailCard.secondaryTitle == "Deny")
        #expect(ApprovalHiddenDetailCard.verdictLabelFits(ApprovalHiddenDetailCard.acceptTitle))
        #expect(ApprovalHiddenDetailCard.verdictLabelFits(ApprovalHiddenDetailCard.denyTitle))
        #expect(ApprovalHiddenDetailCard.verdictLabelFits("Approve"))
        #expect(ApprovalHiddenDetailCard.verdictMinWidth >= 96)
        #expect(ApprovalHiddenDetailCard.body.contains("Accept or Deny here"))
        #expect(!ApprovalHiddenDetailCard.body.contains("Answer in the terminal"))
        #expect(ApprovalHiddenDetailCard.body(inMeeting: false) == ApprovalHiddenDetailCard.body)
        #expect(ApprovalHiddenDetailCard.body(inMeeting: true).contains("Meeting mode"))
        #expect(ApprovalHiddenDetailCard.body(inMeeting: true).contains("Accept or Deny here"))
    }

    @Test func privacyOwnActionsDropRichDetailHeight() {
        let tall: CGFloat = 220
        let compact = ApprovalHiddenDetailCard.extraHeight(detailsHidden: true, hasOwnActions: true,
                                                           detailHeight: tall, previewHeight: 40)
        #expect(compact == ApprovalHiddenDetailCard.compactExtraHeight)
        #expect(compact >= 32 && compact < tall)
        #expect(ApprovalHiddenDetailCard.extraHeight(detailsHidden: false, hasOwnActions: true,
                                                     detailHeight: tall, previewHeight: 0) == tall)
        #expect(ApprovalHiddenDetailCard.extraHeight(detailsHidden: true, hasOwnActions: false,
                                                     detailHeight: 0, previewHeight: 40) == 40)
    }
}
