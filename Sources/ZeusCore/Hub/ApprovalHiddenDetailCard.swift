import CoreGraphics
import Foundation

/// Notch approval layout when project and command details are private.
/// Plan and question cards still offer Accept and Deny in-app; they do not force the terminal.
public enum ApprovalHiddenDetailCard {
    public static let acceptTitle = "Accept"
    public static let denyTitle = "Deny"
    public static let body = "Details hidden (Settings > Privacy). Accept or Deny here."

    /// True when the rich plan/question body is withheld and the compact Accept/Deny row is shown instead.
    public static func showsAcceptWithDeny(detailsHidden: Bool, hasOwnActions: Bool) -> Bool {
        detailsHidden && hasOwnActions
    }

    /// Privacy mode drops the rich-detail height so the peek stays compact and unclipped.
    public static func extraHeight(detailsHidden: Bool, hasOwnActions: Bool, detailHeight: CGFloat, previewHeight: CGFloat) -> CGFloat {
        if showsAcceptWithDeny(detailsHidden: detailsHidden, hasOwnActions: hasOwnActions) { return 0 }
        return detailHeight + previewHeight
    }
}
