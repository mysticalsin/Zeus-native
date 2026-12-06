import Foundation

/// How Accept and Dismiss are drawn on an alert.
///
/// Accept is the one filled primary. Dismiss is the quiet secondary beside it, in that order.
/// Both words stay whole, the pair fits the card, and a press stays full size when motion is reduced.
/// This type does not open an app, hide a card, or read a screen.
public enum AlertDecisionPolish {
    public static let acceptTitle = "Accept"
    public static let dismissTitle = "Dismiss"
    public static let order = [acceptTitle, dismissTitle]

    public enum Role: String, Equatable, Sendable {
        case primary
        case secondary
    }

    /// Accept fills. Dismiss stays quiet. Any other word is not this pair.
    public static func role(of title: String) -> Role? {
        switch title {
        case acceptTitle: return .primary
        case dismissTitle: return .secondary
        default: return nil
        }
    }

    public static let acceptHint = "Opens this alert's app."
    public static let dismissHint = "Hides this card here. Notification Center stays as it is."

    /// Deep accent fill, light text, so the primary stays readable.
    public static let primaryFill = "accentDeep"
    public static let primaryText = "cloudPrimary"
    /// Quiet fill, secondary text. A hairline keeps the control findable.
    public static let secondaryFill = "quiet"
    public static let secondaryText = "cloudSecondary"

    public static let buttonHeight = 28.0
    public static let focusRing = 2.0
    /// "Accept" at 12 semibold, plus the capsule padding, kept as a whole word.
    public static let acceptWidth = 88.0
    /// "Dismiss" is the longer word, so its capsule is wider than Accept.
    public static let dismissWidth = 100.0
    public static let gap = 8.0
    public static let horizontalPadding = 14.0
    public static let cardWidth = 360.0
    /// A conservative width per character, so the reserved capsule is never narrower than the word.
    public static let characterWidth = 8.0
    public static let labelPadding = 28.0
    public static let pressedOpacity = 0.7

    public static let capsuleRestHeight = 64.0
    /// Rest content, then Reply or Snooze, then the Accept and Dismiss row, plus padding and a little slack.
    public static let capsuleActionHeight = 132.0
    public static let pageIcon = 22.0
    public static let pageRowHeight = 86.0

    public static func hint(for title: String) -> String? {
        switch role(of: title) {
        case .primary: return acceptHint
        case .secondary: return dismissHint
        case nil: return nil
        }
    }

    public static func width(for title: String) -> Double? {
        switch role(of: title) {
        case .primary: return acceptWidth
        case .secondary: return dismissWidth
        case nil: return nil
        }
    }

    /// The reserved width holds the whole word. A title outside the pair does not.
    public static func showsWhole(_ title: String) -> Bool {
        guard let width = width(for: title) else { return false }
        return width >= Double(title.count) * characterWidth + labelPadding
    }

    /// Accept and Dismiss on one row, inside the card, with both words whole.
    public static func pairFits(width: Double = cardWidth) -> Bool {
        acceptWidth + dismissWidth + gap + horizontalPadding * 2 <= width
    }

    /// The shared press scale, or full size when motion is reduced. The press stays visible as opacity.
    public static func pressScale(reducedMotion: Bool) -> Double {
        reducedMotion ? 1 : MotionTokens.pressScale
    }
}
