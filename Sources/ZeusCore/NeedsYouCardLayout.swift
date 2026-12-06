import CoreGraphics
import Foundation

/// How the permission card is measured when an agent is waiting for a yes or no.
///
/// The command sits in its own block. Approve and Deny sit on the row under it, so a long
/// command cannot squeeze those words off the card. The island is wide enough that "Needs you"
/// fits on each side of a hardware notch. The view draws what this measures.
public enum NeedsYouCardLayout {
    public static let status = "Needs you"
    public static let approveTitle = "Approve"
    public static let denyTitle = "Deny"
    /// The one-line placeholder the permission card used to show instead of a choice.
    public static let retiredStub = "Details hidden (Settings > Privacy)"
    public static let meetingStub = "Details hidden (Meeting mode)"
    /// As many command lines as fit under the notch window with the bar and the action row still on screen.
    public static let bodyLineLimit = 8
    /// Taller than a 12 pt line, so the last line is not clipped inside its box.
    public static let bodyLineHeight: CGFloat = 18
    /// The old card put the command and the buttons on one line. This is the row that moves under the message,
    /// plus the gap above it.
    public static let stackedActionRow: CGFloat = 44
    /// A run longer than this is given a wrap point. The narrowest permission card is measured at this width,
    /// so a wider island still has room and a long path is not one ellipsized line.
    public static let charactersPerLine = 40
    /// The peek is padded by this much on each side before the island clips it.
    public static let contentInset: CGFloat = 22
    /// Each side of the hardware notch must hold a full status ("Needs you") or a short agent name.
    public static let shoulderContent: CGFloat = 168
    public static let notchGapSlack: CGFloat = 8
    /// Approve is the longest of Approve, Deny, and Accept. The label box is at least this wide.
    public static let actionLabelWidth: CGFloat = 72

    /// Island width that keeps a full status on each side of the hardware notch. `floor` is the card's own
    /// minimum (a question card is wider than a one-line command).
    public static func islandWidth(notchWidth: CGFloat, floor: CGFloat) -> CGFloat {
        let notch = notchWidth.isFinite && notchWidth > 0 ? notchWidth : 0
        let gap = notch > 0 ? notch + notchGapSlack : 12
        let fitted = gap + 2 * contentInset + 2 * shoulderContent
        let base = floor.isFinite ? max(floor, 0) : 0
        return max(base, fitted)
    }

    /// Room on one side of the notch, inside the content inset.
    public static func shoulderWidth(island: CGFloat, notchWidth: CGFloat) -> CGFloat {
        let notch = notchWidth.isFinite && notchWidth > 0 ? notchWidth : 0
        let gap = notch > 0 ? notch + notchGapSlack : 12
        let content = (island.isFinite ? island : 0) - 2 * contentInset
        return (content - gap) / 2
    }

    /// True when the word on the button is the whole action, not a clipped prefix.
    public static func actionIsClear(_ title: String) -> Bool {
        title == approveTitle || title == denyTitle || title == "Accept"
    }

    /// Command and question prompts. Accept is named when the card's primary action is Accept.
    /// A hidden card never includes the command.
    public static func body(command: String, detailsHidden: Bool, inMeeting: Bool, offersAccept: Bool) -> String {
        guard detailsHidden else { return wrapping(command) }
        let choice = offersAccept ? "Accept or Deny" : "Approve or Deny"
        let notice = inMeeting
            ? "Details are hidden during this meeting. \(choice) here. The command stays off this card."
            : "Details are hidden. \(choice) here, or turn details on in Settings > Privacy."
        return wrapping(notice)
    }

    /// Puts a wrap point in a run with no spaces, so a long path or flag is not one ellipsized line.
    public static func wrapping(_ text: String, every: Int = Self.charactersPerLine) -> String {
        let limit = max(every, 8)
        var out = ""
        out.reserveCapacity(text.count + text.count / limit)
        var run = 0
        for character in text {
            if character == "\u{200B}" || character == "\u{200C}" || character.isWhitespace {
                if character.isWhitespace { run = 0 }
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
    /// Zero-width marks inserted for display are not counted.
    public static func bodyLines(_ text: String, charactersPerLine: Int = Self.charactersPerLine) -> Int {
        let per = max(charactersPerLine, 8)
        if text.isEmpty { return 1 }
        let pieces = text.split(separator: "\n", omittingEmptySubsequences: false)
        var lines = 0
        for piece in pieces {
            let count = piece.reduce(into: 0) { total, character in
                if character != "\u{200B}" && character != "\u{200C}" { total += 1 }
            }
            lines += max(1, (count + per - 1) / per)
        }
        return min(max(lines, 1), bodyLineLimit)
    }

    /// Height beyond the old one-line command row: the action row under the message, plus lines after the first.
    public static func commandExtra(text: String) -> CGFloat {
        stackedActionRow + CGFloat(max(0, bodyLines(text) - 1)) * bodyLineHeight
    }
}
