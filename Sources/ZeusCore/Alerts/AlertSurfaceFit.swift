import CoreGraphics
import Foundation

/// How an alert is drawn and where it takes the pointer.
///
/// The Alerts page used to reserve 40 pt on the left of every row and draw nothing there, so the
/// list still looked like the empty icon gap. That 40 pt is the icon: inset, a 22 pt mark, then the
/// title, which lines up with the group name. A long title gives way. Open and Clear stay whole words.
///
/// The capsule is drawn 6 pt under the closed body. On an idle pill that body is 9 pt, not the 30 pt
/// bar the click target used, so the pointer missed the top of the card. The hit rect uses the same
/// body height the view pads by. A click opens only the front card.
public enum AlertSurfaceFit {
    public static let capsuleWidth: CGFloat = 360
    public static let capsuleRestHeight: CGFloat = 64
    public static let capsuleActionHeight: CGFloat = 104
    public static let capsulePadding: CGFloat = 14
    public static let capsuleIcon: CGFloat = 30
    public static let capsuleContentGap: CGFloat = 10
    public static let gapBelowBody: CGFloat = 6
    /// Room under the grown card for the fanned stack, so the pointer stays on it.
    public static let hitSlack: CGFloat = 24

    public static let rowInset: CGFloat = 10
    public static let rowIcon: CGFloat = 22
    public static let rowGap: CGFloat = 8
    public static let timeColumn: CGFloat = 34

    /// Where the row title starts. This is the old blank 40 pt, now filled by the icon.
    public static var rowTitleOrigin: CGFloat { rowInset + rowIcon + rowGap }

    public static let pageActions = ["Open", "Clear"]
    public static let replyAction = "Reply"
    public static let capsuleActions = ["Open", "Snooze", "Clear"]

    /// A front card opens. A card behind it does not.
    public static func tapOpens(depth: Int) -> Bool { depth == 0 }

    /// The capsule's top, measured down from the top of the screen. Same sum the notch view pads by.
    public static func topInset(closedBodyHeight: CGFloat, topOffset: CGFloat) -> CGFloat {
        closedBodyHeight + gapBelowBody + topOffset
    }

    /// The clickable capsule, in screen coordinates (origin at the bottom left). `maxY` is the drawn top.
    public static func hitRect(screenMaxY: CGFloat, anchorMidX: CGFloat, closedBodyHeight: CGFloat, topOffset: CGFloat) -> CGRect {
        let top = screenMaxY - topInset(closedBodyHeight: closedBodyHeight, topOffset: topOffset)
        let height = capsuleActionHeight + hitSlack
        return CGRect(x: anchorMidX - capsuleWidth / 2, y: top - height, width: capsuleWidth, height: height)
    }

    /// Width left for the title and body after the icon, the padding, and the count chips.
    public static func capsuleTextWidth(badgeWidth: CGFloat) -> CGFloat {
        let used = capsulePadding * 2 + capsuleIcon + capsuleContentGap * 2 + max(0, badgeWidth)
        return max(0, capsuleWidth - used)
    }

    /// Gaps in the row: icon, title, time, and when shown Open then Clear.
    public static func rowTitleGaps(actionsVisible: Bool) -> Int { actionsVisible ? 4 : 2 }

    /// Width left for the row title after the icon, the time, and (when shown) Open and Clear.
    public static func rowTitleWidth(rowWidth: CGFloat, actionsVisible: Bool) -> CGFloat {
        var used = rowInset * 2 + rowIcon + timeColumn + rowGap * CGFloat(rowTitleGaps(actionsVisible: actionsVisible))
        if actionsVisible { used += pageActionWidth() }
        return max(0, rowWidth - used)
    }

    /// True when Reply (optional), Open, Snooze, and Clear fit on one row inside the capsule.
    public static func actionRowFits(showsReply: Bool) -> Bool {
        actionRowWidth(showsReply: showsReply) <= capsuleWidth - capsulePadding * 2
    }

    /// A title that does not fit ends with an ellipsis. It is never cut off mid-word with nothing to say so.
    public static func ellipsized(_ text: String, width: CGFloat) -> String {
        let limit = max(1, Int((width / characterWidth).rounded(.down)))
        if text.count <= limit { return text }
        let keep = max(1, limit - 1)
        let end = text.index(text.startIndex, offsetBy: keep, limitedBy: text.endIndex) ?? text.endIndex
        var head = String(text[..<end])
        while head.last?.isWhitespace == true { head.removeLast() }
        if head.isEmpty { head = String(text.prefix(1)) }
        return head + "…"
    }

    static let characterWidth: CGFloat = 7.2
    static let actionIconWidth: CGFloat = 16
    static let actionLabelGap: CGFloat = 4
    static let actionHorizontalPad: CGFloat = 18
    static let actionCharacterWidth: CGFloat = 7.5
    static let actionSpacing: CGFloat = 6

    static func actionButtonWidth(_ title: String) -> CGFloat {
        actionIconWidth + actionLabelGap + CGFloat(title.count) * actionCharacterWidth + actionHorizontalPad
    }

    static func pageActionWidth() -> CGFloat {
        let buttons = pageActions.reduce(CGFloat(0)) { $0 + actionButtonWidth($1) }
        return buttons + actionSpacing * CGFloat(max(0, pageActions.count - 1))
    }

    static func actionRowWidth(showsReply: Bool) -> CGFloat {
        var titles = capsuleActions
        if showsReply { titles.insert(replyAction, at: 0) }
        let buttons = titles.reduce(CGFloat(0)) { $0 + actionButtonWidth($1) }
        return buttons + actionSpacing * CGFloat(max(0, titles.count - 1))
    }
}
