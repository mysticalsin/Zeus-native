import CoreGraphics
import Foundation

/// How a Claude Code peek is measured so the island can show the message and the action row.
/// The view draws these sizes. A shorter slot clips the body or the buttons.
public enum AgentPeekCardLayout {
    /// As many lines as fit under the notch window with the bar, the drop, and the action row still on screen.
    public static let bodyLineLimit = 10
    /// Taller than a 12 pt line, so the last line is not clipped inside its box.
    public static let lineBox: CGFloat = 20
    public static let titleHeight: CGFloat = 22
    public static let buttonRowHeight: CGFloat = 28
    public static let cardPadding: CGFloat = 12
    public static let blockSpacing: CGFloat = 8
    /// Empty room under the action row so a slightly taller title cannot push Open or close out.
    public static let cardSlack: CGFloat = 8
    /// Wide enough for a title, a full message line, and Open plus close beside a hardware notch.
    public static let minimumWidth: CGFloat = 560
    /// The peek is padded by this much on each side before the island clips it. Same number the canvas uses
    /// (8 pt shoulder + 14 pt).
    public static let contentInset: CGFloat = 22
    /// Each side of the hardware notch holds a full title ("Claude Code") or status ("Needs you").
    public static let shoulderContent: CGFloat = 176
    public static let notchGapSlack: CGFloat = 8
    /// The one-line placeholder that read as a broken stub on the failed card.
    public static let retiredStub = "Details hidden (Settings > Privacy)"
    /// Extra height when Approve and Deny move onto their own row under a one-line command.
    /// The approval island's base already includes the old inline row.
    public static let stackedCommandRow: CGFloat = 56
    /// A run longer than this is given a wrap point. A line is measured at the same width, which is
    /// narrower than the card, so the reserved box is at least as tall as the text.
    public static let charactersPerLine = 36
    public static let commandBoxPadding: CGFloat = 7
    public static let approvalHeaderHeight: CGFloat = 22
    public static let approvalSpacing: CGFloat = 8
    public static let peekCardGap: CGFloat = 10
    public static let countdownRowHeight: CGFloat = 18
    /// From the island's right edge to the centre of the trailing Accept, Approve, or Open button.
    public static let primaryButtonFromRightEdge: CGFloat = 64
    public static let acceptTitle = "Accept"
    public static let denyTitle = "Deny"
    public static let approveTitle = "Approve"

    /// A failed or stalled island does not wear a status-colored stroke. That line read as a
    /// debug outline around the whole banner. The card's chip is the status.
    public static func drawsIslandOutline(for state: AgentRunState) -> Bool {
        switch state {
        case .failed, .stalled: false
        case .idle, .working, .needsYou, .done: true
        }
    }

    /// The word in the peek bar. Empty when the card under the bar already shows that chip:
    /// the bar copy sat in the notch shoulder and was cut off ("Faile").
    public static func barStatus(state: AgentRunState, cardShowsStatusChip: Bool) -> String {
        if cardShowsStatusChip { return "" }
        switch state {
        case .needsYou: return "Needs you"
        case .working: return "Running"
        case .done: return "Done"
        case .failed: return "Failed"
        case .stalled: return "Quiet"
        case .idle: return ""
        }
    }

    /// The clear gap the bar leaves for the hardware notch. The island width uses the same gap,
    /// so each shoulder stays `shoulderContent` wide.
    public static func notchGap(notchWidth: CGFloat) -> CGFloat {
        let notch = notchWidth.isFinite && notchWidth > 0 ? notchWidth : 0
        return notch > 0 ? notch + notchGapSlack : 12
    }

    /// Privacy keeps the agent's own words off the card. The notice is a full sentence, and
    /// Open is the way to read them when the terminal is known.
    public static func hiddenBody(inMeeting: Bool, canOpen: Bool) -> String {
        if inMeeting {
            return canOpen
                ? "Details are hidden during this meeting. Open the terminal to read the full message."
                : "Details are hidden during this meeting. The full message stays off this card."
        }
        return canOpen
            ? "Details are hidden. Open the terminal to read the full message, or turn details on in Settings > Privacy."
            : "Details are hidden. Turn details on in Settings > Privacy to read the full message on this card."
    }

    public static func shownBody(summary: String, detailsHidden: Bool, inMeeting: Bool, canOpen: Bool) -> String {
        if detailsHidden { return wrapping(hiddenBody(inMeeting: inMeeting, canOpen: canOpen)) }
        let trimmed = AgentHealthBox.trimmedDetail(summary)
        return wrapping(trimmed.isEmpty ? "No further detail." : trimmed)
    }

