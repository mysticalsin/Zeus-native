import CoreGraphics
import Foundation

/// One notification measured for the notch stack. Titles stay as drawn; nothing is opened or dismissed.
public struct AlertCardMeasure: Equatable, Sendable {
    public var title: String
    public var body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

/// The notification-center card and the notch alert stack share one full-card size and one
/// Accept / Dismiss pair. The pair sits on its own row, wide enough that neither word is cut,
/// and the card is tall enough that the row is inside the card rather than under a clip.
public enum AlertCardChrome {
    public static let acceptTitle = "Accept"
    public static let dismissTitle = "Dismiss"
    public static let pair = [acceptTitle, dismissTitle]

    public static let cardWidth: CGFloat = 360
    public static let horizontalPadding: CGFloat = 14
    public static let verticalPadding: CGFloat = 12
    public static let icon: CGFloat = 30
    public static let pageIcon: CGFloat = 22
    public static let contentGap: CGFloat = 8
    public static let titleLineHeight: CGFloat = 18
    public static let bodyLineHeight: CGFloat = 16
    public static let maxTitleLines = 2
    public static let maxBodyLines = 3
    public static let buttonHeight: CGFloat = 24
    /// "Accept" at 10.5 semibold, plus the capsule padding, kept as a whole word.
    public static let acceptButtonWidth: CGFloat = 78
    /// "Dismiss" at 10.5 semibold, plus the capsule padding, kept as a whole word.
    public static let dismissButtonWidth: CGFloat = 92
    public static let fanStep: CGFloat = 8
    public static let gapBelowBody: CGFloat = 6
    /// Characters that fit beside the icon before the next line starts. Short on purpose, so the
    /// reserved height is never smaller than the text that actually wraps.
    public static let charactersPerLine = 28
    /// Room under the last line so a slightly taller font does not clip Accept or Dismiss.
    public static let clipSlack: CGFloat = 8

    /// How many lines the card reserves, capped, so a long note grows the card instead of being sliced.
    public static func wrappedLines(_ text: String, limit: Int) -> Int {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return 0 }
        let perLine = max(1, charactersPerLine)
        let lines = (trimmed.count + perLine - 1) / perLine
        return min(limit, max(1, lines))
    }

    /// A word that does not fit ends with an ellipsis. It is never cut off as a shorter word.
    public static func ellipsized(_ text: String, maxCharacters: Int) -> String {
        if text.count <= maxCharacters { return text }
        if maxCharacters <= 1 { return "…" }
        return String(text.prefix(maxCharacters - 1)) + "…"
    }

    /// Accept and Dismiss on one row, inside the card, with both words whole.
    public static func decisionRowFits(width: CGFloat = cardWidth) -> Bool {
        acceptButtonWidth + dismissButtonWidth + contentGap + horizontalPadding * 2 <= width
    }

    /// The page card: icon, title, body, then Accept and Dismiss.
    public static func pageHeight(title: String, body: String) -> CGFloat {
        verticalPadding * 2 + max(pageIcon, textBlock(title: title, body: body)) + contentGap + buttonHeight + clipSlack
    }

    /// The capsule at rest, or with the action rows when the pointer is on it.
    /// Reply and Snooze stay on the first action row. Accept and Dismiss stay on the second,
    /// so the pair is the same shape as the page card.
    public static func capsuleHeight(title: String, body: String, showsActions: Bool) -> CGFloat {
        var height = verticalPadding * 2 + max(icon, textBlock(title: title, body: body))
        if showsActions {
            height += contentGap + buttonHeight + contentGap + buttonHeight
        }
        return max(showsActions ? 128 : 64, height + clipSlack)
    }

    /// The front card plus each card behind it, so the fan is inside the stack instead of clipped off.
    public static func stackHeight(_ cards: [AlertCardMeasure], showsActions: Bool) -> CGFloat {
        guard !cards.isEmpty else { return 0 }
        var tallest: CGFloat = 0
        for (depth, card) in cards.prefix(3).enumerated() {
            let height = capsuleHeight(title: card.title, body: card.body, showsActions: showsActions && depth == 0)
            tallest = max(tallest, height + fanStep * CGFloat(depth))
        }
        return tallest
    }

    /// Screen rect for the stack, hung from the closed body that is actually drawn.
    public static func hitRect(screenMaxY: CGFloat, anchorMidX: CGFloat, closedBodyHeight: CGFloat,
                               topOffset: CGFloat, height: CGFloat) -> CGRect {
        let top = screenMaxY - topOffset - closedBodyHeight - gapBelowBody
        let safeHeight = max(0, height)
        return CGRect(x: anchorMidX - cardWidth / 2, y: top - safeHeight, width: cardWidth, height: safeHeight)
    }

    private static func textBlock(title: String, body: String) -> CGFloat {
        let titleLines = max(1, wrappedLines(title, limit: maxTitleLines))
        let bodyLines = wrappedLines(body, limit: maxBodyLines)
        var block = CGFloat(titleLines) * titleLineHeight
        if bodyLines > 0 { block += 2 + CGFloat(bodyLines) * bodyLineHeight }
        return block
    }
}
