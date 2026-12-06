import Foundation

/// The Claude Code prompt inside the notch: the message, then Accept (or Approve) on its own row.
///
/// The row is only the buttons. The message sits above it in its own block, and the card stops
/// inside the notch window even when the command is long. Measurement and the view use these
/// constants, so the button that is drawn is the button this fit places.
public enum ClaudePromptCardLayout {
    public static let windowHeight = 470.0
    public static let barDrop = 24.0
    /// Peek canvas inset: 8 pt shoulder plus 14 pt padding. The button's place is measured from the card's left edge.
    public static let horizontalInset = 22.0
    public static let boxPadX = 12.0
    public static let boxPadY = 10.0
    public static let lineBox = 20.0
    public static let moreLine = 14.0
    public static let moreGap = 4.0
    public static let header = 22.0
    public static let actionRow = 32.0
    public static let footer = 18.0
    public static let gap = 10.0
    public static let barGap = 10.0
    /// The old one-line card reserved this much under the bar, including `barGap`.
    public static let peekBase = 98.0
    /// Three lines, then "+N more". A longer block pushes Accept past the open Home panel inside the notch window.
    public static let maxLines = 3
    public static let copyLimit = 1200
    /// Room under a diff so Deny and Approve sit on their own row without leaving the reserved card.
    public static let diffActionExtra = 14.0
    /// The compact hidden plan or question still uses this extra; the notice has to fit inside it.
    public static let compactExtra = 72.0

    public struct Fit: Equatable {
        public var message: String
        public var moreText: String?
        public var lineCount: Int
        public var messageHeight: Double
        public var monospaced: Bool
        public var primary: String
        public var secondary: String
        public var primaryWidth: Double
        public var secondaryWidth: Double
        public var contentWidth: Double
        public var bodyHeight: Double
        public var extra: Double
        /// Centre of the primary button, from the left and the top of the peek card.
        public var primaryCenterX: Double
        public var primaryCenterY: Double
        /// Top of the button row. It is never on the message's row.
        public var actionTop: Double
        public var messageBottom: Double
    }

    /// A breathing status stroke around an approval card reads as a broken outline. Other peeks keep theirs.
    public static func drawsStatusOutline(whileApproval: Bool) -> Bool { !whileApproval }

    /// The bar already names the agent. Repeating Needs you there clips against the notch.
    public static func repeatsStatusInBar(whileApproval: Bool) -> Bool { !whileApproval }

    /// What VoiceOver reads. The card itself does not end the message with an ellipsis.
    public static func spoken(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if flat.count <= 80 { return flat }
        return String(flat.prefix(79)) + "…"
    }

    /// The command the card stores. Newlines stay so a Send or Trash preview still breaks, and nothing is cut with an ellipsis.
    public static func displayCopy(_ text: String) -> String {
        var raw = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("\n") {
            raw = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        guard raw.count > copyLimit else { return raw }
        return String(raw.prefix(copyLimit))
    }

    /// A full sentence when the command itself stays off the card. It does not name a settings path.
    public static func notice(primary: String, secondary: String, inMeeting: Bool) -> String {
        let whereHidden = inMeeting ? "Details hidden (Meeting mode)." : "Details hidden."
        return "\(whereHidden) \(primary) or \(secondary) here."
    }

    /// Width of a 12 pt semibold title plus the capsule's horizontal padding. The title is not ellipsized.
    public static func buttonWidth(_ title: String) -> Double {
        max(64, Double(title.count) * 7.6 + 28)
    }

    /// `contentWidth` is the column the message and the buttons share, already inside the card's padding.
    public static func fit(message: String, primary: String, secondary: String, monospaced: Bool,
                           contentWidth: Double, barHeight: Double) -> Fit {
        let content = max(160, contentWidth)
        let columns = max(12, Int((content - 2 * boxPadX) / (monospaced ? 7.6 : 7.0)))
        let lines = wrap(message, columns: columns)
        let shownCount = min(maxLines, lines.count)
        let shown = shownCount > 0 ? lines.prefix(shownCount).joined(separator: "\n") : ""
        let hidden = max(0, lines.count - shownCount)
        let more = hidden > 0 ? "+\(hidden) more" : nil
        var messageHeight = 0.0
        if shownCount > 0 {
            messageHeight = Double(shownCount) * lineBox + 2 * boxPadY
            if hidden > 0 { messageHeight += moreGap + moreLine }
        }
        let primaryWidth = buttonWidth(primary)
        let secondaryWidth = buttonWidth(secondary)
        var children = header + actionRow + footer
        var gaps = 2 // header–action and action–footer, when there is no message
        if messageHeight > 0 {
            children += messageHeight
            gaps = 3
        }
        let body = children + gap * Double(gaps)
        let extra = max(0, body - (peekBase - barGap))
        let messageTop = barHeight + barGap + header + gap
        let messageBottom = messageHeight > 0 ? messageTop + messageHeight : messageTop - gap
        let actionTop = messageBottom + gap
        let primaryRight = horizontalInset + content
        return Fit(message: shown, moreText: more, lineCount: shownCount, messageHeight: messageHeight,
                   monospaced: monospaced, primary: primary, secondary: secondary,
                   primaryWidth: primaryWidth, secondaryWidth: secondaryWidth, contentWidth: content,
                   bodyHeight: body, extra: extra,
                   primaryCenterX: primaryRight - primaryWidth / 2,
                   primaryCenterY: actionTop + actionRow / 2,
                   actionTop: actionTop, messageBottom: messageBottom)
    }

    /// The body that fits in `peekBase + extra`, including the gap under the bar.
    public static func bodyBudget(extra: Double) -> Double { peekBase - barGap + extra }

    /// Breaks on spaces and on `/`, so a path wraps at a directory instead of being cut mid-glyph.
    public static func wrap(_ text: String, columns: Int) -> [String] {
        let columns = max(8, columns)
        var lines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if paragraph.isEmpty {
                lines.append("")
                continue
            }
            var current = ""
            for word in paragraph.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init) where !word.isEmpty {
                for piece in pieces(word, columns: columns) {
                    if current.isEmpty {
                        current = piece
                    } else if current.count + 1 + piece.count <= columns {
                        current += " " + piece
                    } else {
                        lines.append(current)
                        current = piece
                    }
                }
            }
            if !current.isEmpty { lines.append(current) }
        }
        return lines.isEmpty ? [] : lines
    }

    private static func pieces(_ word: String, columns: Int) -> [String] {
        if word.count <= columns { return [word] }
        var parts: [String] = []
        var current = ""
        for character in word {
            current.append(character)
            let atSlash = character == "/" && current.count >= 8
            if atSlash || current.count >= columns {
                parts.append(current)
                current = ""
            }
        }
        if !current.isEmpty { parts.append(current) }
        return parts.isEmpty ? [String(word.prefix(columns))] : parts
    }
}
