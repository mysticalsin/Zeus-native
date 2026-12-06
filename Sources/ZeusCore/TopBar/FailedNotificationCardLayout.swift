import Foundation

/// The failure notice under the notch (Claude Code and the other agents).
///
/// The old card was one 58 pt row: the reason was cut to a single line and Open sat in that same row,
/// so the buttons were clipped by the notch outline. This measures a full card. The reason wraps on
/// word boundaries, and the Open / Accept row is reserved at the bottom so it stays inside the window.
public struct FailedNotificationCardLayout: Equatable, Sendable {
    /// Avatar row. The agent name and the Failed chip live here; they are not the reason.
    public static let headerHeight: CGFloat = 34
    public static let lineHeight: CGFloat = 16
    public static let lineSpacing: CGFloat = 4
    public static let sectionSpacing: CGFloat = 10
    /// NotchButton is 28 pt. The row is taller so the capsules are not flush with the card edge.
    public static let actionRowHeight: CGFloat = 36
    public static let bottomPadding: CGFloat = 8
    public static let horizontalPadding: CGFloat = 18
    /// Rounded 12.5 pt text in the 520 pt card, after the 18 pt side padding. Short of the real
    /// width, including wide capitals, so a wrapped line is not clipped into a second ellipsis.
    public static let charactersPerLine = 44
    /// A hook can hand over a whole transcript. Keep a bounded reason; the card wraps what remains.
    public static let preparedLimit = 1_200
    public static let openTitle = "Open"
    public static let acceptTitle = "Accept"
    public static let fallback = "The agent stopped with an error"

    public var lines: [String]
    public var hiddenLines: Int
    public var showsOpen: Bool
    public var height: CGFloat
    public var budget: CGFloat
    /// The reason the card is announcing, including text the window could not draw.
    public var spoken: String

    public var moreText: String? {
        switch hiddenLines {
        case 0: return nil
        case 1: return "+1 more line"
        default: return "+\(hiddenLines) more lines"
        }
    }

    /// Open, when the terminal can be brought forward, then Accept. Accept is always there.
    public var controls: [String] {
        (showsOpen ? [Self.openTitle] : []) + [Self.acceptTitle]
    }

    /// Top of the action row inside the card. The peek hangs this below the bar and the 10 pt gap.
    public var actionRowMinY: CGFloat { height - Self.bottomPadding - Self.actionRowHeight }

    /// True when the whole card, including Open and Accept, fits the budget the window allows.
    public var fitsWindow: Bool {
        height <= budget && actionRowMinY >= 0 && actionRowMinY + Self.actionRowHeight <= height
    }

    /// Room under the notch window once the bar, the gap and the lowest top-bar offset are spent.
    /// Same numbers as the selection-edit card, so Accept cannot be drawn past the window.
    public static func windowBudget(windowHeight: CGFloat, topOffset: CGFloat, barHeight: CGFloat, gap: CGFloat) -> CGFloat {
        max(0, windowHeight - topOffset - barHeight - gap)
    }

    /// Privacy and meeting mode replace the reason. The buttons stay.
    public static func displayReason(_ reason: String, detailsHidden: Bool, inMeeting: Bool) -> String {
        if detailsHidden {
            return inMeeting ? "Details hidden (Meeting mode)" : "Details hidden (Settings > Privacy)"
        }
        return reason
    }

    /// One line of text, cut on a word when it is longer than the card can keep.
    public static func prepare(_ text: String, limit: Int = preparedLimit) -> String {
        let flat = text.split(whereSeparator: { $0.isWhitespace }).map(String.init).joined(separator: " ")
        guard flat.count > limit, limit > 1 else { return flat }
        let head = flat.prefix(limit)
        if let space = head.lastIndex(of: " "), head.distance(from: head.startIndex, to: space) > limit / 2 {
            return String(head[..<space]) + "…"
        }
        return String(head) + "…"
    }

    public static func layout(reason: String, canOpen: Bool, budget: CGFloat) -> FailedNotificationCardLayout {
        let prepared = prepare(reason)
        let spoken = prepared.isEmpty ? fallback : prepared
        let wrapped = wrap(spoken, width: charactersPerLine)
        let chrome = headerHeight + sectionSpacing + sectionSpacing + actionRowHeight + bottomPadding
        let limit = max(budget, chrome)
        // Everything that fits is drawn. Only a reason that does not fit reserves a line for the count.
        let full = pack(wrapped, chrome: chrome, limit: limit, reserveMore: false)
        let shown: [String]
        var height: CGFloat
        var hidden = 0
        if full.shown.count == wrapped.count {
            shown = full.shown
            height = full.used
        } else {
            let partial = pack(wrapped, chrome: chrome, limit: limit, reserveMore: true)
            shown = partial.shown
            height = partial.used
            hidden = wrapped.count - shown.count
            if hidden > 0 {
                let more = (shown.isEmpty ? 0 : lineSpacing) + lineHeight
                if height + more <= limit {
                    height += more
                } else {
                    // No room to say lines were left out. Drop the count so the view does not draw a line
                    // the height does not include. The spoken reason still carries the full text.
                    hidden = 0
                }
            }
        }
        return FailedNotificationCardLayout(
            lines: shown, hiddenLines: hidden, showsOpen: canOpen, height: height, budget: budget, spoken: spoken)
    }

    private static func pack(_ lines: [String], chrome: CGFloat, limit: CGFloat, reserveMore: Bool) -> (shown: [String], used: CGFloat) {
        var shown: [String] = []
        var used = chrome
        for (index, line) in lines.enumerated() {
            let gap: CGFloat = shown.isEmpty ? 0 : lineSpacing
            let reserve: CGFloat = reserveMore && index < lines.count - 1 ? lineSpacing + lineHeight : 0
            if used + gap + lineHeight + reserve > limit { break }
            shown.append(line)
            used += gap + lineHeight
        }
        return (shown, used)
    }

    /// Words stay whole. A token longer than the line is split so it cannot paint past the card.
    static func wrap(_ text: String, width: Int) -> [String] {
        guard width > 0 else { return text.isEmpty ? [] : [text] }
        var lines: [String] = []
        var current = ""
        for word in text.split(separator: " ") {
            let word = String(word)
            if word.count > width {
                if !current.isEmpty { lines.append(current); current = "" }
                var rest = word
                while rest.count > width {
                    lines.append(String(rest.prefix(width)))
                    rest = String(rest.dropFirst(width))
                }
                current = rest
                continue
            }
            if current.isEmpty {
                current = word
            } else if current.count + 1 + word.count <= width {
                current += " " + word
            } else {
                lines.append(current)
                current = word
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
}
