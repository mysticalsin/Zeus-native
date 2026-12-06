import CoreGraphics
import Foundation

/// How a Claude Code peek card is measured so the island can show the whole Accept prompt
/// or the whole Failed notice. The view draws what this measures. A shorter slot used to
/// ellipsize the body or the buttons. Text longer than the notch window scrolls; it is not
/// cut to eighty characters or to a fixed line count.
public enum AgentPeekCardLayout {
    /// Taller than a 12 pt line, so the last visible line is not clipped inside its box.
    public static let bodyLineHeight: CGFloat = 22
    public static let titleHeight: CGFloat = 22
    public static let actionRowHeight: CGFloat = 28
    public static let cardPadding: CGFloat = 12
    public static let blockSpacing: CGFloat = 8
    public static let cardSlack: CGFloat = 8
    /// Wide enough for the title, a full message line, and Open plus close beside a hardware notch.
    public static let minimumWidth: CGFloat = 560
    /// The peek is padded by this much on each side before the island clips it.
    public static let contentInset: CGFloat = 22
    /// Each side of the hardware notch must hold a full title ("Claude Code") or status ("Needs you").
    public static let shoulderContent: CGFloat = 176
    public static let notchGapSlack: CGFloat = 8
    /// The one-line placeholder that read as a broken stub on the failed card.
    public static let retiredStub = "Details hidden (Settings > Privacy)"
    /// The hook used to store this many characters and an ellipsis. The card no longer does.
    public static let retiredOneLineLimit = 80
    /// The earlier card reserved at most this many body lines and ellipsized the rest.
    public static let retiredLineCap = 10
    /// Extra height when Approve/Deny move onto their own row under a wrapped command.
    public static let stackedCommandRow: CGFloat = 48
    /// A run longer than this is given a wrap point, and a line is measured at the same width.
    public static let charactersPerLine = 32
    /// The bar the peek is measured against when the caller does not pass the live notch height.
    public static let standardBarHeight: CGFloat = 32
    /// How far the Approve spark sits in from the island's trailing edge.
    public static let approveTrailingInset: CGFloat = 96

    public static var windowHeight: CGFloat { GlanceTopBar.windowHeight }
    public static var lowestBarOffset: CGFloat { CGFloat(TopBarPosition.maximum) }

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

    /// The text the card stores. Edges of blank space go; the middle, including a long path
    /// or a multi-line error, stays. Nothing is replaced with an ellipsis.
    public static func preserved(_ text: String) -> String {
        AgentHealthBox.trimmedDetail(text)
    }

    public static func shownBody(summary: String, detailsHidden: Bool, inMeeting: Bool, canOpen: Bool) -> String {
        if detailsHidden { return wrapping(hiddenBody(inMeeting: inMeeting, canOpen: canOpen)) }
        let trimmed = preserved(summary)
        return wrapping(trimmed.isEmpty ? "No further detail." : trimmed)
    }

    /// Command and question prompts. Accept is named when the card's primary action is Accept.
    public static func approvalBody(command: String, detailsHidden: Bool, inMeeting: Bool, offersAccept: Bool) -> String {
        guard detailsHidden else { return wrapping(preserved(command)) }
        let choice = offersAccept ? "Accept or Deny" : "Approve or Deny"
        let notice = inMeeting
            ? "Details are hidden during this meeting. \(choice) here. The command stays off this card."
            : "Details are hidden. \(choice) here, or turn details on in Settings > Privacy."
        return wrapping(notice)
    }

    /// VoiceOver and the tooltip read the message without the wrap marks.
    public static func spoken(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{200B}", with: "")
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

    private static func isBreak(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return false }
        switch scalar.value {
        case 0x20, 0x09, 0x0A, 0x0D, 0x00A0: return true
        default: return false
        }
    }

    /// Every line the body needs. There is no cap: a longer message scrolls instead of losing its tail.
    public static func bodyLines(_ text: String, charactersPerLine: Int = Self.charactersPerLine) -> Int {
        let per = max(charactersPerLine, 8)
        if text.isEmpty { return 1 }
        let pieces = text.split(separator: "\n", omittingEmptySubsequences: false)
        var lines = 0
        for piece in pieces {
            let visible = piece.reduce(into: 0) { count, ch in
                if ch != "\u{200B}" && ch != "\u{200C}" { count += 1 }
            }
            lines += max(1, (visible + per - 1) / per)
        }
        return max(lines, 1)
    }

