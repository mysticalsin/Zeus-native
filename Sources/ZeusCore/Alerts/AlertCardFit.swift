import Foundation

/// How an alert capsule, a notification row, and an agent status card fit their words and their buttons.
///
/// Lines break on spaces. A word longer than the column is split into column-sized pieces, so a line
/// is a whole piece of the text and not an ellipsis. The action row sits under the words. Its bottom
/// is inside the card, and the card's bottom stays inside the notch window. Accept, Deny, Open, and
/// the same buttons keep the width of their titles.
/// This type does not read a screen, a pointer, a clock, or a notification.
public enum AlertCardFit {
    public static let notchWindowHeight = 470.0
    public static let lowestBarOffset = 24.0
    public static let peekGap = 10.0
    /// A bar this tall is the tight case the card is measured against.
    public static let sizingBarHeight = 44.0

    public static let capsuleWidth = 360.0
    public static let capsulePaddingX = 14.0
    public static let capsulePaddingY = 12.0
    public static let capsulePaddingYRest = 10.0
    public static let iconSize = 30.0
    public static let iconGap = 10.0
    public static let badgeReserve = 52.0
    public static let titleLineHeight = 16.0
    public static let bodyLineHeight = 15.0
    public static let titleColumns = 26
    public static let bodyColumns = 30
    public static let maxTitleLines = 3
    public static let maxBodyLines = 8
    public static let actionGap = 8.0
    public static let actionRowHeight = 28.0
    public static let buttonRowGap = 6.0
    public static let buttonGap = 6.0
    public static let restFloor = 64.0
    public static let actionFloor = 104.0

    public static let statusPeekMinWidth = 480.0
    public static let statusHorizontalInset = 22.0
    public static let statusCardPadX = 2.0
    public static let statusAvatar = 30.0
    public static let statusAvatarGap = 10.0
    public static let summaryColumns = 46
    public static let projectColumns = 48
    public static let summaryLineHeight = 16.0
    public static let projectLineHeight = 15.0
    public static let headerHeight = 22.0
    public static let chipLineHeight = 18.0
    public static let statusPadY = 6.0
    public static let statusSectionGap = 4.0
    public static let agentCharWidth = 7.6
    public static let chipCharWidth = 6.4
    public static let chipExtra = 36.0
    public static let dismissWidth = 22.0
    public static let headerGaps = 18.0

    public static let approvalBase = 98.0
    public static let approvalOldRow = 29.0
    public static let approvalLine = 16.0
    public static let approvalButtonBlock = 50.0
    public static let approvalColumns = 36

    public static var capsuleTextWidth: Double {
        capsuleWidth - capsulePaddingX * 2 - iconSize - iconGap - badgeReserve
    }

    public static var capsuleActionWidth: Double { capsuleWidth - capsulePaddingX * 2 }

    public static var statusTextWidth: Double {
        statusPeekMinWidth - statusHorizontalInset * 2 - statusCardPadX * 2 - statusAvatar - statusAvatarGap
    }

    public static var approvalActionWidth: Double { 396 }

    /// Width reserved for a title that is drawn in full, including its horizontal padding.
    public static func buttonWidth(_ title: String) -> Double {
        Double(max(title.count, 1)) * 7.4 + 36
    }

