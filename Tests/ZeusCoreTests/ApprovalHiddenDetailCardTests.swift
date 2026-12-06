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
        #expect(ApprovalHiddenDetailCard.body.contains("Accept or Deny here"))
        #expect(!ApprovalHiddenDetailCard.body.contains("Answer in the terminal"))
        #expect(ApprovalHiddenDetailCard.body(inMeeting: false) == ApprovalHiddenDetailCard.body)
        #expect(ApprovalHiddenDetailCard.body(inMeeting: true).contains("Meeting mode"))
        #expect(ApprovalHiddenDetailCard.body(inMeeting: true).contains("Accept or Deny here"))
        #expect(!ApprovalHiddenDetailCard.sharesAcceptWithSecondary)
        #expect(ApprovalHiddenDetailCard.acceptRowHeight == 28)
        #expect(ApprovalHiddenDetailCard.acceptOwnRowExtra == 36)
        #expect(ApprovalHiddenDetailCard.compactExtraHeight == 72 + ApprovalHiddenDetailCard.acceptOwnRowExtra)
    }

    @Test func fullCardsKeepAcceptOnItsOwnRow() {
        let plain = ApprovalHiddenDetailCard.extraHeight(detailsHidden: false, hasOwnActions: false,
                                                         detailHeight: 0, previewHeight: 0)
        #expect(plain == ApprovalHiddenDetailCard.acceptOwnRowExtra)
        let withPreview = ApprovalHiddenDetailCard.extraHeight(detailsHidden: false, hasOwnActions: false,
                                                               detailHeight: 0, previewHeight: 40)
        #expect(withPreview == 40 + ApprovalHiddenDetailCard.acceptOwnRowExtra)
        let diff = ApprovalHiddenDetailCard.extraHeight(detailsHidden: false, hasOwnActions: false,
                                                        detailHeight: 80, previewHeight: 0)
        #expect(diff == 80 + ApprovalHiddenDetailCard.acceptOwnRowExtra)
        // The plan's own height already reserves the Accept row. Do not add it twice.
        #expect(ApprovalHiddenDetailCard.extraHeight(detailsHidden: false, hasOwnActions: true,
                                                     detailHeight: 226, previewHeight: 0) == 226)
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
                                                     detailHeight: 0, previewHeight: 40) == 40 + ApprovalHiddenDetailCard.acceptOwnRowExtra)
    }
}
