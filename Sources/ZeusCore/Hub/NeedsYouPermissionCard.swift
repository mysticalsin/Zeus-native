import CoreGraphics
import Foundation

/// Geometry for the Needs you permission card.
/// The command sits on its own row. Deny and Approve sit on the next row, each at least 28 pt tall
/// and wide enough to read. Allow this whole chat is a control of that same height.
/// A change preview already occupies the command slot, so it does not add this row again.
/// This type does not read a screen, a pointer, a clock, or a stored setting.
public enum NeedsYouPermissionCard {
    public static let needsYouTitle = "Needs you"
    public static let denyTitle = "Deny"
    public static let approveTitle = "Approve"
    public static let allowChatTitle = "Allow this whole chat"

    public static let compactHeaderHeight: CGFloat = 22
    public static let stackSpacing: CGFloat = 8
    public static let peekGap: CGFloat = 10
    /// One monospaced line, pinned so a long command cannot grow into the action row.
    public static let commandTextHeight: CGFloat = 16
    public static let commandVerticalPadding: CGFloat = 7
    public static let commandBlockHeight: CGFloat = commandTextHeight + commandVerticalPadding * 2
    public static let actionHeight: CGFloat = 28
    public static let actionMinWidth: CGFloat = 76
    /// The previous footer was a 10.5 pt line. The trust control now uses `actionHeight`.
    public static let footerLineHeight: CGFloat = 12
    public static let footerGrowth: CGFloat = actionHeight - footerLineHeight
    /// The command block plus the gap before the action row.
    public static let commandRowAddition: CGFloat = commandBlockHeight + stackSpacing

    /// The peek used to reserve this much under the bar: header, one shared command-and-button row, and a short footer.
    public static let legacyPeekReserve: CGFloat = 98
    /// Centre of that shared button row below the peek bar.
    public static let legacyApproveCenterBelowBar: CGFloat = 55
    public static let legacyPanelReserve: CGFloat = 126
    public static let legacyPlainPanelReserve: CGFloat = 110

    /// Room under the peek bar. The plain card adds the command row so the actions stay on screen.
    public static func peekReserve(commandOnItsOwnRow: Bool) -> CGFloat {
        legacyPeekReserve + footerGrowth + (commandOnItsOwnRow ? commandRowAddition : 0)
    }

    /// Extra height of the open top-bar panel while an approval is showing, before the detail or preview.
    public static func panelReserve(commandOnItsOwnRow: Bool) -> CGFloat {
        legacyPanelReserve + footerGrowth + (commandOnItsOwnRow ? commandRowAddition : 0)
    }

    /// Extra height of the session panel (no top bar) while an approval is showing.
    public static func plainPanelReserve(commandOnItsOwnRow: Bool) -> CGFloat {
        legacyPlainPanelReserve + footerGrowth + (commandOnItsOwnRow ? commandRowAddition : 0)
    }

    /// The outer card draws the command, or the hidden-details line, above Deny and Approve.
    /// A plan or question draws its own actions. A visible change preview already has that slot.
    public static func commandOnItsOwnRow(hasOwnActions: Bool, isChangePreview: Bool) -> Bool {
        !hasOwnActions && !isChangePreview
    }

    /// Centre of the filled verdict button below the peek bar.
    /// Detail and preview keep the previous offset and add their own push. The plain command row moves the button down.
    public static func approveCenterBelowBar(commandOnItsOwnRow: Bool, detailPush: CGFloat) -> CGFloat {
        legacyApproveCenterBelowBar + detailPush + (commandOnItsOwnRow ? commandRowAddition : 0)
    }
}
