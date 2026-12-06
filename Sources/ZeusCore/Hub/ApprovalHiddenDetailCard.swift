import CoreGraphics
import Foundation

/// Notch approval layout when project and command details are private.
/// Plan and question cards still offer Accept and Deny in-app; they do not force the terminal.
public enum ApprovalHiddenDetailCard {
    public static let acceptTitle = "Accept"
    public static let denyTitle = "Deny"
    /// Accept is the filled primary. Deny stays the unfilled secondary on the row above it.
    public static let primaryTitle = acceptTitle
    public static let secondaryTitle = denyTitle
    public static let body = "Details hidden. Accept or Deny here."
    public static let meetingBody = "Details hidden (Meeting mode). Accept or Deny here."
    /// Accept never shares its row with Deny, Cancel, the command, or the other alert actions.
    public static let sharesAcceptWithSecondary = false
    public static let acceptRowHeight: CGFloat = 28
    public static let acceptRowSpacing: CGFloat = 8
    /// One more row under the secondary actions, including the gap above Accept.
    public static var acceptOwnRowExtra: CGFloat { acceptRowHeight + acceptRowSpacing }
    /// Notice, the Deny row, then Accept on its own row. Taller than the old shared-button card (72)
    /// by `acceptOwnRowExtra`, and still far below a hidden plan or question (190-300 pt).
    public static let compactExtraHeight: CGFloat = 72 + 28 + 8

    public static func body(inMeeting: Bool) -> String {
        inMeeting ? meetingBody : body
    }

    /// True when the rich plan/question body is withheld and the compact Accept/Deny row is shown instead.
    public static func showsAcceptWithDeny(detailsHidden: Bool, hasOwnActions: Bool) -> Bool {
        detailsHidden && hasOwnActions
    }

    /// Privacy mode drops the tall rich-detail height and keeps room for the notice, Deny, and Accept.
    /// A plain or diff card draws Accept under Deny, outside the detail height, so that row is added here.
    /// Plan and question cards include their own Accept row inside `detailHeight`.
    public static func extraHeight(detailsHidden: Bool, hasOwnActions: Bool, detailHeight: CGFloat, previewHeight: CGFloat) -> CGFloat {
        if showsAcceptWithDeny(detailsHidden: detailsHidden, hasOwnActions: hasOwnActions) { return compactExtraHeight }
        let base = detailHeight + previewHeight
        if !hasOwnActions { return base + acceptOwnRowExtra }
        return base
    }
}
