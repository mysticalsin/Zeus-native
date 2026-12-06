import Foundation

/// How the Claude Code Accept card fits the notch window.
///
/// Accept, Deny, and Approve sit on their own row under the message. A long command wraps, and
/// what does not fit is counted instead of pushing the buttons out. The first answer is the only one.
public enum ClaudeAcceptCardLayout {
    /// Matches `GlanceTopBar.windowHeight`. The card stops above the bottom of that window.
    public static let windowHeight = 470.0
    /// Matches `TopBarPosition.maximum`, the lowest the bar sits.
    public static let barDrop = 24.0
    /// Peek content inset: the 8 pt shoulder plus the 14 pt peek padding.
    public static let contentInset = 22.0
    /// Reserved width of one character in the 12 pt button and message type, plus a little slack.
    public static let charWidth = 8.2
    public static let lineBox = 16.0
    public static let actionRow = 28.0
    public static let actionGap = 8.0
    public static let stackGap = 8.0
    public static let barGap = 10.0
    public static let header = 22.0
    public static let footer = 16.0
    public static let boxPad = 14.0
    public static let buttonPad = 28.0
    public static let copyLimit = 4_000

    /// The approval island does not take a status-colored stroke. The chip and the buttons are the mark.
    public static func drawsStatusOutline(whileApproval: Bool) -> Bool { !whileApproval }

    /// The bar does not repeat a status the card already shows.
    public static func repeatsStatusInBar(whileApproval: Bool) -> Bool { !whileApproval }

    /// The stored card copy: trimmed, capped, and not cut to a single 80-character line.
    public static func displayCopy(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard flat.count > copyLimit else { return flat }
        return String(flat.prefix(copyLimit))
    }

    /// Hidden-details sentence. Accept or Deny, and Approve or Deny, use the same shape.
    public static func notice(primary: String, secondary: String, inMeeting: Bool) -> String {
        let lead = inMeeting ? "Details hidden (Meeting mode). " : "Details hidden. "
        return lead + "\(primary) or \(secondary) here."
    }

    public struct Fit: Equatable, Sendable {
        /// The peek lays out this message and these buttons. A shown plan keeps its own view.
        public var ownsActions: Bool
        /// A diff stays above the command when details are visible.
        public var showsRichDetail: Bool
        public var message: String
        public var lineCount: Int
        public var moreText: String?
        public var boxed: Bool
        public var messageBlockHeight: Double
        public var actionBlockHeight: Double
        /// Leading to trailing. The last title is the filled primary (Accept or Approve).
        public var actions: [String]
        public var actionWidths: [Double]
        public var stacked: Bool
        public var cardWidth: Double
        /// A diff above the message, already short enough that the buttons stay in the window.
        public var richHeight: Double
        public var peekHeight: Double
        /// Button centre in the card: x from the left edge, y down from the top.
        public var primaryCenterX: Double
        public var primaryCenterY: Double
    }

    public enum Mode: Equatable, Sendable {
        /// Message, then the button row. `richHeight` is a diff drawn above the message.
        case actions(message: String, actions: [String], boxed: Bool, richHeight: Double, maxLines: Int, showsRichDetail: Bool)
        /// A shown plan or question keeps the height it already reserved.
        case legacy(extra: Double, wide: Bool)
    }

    public static func fit(mode: Mode, islandWidth: Double, barHeight: Double) -> Fit {
        let island = max(islandWidth, 1)
        let bar = max(barHeight, 1)
        switch mode {
        case .legacy(let extra, let wide):
            let width = max(island, wide ? 520 : 440)
            return Fit(ownsActions: false, showsRichDetail: false, message: "", lineCount: 0, moreText: nil,
                       boxed: false, messageBlockHeight: 0, actionBlockHeight: 0,
                       actions: [], actionWidths: [], stacked: false, cardWidth: width, richHeight: 0,
                       peekHeight: bar + 98 + max(0, extra), primaryCenterX: 0, primaryCenterY: 0)
        case .actions(let message, let actions, let boxed, let richHeight, let maxLines, let showsRichDetail):
            return actionFit(message: displayCopy(message), actions: actions.isEmpty ? ["Deny", "Accept"] : actions,
                             boxed: boxed, richHeight: max(0, richHeight), maxLines: max(1, maxLines),
                             showsRichDetail: showsRichDetail, island: island, bar: bar)
        }
    }

    /// Width reserved so the title is drawn in full.
    public static func buttonWidth(_ title: String) -> Double {
        Double(max(title.count, 1)) * charWidth + buttonPad
    }

