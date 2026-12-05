import CoreGraphics
import Foundation

/// Notch approval layout when project and command details are private.
/// Plan and question cards still offer Accept and Deny in-app; they do not force the terminal.
public enum ApprovalHiddenDetailCard {
    public static let acceptTitle = "Accept"
    public static let denyTitle = "Deny"
    /// Accept is the filled primary. Deny stays the unfilled secondary beside it.
    public static let primaryTitle = acceptTitle
    public static let secondaryTitle = denyTitle
    public static let body = "Details hidden. Accept or Deny here."
    public static let meetingBody = "Details hidden (Meeting mode). Accept or Deny here."
    /// Extra height reserved for the compact two-row privacy card (notice + buttons) so the countdown
    /// row stays unclipped without reserving the full hidden plan/question detail height (190-300 pt).
    public static let compactExtraHeight: CGFloat = 72

    public static func body(inMeeting: Bool) -> String {
        inMeeting ? meetingBody : body
    }

    /// True when the rich plan/question body is withheld and the compact Accept/Deny row is shown instead.
    public static func showsAcceptWithDeny(detailsHidden: Bool, hasOwnActions: Bool) -> Bool {
        detailsHidden && hasOwnActions
    }

    /// Privacy mode drops the tall rich-detail height and keeps only compact room for the notice and buttons.
    public static func extraHeight(detailsHidden: Bool, hasOwnActions: Bool, detailHeight: CGFloat, previewHeight: CGFloat) -> CGFloat {
        if showsAcceptWithDeny(detailsHidden: detailsHidden, hasOwnActions: hasOwnActions) { return compactExtraHeight }
        return detailHeight + previewHeight
    }
}