    /// Lines that fit under the notch window with the bar, the title, and the action row still drawn.
    public static func visibleNoticeLines(body: String, barHeight: CGFloat) -> Int {
        let full = bodyLines(body)
        let fixed = cardPadding * 2 + titleHeight + blockSpacing * 2 + actionRowHeight + cardSlack
        let room = windowHeight - lowestBarOffset - barHeight - 10 - fixed
        let fit = max(1, Int(floor(room / bodyLineHeight)))
        return min(full, fit)
    }

    public static func noticeScrolls(body: String, barHeight: CGFloat) -> Bool {
        bodyLines(body) > visibleNoticeLines(body: body, barHeight: barHeight)
    }

    /// Height of the notice card: padding, title, the visible body, the action row, and a little slack.
    public static func noticeCardHeight(body: String, barHeight: CGFloat) -> CGFloat {
        let lines = CGFloat(visibleNoticeLines(body: body, barHeight: barHeight))
        return cardPadding * 2 + titleHeight + blockSpacing + lines * bodyLineHeight + blockSpacing + actionRowHeight + cardSlack
    }

    /// Lines after the first. The approval card's base height already includes one line.
    public static func extraBodyHeight(text: String) -> CGFloat {
        CGFloat(max(0, bodyLines(text) - 1)) * bodyLineHeight
    }

    public static func stackedCommandExtra(text: String) -> CGFloat {
        stackedCommandRow + extraBodyHeight(text: text)
    }

    /// The command row's extra height, capped so the island stays inside the notch window.
    /// The returned lines still scroll through the whole command.
    public static func commandExtra(text: String, barHeight: CGFloat) -> CGFloat {
        let wanted = stackedCommandExtra(text: text)
        let maxTotal = windowHeight - lowestBarOffset
        let maxExtra = maxTotal - barHeight - 98
        return min(wanted, max(stackedCommandRow, maxExtra))
    }

    public static func visibleCommandLines(text: String, barHeight: CGFloat) -> Int {
        let extra = commandExtra(text: text, barHeight: barHeight)
        let bodyExtra = max(0, extra - stackedCommandRow)
        let fromExtra = 1 + Int((bodyExtra / bodyLineHeight).rounded(.down))
        return min(bodyLines(text), max(1, fromExtra))
    }

    public static func commandScrolls(text: String, barHeight: CGFloat) -> Bool {
        bodyLines(text) > visibleCommandLines(text: text, barHeight: barHeight)
    }

    /// Centre of Approve / Accept, measured down from the top of the bar.
    public static func approveCenterBelowBar(visibleLines: Int, detailHeight: CGFloat) -> CGFloat {
        let textBox = CGFloat(max(visibleLines, 1)) * bodyLineHeight
        var y = 10 + titleHeight
        if detailHeight > 0 { y += blockSpacing + detailHeight }
        y += blockSpacing + textBox + blockSpacing + actionRowHeight / 2
        return y
    }
}

/// The failure reason and the Accept / Approve command the card stores.
/// Session rows still use a short label. These two strings are the whole message.
public enum AgentCardCopy {
    public static func failure(_ detail: String?) -> String {
        guard let detail else { return "The agent stopped with an error" }
        let kept = AgentPeekCardLayout.preserved(detail)
        return kept.isEmpty ? "The agent stopped with an error" : kept
    }

    public static func prompt(tool: String?, input: JSONValue?) -> String {
        if let command = input?["command"]?.stringValue {
            let kept = AgentPeekCardLayout.preserved(command)
            if !kept.isEmpty { return kept }
        }
        if let path = input?["file_path"]?.stringValue {
            return "\(tool ?? "Edit") \(URL(fileURLWithPath: path).lastPathComponent)"
        }
        if let url = input?["url"]?.stringValue {
            let kept = AgentPeekCardLayout.preserved(url)
            if !kept.isEmpty { return "\(tool ?? "Fetch") \(kept)" }
        }
        return tool ?? "tool call"
    }
}