    private static func actionFit(message: String, actions: [String], boxed: Bool, richHeight: Double,
                                  maxLines: Int, showsRichDetail: Bool, island: Double, bar: Double) -> Fit {
        let widths = actions.map(buttonWidth)
        let row = widths.reduce(0, +) + actionGap * Double(max(0, widths.count - 1))
        let widest = widths.max() ?? buttonWidth("Accept")
        var card = max(island, widest + contentInset * 2)
        let room = card - contentInset * 2
        let stacked = row > room
        if stacked { card = max(card, widest + contentInset * 2) }
        let textWidth = max(8 * charWidth, card - contentInset * 2 - (boxed ? 20 : 0))
        let columns = max(8, Int(textWidth / charWidth))
        let wrapped = message.isEmpty ? [] : wrap(message, columns: columns)
        let budget = max(lineBox + boxPad, windowHeight - barDrop - bar - barGap)
        let minBody = bodyHeight(shown: message.isEmpty ? 0 : 1, hidden: 0, boxed: boxed && !message.isEmpty,
                                rich: 0, stacked: stacked, actionCount: actions.count)
        // A diff is one more stacked child, so it also takes the gap above the message.
        // When the message will not all fit, the "+N more" line needs a reserved row too.
        let richGap = richHeight > 0 ? stackGap : 0
        let moreReserve = wrapped.count > 1 ? 4 + lineBox : 0
        let usedRich = min(richHeight, max(0, budget - minBody - richGap - moreReserve))
        var shown = wrapped.count
        var hidden = 0
        let cap = min(maxLines, max(shown, 1))
        if shown > cap {
            hidden = shown - cap
            shown = cap
        }
        while shown > 1 && bodyHeight(shown: shown, hidden: hidden, boxed: boxed, rich: usedRich, stacked: stacked, actionCount: actions.count) > budget {
            shown -= 1
            hidden += 1
        }
        let body = bodyHeight(shown: shown, hidden: hidden, boxed: message.isEmpty ? false : boxed, rich: usedRich,
                              stacked: stacked, actionCount: actions.count)
        let peek = bar + barGap + body
        let shownText = wrapped.prefix(shown).joined(separator: "\n")
        let primary = widths.last ?? buttonWidth("Accept")
        let primaryRight = card - contentInset
        let centerX = primaryRight - primary / 2
        let shownLines = message.isEmpty ? 0 : shown
        let messageBoxed = boxed && shownLines > 0
        let actionStart = blockTop(shown: shownLines, hidden: hidden, boxed: messageBoxed, rich: usedRich)
        let within = stacked ? Double(max(actions.count - 1, 0)) * (actionRow + actionGap) + actionRow / 2 : actionRow / 2
        return Fit(ownsActions: true, showsRichDetail: showsRichDetail, message: shownText,
                   lineCount: shownLines, moreText: hidden > 0 ? "+\(hidden) more" : nil,
                   boxed: messageBoxed,
                   messageBlockHeight: shownLines > 0 ? messageHeight(shown: shownLines, hidden: hidden, boxed: messageBoxed) : 0,
                   actionBlockHeight: actionHeight(stacked: stacked, count: actions.count),
                   actions: actions, actionWidths: widths, stacked: stacked, cardWidth: card, richHeight: usedRich, peekHeight: peek,
                   primaryCenterX: centerX, primaryCenterY: bar + barGap + actionStart + within)
    }

    /// Top of the button block, measured through the body the same way `bodyHeight` stacks its children.
    private static func blockTop(shown: Int, hidden: Int, boxed: Bool, rich: Double) -> Double {
        var children = 1
        var height = header
        if rich > 0 {
            children += 1
            height += rich
        }
        if shown > 0 {
            children += 1
            height += messageHeight(shown: shown, hidden: hidden, boxed: boxed)
        }
        return height + stackGap * Double(children)
    }

    private static func bodyHeight(shown: Int, hidden: Int, boxed: Bool, rich: Double, stacked: Bool, actionCount: Int) -> Double {
        var children = 2 // header and footer
        var height = header + footer
        if rich > 0 {
            children += 1
            height += rich
        }
        if shown > 0 {
            children += 1
            height += messageHeight(shown: shown, hidden: hidden, boxed: boxed)
        }
        children += 1
        height += actionHeight(stacked: stacked, count: actionCount)
        return height + stackGap * Double(children - 1)
    }

    private static func messageHeight(shown: Int, hidden: Int, boxed: Bool) -> Double {
        var height = Double(shown) * lineBox + (boxed ? boxPad : 0)
        if hidden > 0 { height += 4 + lineBox }
        return height
    }

    private static func actionHeight(stacked: Bool, count: Int) -> Double {
        let count = max(count, 1)
        if !stacked { return actionRow }
        return Double(count) * actionRow + actionGap * Double(count - 1)
    }

    /// Breaks on spaces and on a token longer than `columns`, so a path is not one cut-off line.
    public static func wrap(_ text: String, columns: Int) -> [String] {
        let columns = max(8, columns)
        var lines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if paragraph.isEmpty {
                lines.append("")
                continue
            }
            var current = ""
            for word in paragraph.split(separator: " ").map(String.init) where !word.isEmpty {
                for piece in chunks(word, columns: columns) {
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
        return lines.isEmpty ? [""] : lines
    }

    private static func chunks(_ word: String, columns: Int) -> [String] {
        guard word.count > columns else { return [word] }
        var parts: [String] = []
        var rest = word
        while rest.count > columns {
            parts.append(String(rest.prefix(columns)))
            rest = String(rest.dropFirst(columns))
        }
        if !rest.isEmpty { parts.append(rest) }
        return parts
    }
}

/// The first Accept, Deny, Approve, or timeout is the only answer.
public final class ClaudeAcceptGate: Equatable {
    public private(set) var verdict: String?
    public init() {}

    /// True when this call recorded the answer.
    public func answer(_ verdict: String) -> Bool {
        let trimmed = verdict.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, self.verdict == nil else { return false }
        self.verdict = trimmed
        return true
    }

    public static func == (lhs: ClaudeAcceptGate, rhs: ClaudeAcceptGate) -> Bool {
        lhs.verdict == rhs.verdict
    }
}
