import Foundation

/// The screen box of one drawn alert card. Foundation numbers only, so the notch hit can be tested
/// without AppKit. `y` is the bottom edge, as in AppKit.
public struct AlertHitBox: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public var maxY: Double { y + height }

    public func contains(_ px: Double, _ py: Double) -> Bool {
        px >= x && py >= y && px < x + width && py < y + height
    }
}

/// How tall a full alert card is, and where the notch must accept the pointer so Accept and Dismiss
/// are on that card. The view and the click rect both read this plan.
public struct AlertCardHit: Equatable, Sendable {
    public static let width = 360.0
    public static let gapUnderBody = 6.0
    /// The hover lift comes out of `gapUnderBody`, so the card never covers the closed body.
    public static let hoverLift = 2.0
    public static let buttonHeight = 28.0
    public static let buttonGap = 6.0
    public static let acceptWord = "Accept"
    public static let dismissWord = "Dismiss"
    public static let acceptMinWidth = 80.0
    public static let dismissMinWidth = 88.0
    public static let horizontalPadding = 14.0
    public static let verticalPadding = 12.0
    public static let icon = 30.0
    public static let iconGap = 10.0
    public static let titleAdvance = 8.0
    public static let bodyAdvance = 8.0
    public static let titleLine = 16.0
    public static let bodyLine = 15.0
    public static let textGap = 2.0
    public static let rowGap = 8.0
    public static let badgeReserve = 52.0
    public static let stackStep = 8.0
    public static let stackScaleStep = 0.06
    public static let maxBehind = 2
    /// The old click rect. A pill is 9 pt tall, but this bar is at least 30, and the height stops at the
    /// old hover capsule (104) plus a fixed slack. A full card's Accept row falls out of it.
    public static let legacyActionHeight = 104.0
    public static let legacySlack = 24.0

    public var titleLines: [String]
    public var bodyLines: [String]
    public var cardHeight: Double
    public var showsReplyRow: Bool

    public static func displayTitle(_ title: String, appName: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? appName : trimmed
    }

    public static func textWidth(badge: Bool) -> Double {
        width - horizontalPadding * 2 - icon - iconGap - (badge ? badgeReserve : 0)
    }

    /// Accept and Dismiss sit on their own row, and both words fit inside the card.
    public static func actionsFitOnTheCard() -> Bool {
        acceptMinWidth + buttonGap + dismissMinWidth <= width - horizontalPadding * 2
    }

    /// Distance from the top of the drawn card down to the bottom edge of Accept.
    public static func acceptBottom(_ plan: AlertCardHit) -> Double {
        plan.cardHeight - verticalPadding
    }

    public static func plan(title: String, body: String, showsReply: Bool, hovered: Bool,
                            decisionRow: Bool, badge: Bool) -> AlertCardHit {
        let width = textWidth(badge: badge)
        let titleLines = wrapped(title, width: width, advance: titleAdvance, limit: 2)
        let bodyLines = wrapped(body, width: width, advance: bodyAdvance, limit: 3)
        let titleBlock = titleLine * Double(max(titleLines.count, 1))
        let bodyBlock = bodyLines.isEmpty ? 0 : textGap + bodyLine * Double(bodyLines.count)
        let header = max(icon, titleBlock + bodyBlock)
        let replyRow = decisionRow && hovered
        let rows = (decisionRow ? 1 : 0) + (replyRow ? 1 : 0)
        let height = verticalPadding * 2 + header + Double(rows) * (rowGap + buttonHeight)
        return AlertCardHit(titleLines: titleLines, bodyLines: bodyLines, cardHeight: height, showsReplyRow: replyRow && showsReply)
    }

    /// How far the fanned cards hang below the front card. The view scales each card from the top
    /// (`1 - 0.06 * depth`) and drops it `8 * depth`.
    public static func fanExtra(cardHeight: Double, behind: Int) -> Double {
        let depth = min(max(behind, 0), maxBehind)
        guard depth > 0, cardHeight > 0 else { return 0 }
        var extra = 0.0
        for step in 1...depth {
            let scale = 1 - stackScaleStep * Double(step)
            let below = Double(step) * stackStep + cardHeight * scale - cardHeight
            extra = max(extra, below)
        }
        return max(0, extra)
    }

    /// The clickable rect. Its top includes the hover lift, which stays inside the gap under the closed body.
    /// Its height is this card plus any stack that hangs below it.
    public static func hitBox(screenMaxY: Double, anchorMidX: Double, topOffset: Double, bodyHeight: Double,
                              plan: AlertCardHit, behind: Int) -> AlertHitBox {
        let top = screenMaxY - topOffset - bodyHeight - gapUnderBody + hoverLift
        let height = plan.cardHeight + fanExtra(cardHeight: plan.cardHeight, behind: behind)
        return AlertHitBox(x: anchorMidX - width / 2, y: top - height, width: width, height: height)
    }

    /// The rect `notificationLineRect` used before this pass: a bar at least 30 pt tall, and a fixed 128 pt drop.
    public static func legacyBox(screenMaxY: Double, anchorMidX: Double, topOffset: Double, barHeight: Double) -> AlertHitBox {
        let top = screenMaxY - topOffset - barHeight - gapUnderBody
        let height = legacyActionHeight + legacySlack
        return AlertHitBox(x: anchorMidX - width / 2, y: top - height, width: width, height: height)
    }

    /// Whole words, up to `limit` lines. A line that still has more text ends on a word with an ellipsis.
    /// A single word longer than the line continues on the next line instead of being cut.
    public static func wrapped(_ text: String, width: Double, advance: Double, limit: Int) -> [String] {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        var remaining = flat.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard !remaining.isEmpty, limit > 0, advance > 0, width >= advance else { return [] }
        let maxChars = max(1, Int((width / advance).rounded(.down)))
        var lines: [String] = []
        while !remaining.isEmpty, lines.count < limit {
            if lines.count == limit - 1 {
                lines.append(fit(remaining.joined(separator: " "), maxChars: maxChars))
                break
            }
            var line = ""
            while let word = remaining.first {
                if line.isEmpty, word.count > maxChars {
                    lines.append(String(word.prefix(maxChars)))
                    let rest = String(word.dropFirst(maxChars))
                    remaining.removeFirst()
                    if !rest.isEmpty { remaining.insert(rest, at: 0) }
                    line = ""
                    break
                }
                let next = line.isEmpty ? word : line + " " + word
                if next.count > maxChars { break }
                line = next
                remaining.removeFirst()
            }
            if !line.isEmpty { lines.append(line) }
        }
        return lines
    }

    private static func fit(_ text: String, maxChars: Int) -> String {
        if text.count <= maxChars { return text }
        if maxChars <= 1 { return "…" }
        let room = maxChars - 1
        let prefix = String(text.prefix(room))
        if let space = prefix.lastIndex(of: " "), space > prefix.startIndex {
            return String(prefix[..<space]) + "…"
        }
        return prefix + "…"
    }
}
