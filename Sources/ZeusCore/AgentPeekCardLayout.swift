import CoreGraphics
import Foundation

/// How a Claude Code (and other agent) peek card is measured so the island can show the whole
/// message and the action row. The view draws what this measures; a shorter slot clips the body
/// or the buttons.
public enum AgentPeekCardLayout {
    public static let bodyLineLimit = 4
    public static let bodyLineHeight: CGFloat = 18
    public static let titleHeight: CGFloat = 18
    public static let actionRowHeight: CGFloat = 28
    public static let cardPadding: CGFloat = 12
    public static let blockSpacing: CGFloat = 8
    /// Wide enough for the title, a full message line, and Open plus close beside a hardware notch.
    public static let minimumWidth: CGFloat = 560
    /// The one-line placeholder that read as a broken stub on the failed card.
    public static let retiredStub = "Details hidden (Settings > Privacy)"
    /// Extra height when Approve/Deny move onto their own row under a wrapped command.
    public static let stackedCommandRow: CGFloat = 36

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
        case .needsYou: "Needs you"
        case .working: "Running"
        case .done: "Done"
        case .failed: "Failed"
        case .stalled: "Quiet"
        case .idle: ""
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
        if detailsHidden { return hiddenBody(inMeeting: inMeeting, canOpen: canOpen) }
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "No further detail." : summary
    }

    /// Command and question prompts. Accept is named when the card's primary action is Accept.
    public static func approvalBody(command: String, detailsHidden: Bool, inMeeting: Bool, offersAccept: Bool) -> String {
        guard detailsHidden else { return command }
        let choice = offersAccept ? "Accept or Deny" : "Approve or Deny"
        if inMeeting {
            return "Details are hidden during this meeting. \(choice) here. The command stays off this card."
        }
        return "Details are hidden. \(choice) here, or turn details on in Settings > Privacy."
    }

    /// Lines the body needs at `charactersPerLine`, capped so the card stays inside the notch window.
    public static func bodyLines(_ text: String, charactersPerLine: Int = 40) -> Int {
        let per = max(charactersPerLine, 8)
        if text.isEmpty { return 1 }
        let pieces = text.split(separator: "\n", omittingEmptySubsequences: false)
        var lines = 0
        for piece in pieces {
            lines += max(1, (piece.count + per - 1) / per)
        }
        return min(max(lines, 1), bodyLineLimit)
    }

    /// Height of the whole notice card: padding, title, the body, and the action row.
    public static func cardHeight(body: String) -> CGFloat {
        let lines = CGFloat(bodyLines(body))
        return cardPadding * 2 + titleHeight + blockSpacing + lines * bodyLineHeight + blockSpacing + actionRowHeight
    }

    /// Lines after the first. The approval card's base height already includes one line.
    public static func extraBodyHeight(text: String) -> CGFloat {
        CGFloat(max(0, bodyLines(text) - 1)) * bodyLineHeight
    }

    public static func stackedCommandExtra(text: String) -> CGFloat {
        stackedCommandRow + extraBodyHeight(text: text)
    }
}
