import CoreGraphics
import Foundation

/// Shared layout for the notch alert capsule and each card on the Alerts page.
///
/// Both surfaces say Accept and Dismiss. The window is larger than the glass by
/// `chromeBleed` on every side, so the stroke and the glow are not clipped.
/// Accept stays on the action row when it fits, and moves to its own row when
/// Reply or a narrow card would push it past the edge.
public enum NotificationCardLayout {
    public static let acceptTitle = "Accept"
    public static let dismissTitle = "Dismiss"
    public static let replyTitle = "Reply"
    public static let snoozeTitle = "Snooze"

    public static let cardWidth: CGFloat = 360
    public static let horizontalPadding: CGFloat = 14
    public static let actionSpacing: CGFloat = 6
    public static let actionRowHeight: CGFloat = 28
    public static let rowGap: CGFloat = 8
    public static let iconSize: CGFloat = 30
    public static let titleLineHeight: CGFloat = 16
    public static let bodyLineHeight: CGFloat = 15
    public static let maxBodyLines = 3
    public static let topPadding: CGFloat = 12
    public static let bottomPadding: CGFloat = 12
    /// Glow radius 18 plus the 8 pt drop. The window keeps this much past the glass.
    public static let chromeBleed: CGFloat = 28
    /// The two cards fanned behind the front one.
    public static let stackFan: CGFloat = 24
    /// Spare room at the end of the action row, so a button that only just fits still wraps.
    public static let rowSlack: CGFloat = 12

    public static var contentWidth: CGFloat { cardWidth - horizontalPadding * 2 }

    public struct Plan: Equatable, Sendable {
        public var bodyLines: Int
        public var acceptOnOwnRow: Bool
        /// Leading to trailing. Accept is absent when it has its own row.
        public var sharedTitles: [String]
        public var cardHeight: CGFloat
        public var windowWidth: CGFloat
        public var windowHeight: CGFloat
        public var chromeBleed: CGFloat
    }

    /// Icon, gap, label, and the capsule's horizontal padding. Capitals are wider than the average.
    public static func buttonWidth(_ title: String) -> CGFloat {
        (16 + 4 + CGFloat(title.count) * 7.4 + 18).rounded(.up)
    }

    public static func plan(body: String, showsReply: Bool, showsSnooze: Bool, actionsVisible: Bool, contentWidth: CGFloat? = nil) -> Plan {
        let width = contentWidth ?? Self.contentWidth
        let lines = bodyLineCount(body, contentWidth: width)
        let split = actionSplit(showsReply: showsReply, showsSnooze: showsSnooze, contentWidth: width, actionsVisible: actionsVisible)
        let textBlock = titleLineHeight + (lines > 0 ? 1 + bodyLineHeight * CGFloat(lines) : 0)
        let header = max(iconSize, textBlock)
        var height = topPadding + header + bottomPadding
        if actionsVisible {
            height += rowGap + actionRowHeight
            if split.acceptOnOwnRow { height += rowGap + actionRowHeight }
        }
        let glassWidth = (contentWidth == nil ? cardWidth : width + horizontalPadding * 2)
        return Plan(
            bodyLines: lines,
            acceptOnOwnRow: split.acceptOnOwnRow,
            sharedTitles: split.sharedTitles,
            cardHeight: height,
            windowWidth: glassWidth + chromeBleed * 2,
            windowHeight: height + chromeBleed * 2 + stackFan,
            chromeBleed: chromeBleed)
    }

    /// How many body lines the card reserves, capped so a long notification stays a card.
    public static func bodyLineCount(_ body: String, contentWidth: CGFloat) -> Int {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }
        let textWidth = max(8, contentWidth - iconSize - 10)
        let perLine = max(8, Int(textWidth / 8.2))
        var lines = 0
        for raw in trimmed.split(separator: "\n", omittingEmptySubsequences: false) {
            lines += max(1, (raw.count + perLine - 1) / perLine)
        }
        return min(maxBodyLines, lines)
    }

    private static func actionSplit(showsReply: Bool, showsSnooze: Bool, contentWidth: CGFloat, actionsVisible: Bool) -> (acceptOnOwnRow: Bool, sharedTitles: [String]) {
        guard actionsVisible else { return (false, []) }
        var shared: [String] = []
        if showsReply { shared.append(replyTitle) }
        shared.append(dismissTitle)
        if showsSnooze { shared.append(snoozeTitle) }
        let companion = shared.reduce(CGFloat(0)) { $0 + buttonWidth($1) }
        let gaps = CGFloat(shared.count) * actionSpacing
        let needed = companion + gaps + buttonWidth(acceptTitle) + rowSlack
        let own = needed > contentWidth + 0.5
        if !own { shared.append(acceptTitle) }
        return (own, shared)
    }
}