    /// Buttons that do not fit the row start a new row. A title is never narrowed to make it fit.
    public static func buttonRows(_ titles: [String], width: Double) -> [[String]] {
        let room = max(buttonWidth("A"), width)
        var rows: [[String]] = []
        var row: [String] = []
        var used = 0.0
        for title in titles {
            let button = buttonWidth(title)
            let next = row.isEmpty ? button : used + buttonGap + button
            if !row.isEmpty, next > room {
                rows.append(row)
                row = [title]
                used = button
            } else {
                row.append(title)
                used = next
            }
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }

    /// Whole words, then column-sized pieces of a word that is longer than the column.
    public static func wrap(_ text: String, columns: Int) -> [String] {
        let width = max(1, columns)
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard !words.isEmpty else { return [] }
        var lines: [String] = []
        var line = ""
        for word in words {
            var rest = word
            while !rest.isEmpty {
                let piece: String
                if rest.count <= width {
                    piece = rest
                    rest = ""
                } else {
                    let end = rest.index(rest.startIndex, offsetBy: width)
                    piece = String(rest[..<end])
                    rest = String(rest[end...])
                }
                if line.isEmpty {
                    line = piece
                } else if line.count + 1 + piece.count <= width {
                    line += " " + piece
                } else {
                    lines.append(line)
                    line = piece
                }
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }

    /// As many whole lines as `maxLines` allows. Overflow is one "+N more" line, not a cut word.
    public static func fittedLines(_ lines: [String], maxLines: Int) -> (shown: [String], hidden: Int) {
        let cap = max(1, maxLines)
        if lines.count <= cap { return (lines, 0) }
        let keep = max(1, cap - 1)
        let hidden = lines.count - keep
        var shown = Array(lines.prefix(keep))
        if shown.count < cap {
            shown.append("+\(hidden) more")
        } else {
            shown[shown.count - 1] = "+\(lines.count) more"
        }
        return (shown, hidden)
    }

    public struct Capsule: Equatable, Sendable {
        public var titleLines: [String]
        public var bodyLines: [String]
        public var buttonRows: [[String]]
        public var height: Double
        public var actionTop: Double
        public var showsAllText: Bool
    }

    public static func capsule(title: String, body: String, actionTitles: [String], showActions: Bool) -> Capsule {
        let (titleLines, titleHidden) = fittedLines(wrap(title, columns: titleColumns), maxLines: maxTitleLines)
        let (bodyLines, bodyHidden) = fittedLines(wrap(body, columns: bodyColumns), maxLines: maxBodyLines)
        let rows = showActions ? buttonRows(actionTitles, width: capsuleActionWidth) : []
        let textHeight = Double(titleLines.count) * titleLineHeight + Double(bodyLines.count) * bodyLineHeight
        let block = max(iconSize, textHeight)
        let padY = showActions ? capsulePaddingY : capsulePaddingYRest
        var height = padY * 2 + block
        var actionTop = height
        if showActions {
            let count = max(1, rows.count)
            let buttons = Double(count) * actionRowHeight + Double(max(0, count - 1)) * buttonRowGap
            actionTop = padY + block + actionGap
            height += actionGap + buttons
        }
        let floor = showActions ? actionFloor : restFloor
        if height < floor {
            let slack = floor - height
            height = floor
            if showActions { actionTop += slack }
        }
        let shown = titleHidden == 0 && bodyHidden == 0
        return Capsule(titleLines: titleLines, bodyLines: bodyLines, buttonRows: rows,
                       height: height, actionTop: actionTop, showsAllText: shown)
    }

    public struct StatusCard: Equatable, Sendable {
        public var agentFits: Bool
        public var projectLines: [String]
        public var summaryLines: [String]
        public var height: Double
        public var actionTop: Double
        public var showsAllSummary: Bool
    }

    /// True when the agent name, the status chip, and the close button share the first line without being cut.
    public static func agentFits(_ agent: String, statusLabel: String) -> Bool {
        let name = Double(agent.count) * agentCharWidth
        let chip = Double(statusLabel.count) * chipCharWidth + chipExtra
        return name + chip + dismissWidth + headerGaps <= statusTextWidth
    }

    public static func statusCard(agent: String, project: String, summary: String, statusLabel: String,
                                  actionTitle: String?, reserveAction: Bool, barHeight: Double) -> StatusCard {
        let fits = agentFits(agent, statusLabel: statusLabel)
        let projectLines = project.isEmpty ? [] : wrap(project, columns: projectColumns)
        let hasAction = reserveAction || actionTitle != nil
        let header = headerHeight + (fits ? 0 : statusSectionGap + chipLineHeight)
        let projectBlock = projectLines.isEmpty ? 0 : statusSectionGap + Double(projectLines.count) * projectLineHeight
        let actionBlock = hasAction ? statusSectionGap + actionRowHeight : 0
        let limit = notchWindowHeight - lowestBarOffset - barHeight - peekGap
        let chrome = statusPadY * 2 + header + projectBlock + statusSectionGap + actionBlock
        let maxSummary = max(1, Int((limit - chrome) / summaryLineHeight))
        let wrapped = wrap(summary, columns: summaryColumns)
        let (summaryLines, hidden) = fittedLines(wrapped, maxLines: maxSummary)
        var y = statusPadY + header
        if !projectLines.isEmpty {
            y += statusSectionGap + Double(projectLines.count) * projectLineHeight
        }
        y += statusSectionGap + Double(max(summaryLines.count, 1)) * summaryLineHeight
        let actionTop: Double
        if hasAction {
            y += statusSectionGap
            actionTop = y
            y += actionRowHeight
        } else {
            actionTop = y
        }
        y += statusPadY
        return StatusCard(agentFits: fits, projectLines: projectLines, summaryLines: summaryLines,
                          height: y, actionTop: actionTop, showsAllSummary: hidden == 0)
    }

    public struct ApprovalCommand: Equatable, Sendable {
        public var lines: [String]
        public var extraHeight: Double
        public var showsAll: Bool
    }

    /// The command leaves the button row. `extraHeight` is what the peek adds so Deny and Accept stay inside the window.
    public static func approvalCommand(_ text: String, barHeight: Double) -> ApprovalCommand {
        let wrapped = wrap(text, columns: approvalColumns)
        let limit = notchWindowHeight - lowestBarOffset - barHeight
        let maxExtra = max(0, limit - approvalBase)
        let buttonDelta = approvalButtonBlock - approvalOldRow
        let room = max(approvalLine, maxExtra - buttonDelta)
        let maxLines = max(1, Int(room / approvalLine))
        let source = wrapped.isEmpty ? [" "] : wrapped
        let (shown, hidden) = fittedLines(source, maxLines: maxLines)
        let extra = min(maxExtra, Double(shown.count) * approvalLine + buttonDelta)
        return ApprovalCommand(lines: shown, extraHeight: max(0, extra), showsAll: hidden == 0)
    }
}
