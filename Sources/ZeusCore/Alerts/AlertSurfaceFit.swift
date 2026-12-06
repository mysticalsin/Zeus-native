import CoreGraphics
import Foundation

/// How an alert is drawn and where it takes the pointer.
///
/// The Alerts page used to reserve 40 pt on the left of every row and draw nothing there. That 40 pt
/// is the icon: inset, a 22 pt mark, then the title, on the same line as the group name. A long title
/// gives way at a word. The time stays. Open and Clear stay whole words.
///
/// The capsule is drawn 6 pt under the closed body. On an idle pill that body is 9 pt, not the 30 pt
/// bar the click target used, so the pointer missed the top of the card. Hover lifts the glass 2 pt
/// into that gap. The hit rect uses the same body height the view pads by, and it includes the lift,
/// so the raised glass stays inside the rect without entering the closed body. A click opens only the
/// front card.
public enum AlertSurfaceFit {
    public static let capsuleWidth: CGFloat = 360
    public static let capsuleRestHeight: CGFloat = 64
    public static let capsuleActionHeight: CGFloat = 104
    public static let capsulePadding: CGFloat = 14
    public static let capsuleIcon: CGFloat = 30
    public static let capsuleContentGap: CGFloat = 10
    public static let capsuleActionGap: CGFloat = 6
    public static let gapBelowBody: CGFloat = 6
    /// The hover lift. It is smaller than the gap under the closed body, so the glass never enters it.
    public static let hoverLift: CGFloat = 2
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

    /// The unlifted capsule's top, measured down from the top of the screen. Same sum the notch view pads by.
    public static func topInset(closedBodyHeight: CGFloat, topOffset: CGFloat) -> CGFloat {
        closedBodyHeight + gapBelowBody + topOffset
    }

    /// How far the hover lift may rise. Never more than the gap, so the rect stays under the closed body.
    public static var liftInsideGap: CGFloat { min(hoverLift, gapBelowBody) }

    /// The clickable capsule, in screen coordinates (origin at the bottom left). `maxY` is the lifted top.
    public static func hitRect(screenMaxY: CGFloat, anchorMidX: CGFloat, closedBodyHeight: CGFloat, topOffset: CGFloat) -> CGRect {
        let lift = liftInsideGap
        let top = screenMaxY - topInset(closedBodyHeight: closedBodyHeight, topOffset: topOffset) + lift
        let height = capsuleActionHeight + hitSlack + lift
        return CGRect(x: anchorMidX - capsuleWidth / 2, y: top - height, width: capsuleWidth, height: height)
    }

    /// Width left for the title and body after the icon, the padding, and the count chips.
    public static func capsuleTextWidth(badgeWidth: CGFloat) -> CGFloat {
        let used = capsulePadding * 2 + capsuleIcon + capsuleContentGap * 2 + max(0, badgeWidth)
        return max(0, capsuleWidth - used)
    }

    /// Gaps in the row: icon, title, time, and when shown Open then Clear. The button gap is one of these.
    public static func rowTitleGaps(actionsVisible: Bool) -> Int { actionsVisible ? 4 : 2 }

    /// Open and Clear, without the gap between them. The row spacing already counts that gap.
    public static func rowActionWidth(actionsVisible: Bool) -> CGFloat {
        guard actionsVisible else { return 0 }
        return pageActions.reduce(CGFloat(0)) { $0 + actionButtonWidth($1) }
    }

    /// Width left for the row title after the icon, the time, and (when shown) Open and Clear.
    public static func rowTitleWidth(rowWidth: CGFloat, actionsVisible: Bool) -> CGFloat {
        max(0, rowWidth - rowChrome(actionsVisible: actionsVisible))
    }

    /// True when Reply (optional), Open, Snooze, and Clear fit on one row inside the capsule.
    public static func actionRowFits(showsReply: Bool) -> Bool {
        actionRowWidth(showsReply: showsReply) <= capsuleWidth - capsulePadding * 2
    }

    /// A title that does not fit ends on a word with an ellipsis. A width that is not yet known returns the text.
    public static func ellipsized(_ text: String, width: CGFloat) -> String {
        guard width.isFinite, width >= characterWidth else { return text }
        let limit = max(1, Int((width / characterWidth).rounded(.down)))
        if text.count <= limit { return text }
        let keep = max(1, limit - 1)
        let end = text.index(text.startIndex, offsetBy: keep, limitedBy: text.endIndex) ?? text.endIndex
        var head = String(text[..<end])
        if let space = head.lastIndex(where: \.isWhitespace) {
            let word = String(head[..<space])
            if !word.isEmpty { head = word }
        }
        while head.last?.isWhitespace == true { head.removeLast() }
        if head.isEmpty { head = String(text.prefix(1)) }
        return head + "…"
    }

    static let characterWidth: CGFloat = 7.2
    static let actionIconWidth: CGFloat = 16
    static let actionLabelGap: CGFloat = 4
    static let actionHorizontalPad: CGFloat = 18
    static let actionCharacterWidth: CGFloat = 7.5

    static func actionButtonWidth(_ title: String) -> CGFloat {
        actionIconWidth + actionLabelGap + CGFloat(title.count) * actionCharacterWidth + actionHorizontalPad
    }

    static func rowChrome(actionsVisible: Bool) -> CGFloat {
        rowInset * 2 + rowIcon + timeColumn
            + rowGap * CGFloat(rowTitleGaps(actionsVisible: actionsVisible))
            + rowActionWidth(actionsVisible: actionsVisible)
    }

    static func actionRowWidth(showsReply: Bool) -> CGFloat {
        var titles = capsuleActions
        if showsReply { titles.insert(replyAction, at: 0) }
        let buttons = titles.reduce(CGFloat(0)) { $0 + actionButtonWidth($1) }
        return buttons + capsuleActionGap * CGFloat(max(0, titles.count - 1))
    }
}
