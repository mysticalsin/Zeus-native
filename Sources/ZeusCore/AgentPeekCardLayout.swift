import CoreGraphics
import Foundation

/// How a Claude Code (and other agent) peek card is measured so the island can show the whole
/// message and the action row. The view draws what this measures; a shorter slot clips the body
/// or the buttons.
public enum AgentPeekCardLayout {
    /// As many lines as fit under the notch window with the bar, the drop, and the action row still on screen.
    public static let bodyLineLimit = 10
    /// Taller than a 12 pt line, so the last line is not clipped inside its box.
    public static let bodyLineHeight: CGFloat = 22
    public static let titleHeight: CGFloat = 22
    public static let actionRowHeight: CGFloat = 28
    public static let cardPadding: CGFloat = 12
    public static let blockSpacing: CGFloat = 8
    /// Empty room under the action row so a slightly taller title cannot push Open or close out.
    public static let cardSlack: CGFloat = 8
    /// Wide enough for the title, a full message line, and Open plus close beside a hardware notch.
    public static let minimumWidth: CGFloat = 560
    /// The peek is padded by this much on each side before the island clips it. Same number the canvas uses.
    public static let contentInset: CGFloat = 22
    /// Each side of the hardware notch must hold a full title ("Claude Code") or status ("Needs you").
    public static let shoulderContent: CGFloat = 176
    public static let notchGapSlack: CGFloat = 8
    /// The one-line placeholder that read as a broken stub on the failed card.
    public static let retiredStub = "Details hidden (Settings > Privacy)"
    /// Extra height when Approve/Deny move onto their own row under a wrapped command.
    public static let stackedCommandRow: CGFloat = 48
    /// A run longer than this is given a wrap point, and a line is measured at the same width.
    public static let charactersPerLine = 32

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
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        return wrapping(trimmed.isEmpty ? "No further detail." : summary)
    }

    /// Command and question prompts. Accept is named when the card's primary action is Accept.
    public static func approvalBody(command: String, detailsHidden: Bool, inMeeting: Bool, offersAccept: Bool) -> String {
        guard detailsHidden else { return wrapping(command) }
        let choice = offersAccept ? "Accept or Deny" : "Approve or Deny"
        let notice = inMeeting
            ? "Details are hidden during this meeting. \(choice) here. The command stays off this card."
            : "Details are hidden. \(choice) here, or turn details on in Settings > Privacy."
        return wrapping(notice)
    }

    /// Island width that keeps a full title on each side of the hardware notch. `floor` is the
    /// card's own minimum (a question card is wider than a one-line command).
    public static func islandWidth(notchWidth: CGFloat, floor: CGFloat) -> CGFloat {
        let notch = notchWidth.isFinite && notchWidth > 0 ? notchWidth : 0
        let gap = notch > 0 ? notch + notchGapSlack : 12
        let fitted = gap + 2 * contentInset + 2 * shoulderContent
        let base = floor.isFinite ? floor : 0
        return max(base, fitted)
    }

    /// Puts a wrap point in a run with no spaces, so a long path or flag is not one ellipsized line.
    public static func wrapping(_ text: String, every: Int = Self.charactersPerLine) -> String {
        let limit = max(every, 8)
        var out = ""
        out.reserveCapacity(text.count + text.count / limit)
        var run = 0
        for character in text {
            if character.isWhitespace || character == "\u{200B}" {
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

    /// Lines the body needs at `charactersPerLine`, capped so the card stays inside the notch window.
    public static func bodyLines(_ text: String, charactersPerLine: Int = Self.charactersPerLine) -> Int {
        let per = max(charactersPerLine, 8)
        if text.isEmpty { return 1 }
        let pieces = text.split(separator: "\n", omittingEmptySubsequences: false)
        var lines = 0
        for piece in pieces {
            lines += max(1, (piece.count + per - 1) / per)
        }
        return min(max(lines, 1), bodyLineLimit)
    }

    /// Height of the whole notice card: padding, title, the body, the action row, and a little slack.
    public static func cardHeight(body: String) -> CGFloat {
        let lines = CGFloat(bodyLines(body))
        return cardPadding * 2 + titleHeight + blockSpacing + lines * bodyLineHeight + blockSpacing + actionRowHeight + cardSlack
    }

    /// Lines after the first. The approval card's base height already includes one line.
    public static func extraBodyHeight(text: String) -> CGFloat {
        CGFloat(max(0, bodyLines(text) - 1)) * bodyLineHeight
    }

    public static func stackedCommandExtra(text: String) -> CGFloat {
        stackedCommandRow + extraBodyHeight(text: text)
    }
}
