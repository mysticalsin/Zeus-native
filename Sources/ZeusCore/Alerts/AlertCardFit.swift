import CoreGraphics
import Foundation

/// How a full alert card keeps Accept and Dismiss inside the card, and where the notch capsule
/// takes the pointer. The capsule is drawn under the closed body that is actually on screen.
/// A Mac with no notch draws a 9 pt pill. The old hit used a 30 pt bar, so the title band was missed.
public enum AlertCardFit {
    public static let acceptTitle = "Accept"
    public static let dismissTitle = "Dismiss"
    public static let iconInset: CGFloat = 10
    public static let iconSize: CGFloat = 22
    public static let rowGap: CGFloat = 8
    public static let hoverLift: CGFloat = 2
    public static let gapUnderBody: CGFloat = 6
    public static let capsuleWidth: CGFloat = 360
    public static let horizontalInset: CGFloat = 14
    public static let actionGap: CGFloat = 6
    public static let fanSlack: CGFloat = 24
    public static let oneRowHeight: CGFloat = 96
    public static let twoRowHeight: CGFloat = 136
    public static let timeColumn: CGFloat = 34

    /// Title starts on the same line as the group name: inset, icon, then one gap.
    public static var titleX: CGFloat { iconInset + iconSize + rowGap }

    public struct ActionRows: Equatable, Sendable {
        /// Accept, then Dismiss. Always present, and never on the row that grows on hover.
        public var decision: [String]
        /// Reply and Snooze. Empty until the pointer is on the card, and drawn under the decision row
        /// so Accept and Dismiss do not move.
        public var extra: [String]
        public var cardHeight: CGFloat
    }

    public struct TitleBand: Equatable, Sendable {
        public var inset: CGFloat
        public var icon: CGFloat
        public var gap: CGFloat
        public var title: CGFloat
        public var beforeTime: CGFloat
        public var time: CGFloat
        public var trailing: CGFloat

        /// Each gap is counted once. Accept and Dismiss are not on this band.
        public var summed: CGFloat { inset + icon + gap + title + beforeTime + time + trailing }
    }

    /// Reserved width so the word and its symbol stay whole at the action label size.
    public static func controlWidth(_ title: String) -> CGFloat {
        switch title {
        case acceptTitle: return 78
        case dismissTitle: return 86
        case "Reply": return 72
        case "Snooze": return 82
        default: return 28 + CGFloat(title.count) * 7
        }
    }

    public static func controlsWidth(_ titles: [String]) -> CGFloat {
        guard !titles.isEmpty else { return 0 }
        return titles.map(controlWidth).reduce(0, +) + actionGap * CGFloat(titles.count - 1)
    }

    public static func decisionFits(contentWidth: CGFloat) -> Bool {
        controlsWidth([acceptTitle, dismissTitle]) <= contentWidth
    }

    /// Accept and Dismiss stay on the card. Hover adds Reply and Snooze on the row under them.
    public static func notchActions(width: CGFloat, reply: Bool, hovered: Bool) -> ActionRows {
        var extra: [String] = []
        if hovered {
            if reply { extra.append("Reply") }
            extra.append("Snooze")
        }
        return ActionRows(
            decision: [acceptTitle, dismissTitle],
            extra: extra,
            cardHeight: extra.isEmpty ? oneRowHeight : twoRowHeight)
    }

    /// The title band of an Alerts-page card. The time stays on this band. The decision row is separate.
    public static func titleBand(rowWidth: CGFloat, timeWidth: CGFloat = timeColumn) -> TitleBand {
        let beforeTime: CGFloat = 6
        let fixed = iconInset + iconSize + rowGap + beforeTime + timeWidth + iconInset
        return TitleBand(
            inset: iconInset,
            icon: iconSize,
            gap: rowGap,
            title: max(0, rowWidth - fixed),
            beforeTime: beforeTime,
            time: timeWidth,
            trailing: iconInset)
    }

    /// Ends on a word when the line has a space inside the budget. A single long word still ends with an ellipsis.
    public static func ellipsized(_ text: String, width: CGFloat, characterWidth: CGFloat) -> String {
        guard characterWidth > 0, width.isFinite, width > 0 else { return "" }
        let budget = Int((width / characterWidth).rounded(.down))
        if text.count <= budget { return text }
        let mark = "…"
        let room = budget - mark.count
        if room <= 0 { return mark }
        let head = text.prefix(room)
        if let space = head.lastIndex(of: " "), head.distance(from: head.startIndex, to: space) >= 1 {
            let word = head[..<space]
            if !word.isEmpty { return String(word) + mark }
        }
        return String(head) + mark
    }

    /// Screen rect of the capsule. `bodyHeight` is the closed body that is drawn, including a 9 pt idle pill.
    /// Hover lifts the glass by 2 pt into the 6 pt gap, and that lift stays under the body.
    public static func capsuleHit(
        screenMaxY: CGFloat,
        anchorMidX: CGFloat,
        topOffset: CGFloat,
        bodyHeight: CGFloat,
        hovered: Bool,
        cardHeight: CGFloat,
        width: CGFloat = capsuleWidth
    ) -> CGRect {
        let lift = hovered ? min(hoverLift, gapUnderBody) : 0
        let top = screenMaxY - topOffset - bodyHeight - gapUnderBody + lift
        let height = cardHeight + fanSlack
        return CGRect(x: anchorMidX - width / 2, y: top - height, width: width, height: height)
    }
}