    /// Command and question prompts. Accept is named when the card's primary action is Accept.
    public static func approvalBody(command: String, detailsHidden: Bool, inMeeting: Bool, offersAccept: Bool) -> String {
        guard detailsHidden else { return wrapping(command) }
        let choice = offersAccept ? "\(acceptTitle) or \(denyTitle)" : "\(approveTitle) or \(denyTitle)"
        let notice = inMeeting
            ? "Details are hidden during this meeting. \(choice) here. The command stays off this card."
            : "Details are hidden. \(choice) here, or turn details on in Settings > Privacy."
        return wrapping(notice)
    }

    /// Island width that keeps a full title on each side of the hardware notch. `floor` is the
    /// card's own minimum (a question card is wider than a one-line command).
    public static func islandWidth(notchWidth: CGFloat, floor: CGFloat) -> CGFloat {
        let gap = notchGap(notchWidth: notchWidth)
        let fitted = gap + 2 * contentInset + 2 * shoulderContent
        let base = floor.isFinite ? floor : 0
        return max(base, fitted)
    }

    /// Puts a wrap point in a run with no spaces, so a long path is not one ellipsized line.
    /// Ordinary spaces are left alone. U+200C (the command joiner) is not a break.
    public static func wrapping(_ text: String, every: Int = Self.charactersPerLine) -> String {
        let limit = max(every, 8)
        var out = ""
        out.reserveCapacity(text.count + text.count / limit)
        var run = 0
        for character in text {
            if isBreak(character) || character == "\u{200B}" {
                run = 0
                out.append(character)
                continue
            }
            if run >= limit {
                out.append("\u{200B}")
                run = 0
            }
            out.append(character)
            run += 1
        }
        return out
    }

    /// Lines the body needs, capped so the card stays inside the notch window.
    /// Measured narrower than the card, so the box is not shorter than the wrapped text.
    public static func bodyLines(_ text: String, charactersPerLine: Int = Self.charactersPerLine) -> Int {
        let per = max(charactersPerLine, 8)
        if text.isEmpty { return 1 }
        var lines = 0
        for row in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let pieces = row.split(separator: "\u{200B}", omittingEmptySubsequences: false)
            if pieces.isEmpty {
                lines += 1
                continue
            }
            for piece in pieces {
                lines += max(1, (piece.count + per - 1) / per)
            }
        }
        return min(max(lines, 1), bodyLineLimit)
    }

    /// Height of the whole notice card: padding, title, the body, the action row, and a little slack.
    public static func cardHeight(body: String) -> CGFloat {
        let lines = CGFloat(bodyLines(body))
        return cardPadding * 2 + titleHeight + blockSpacing + lines * lineBox + blockSpacing + buttonRowHeight + cardSlack
    }

    public static func commandBoxHeight(lines: Int) -> CGFloat {
        CGFloat(max(lines, 1)) * lineBox + commandBoxPadding * 2
    }

    /// Centre of Approve or Deny, measured down from the bottom of the peek bar.
    public static func approveCenterBelowBar(lines: Int) -> CGFloat {
        peekCardGap + approvalHeaderHeight + approvalSpacing + commandBoxHeight(lines: lines)
            + approvalSpacing + buttonRowHeight / 2
    }

    /// Bottom of the countdown row under those buttons, from the bottom of the peek bar.
    public static func approvalBottom(lines: Int) -> CGFloat {
        approveCenterBelowBar(lines: lines) + buttonRowHeight / 2 + approvalSpacing + countdownRowHeight
    }

    /// Lines after the first. The approval card's base height already includes one line.
    public static func extraBodyHeight(text: String) -> CGFloat {
        CGFloat(max(0, bodyLines(text) - 1)) * lineBox
    }

    public static func stackedCommandExtra(text: String) -> CGFloat {
        stackedCommandRow + extraBodyHeight(text: text)
    }

    /// Space, tab, newline, carriage return, and no-break space. U+200B and U+200C are not breaks
    /// here except where `wrapping` inserts U+200B on purpose. Linux treats U+200B as whitespace
    /// in `CharacterSet`, so this set is explicit.
    private static func isBreak(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return false }
        switch scalar.value {
        case 0x20, 0x09, 0x0A, 0x0D, 0x00A0: return true
        default: return false
        }
    }
}
