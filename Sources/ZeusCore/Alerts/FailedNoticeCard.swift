import Foundation

/// The Claude Code Failed card (and the same Quiet card) as it fits in the notch window.
///
/// The reason is wrapped into whole lines. A word longer than the column is split into pieces that
/// join back into that word, so nothing is replaced by an ellipsis or a "+N more" line. Open keeps
/// the width of its title on a row under the words. When the words are taller than the window, the
/// card scrolls and the words stay in the card. The header and Open stay inside the window.
/// This type does not read a screen, a pointer, a clock, or a notification.
public enum FailedNoticeCard {
    /// Same height as `GlanceTopBar.windowHeight`.
    public static let windowHeight = 470.0
    /// Same offset as `TopBarPositionBox.maximum`.
    public static let lowestBarOffset = 24.0
    public static let peekGap = 10.0
    /// Hardware notch bar. The tight case is taller; both stay inside the window.
    public static let sizingBarHeight = 32.0
    public static let tightBarHeight = 44.0

    public static let peekMinWidth = 480.0
    public static let cardPadX = 2.0
    public static let avatar = 30.0
    public static let rowGap = 10.0
    public static let dismissWidth = 22.0
    public static let headerHeight = 22.0
    public static let chipHeight = 18.0
    public static let lineHeight = 16.0
    public static let projectLineHeight = 15.0
    public static let sectionGap = 4.0
    public static let verticalPad = 4.0
    public static let actionHeight = 28.0
    public static let headerGap = 8.0

    /// One em of the 11 pt face, so a line of wide letters still fits the column.
    public static let bodyCharWidth = 11.0
    public static let agentCharWidth = 11.0
    public static let chipCharWidth = 7.0
    public static let chipExtra = 40.0
    public static let buttonCharWidth = 8.0
    public static let buttonExtra = 40.0

    public static var textWidth: Double {
        peekMinWidth - cardPadX * 2 - avatar - rowGap - rowGap - dismissWidth
    }

    public static var columns: Int { max(1, Int(textWidth / bodyCharWidth)) }

    public static func budget(barHeight: Double) -> Double {
        windowHeight - lowestBarOffset - barHeight - peekGap
    }

    public static func buttonWidth(_ title: String) -> Double {
        Double(max(title.count, 1)) * buttonCharWidth + buttonExtra
    }

    public static func words(in text: String) -> [String] {
        text.split { $0.isWhitespace }.map(String.init)
    }

    /// Whole words, then column-sized pieces of a word that is longer than the column.
    public static func wrap(_ text: String, columns: Int) -> [String] {
        let width = max(1, columns)
        let tokens = words(in: text)
        if tokens.isEmpty { return [] }
        var lines: [String] = []
        var line = ""
        func push() {
            if !line.isEmpty {
                lines.append(line)
                line = ""
            }
        }
        for word in tokens {
            if word.count <= width {
                if line.isEmpty {
                    line = word
                } else if line.count + 1 + word.count <= width {
                    line += " " + word
                } else {
                    push()
                    line = word
                }
                continue
            }
            push()
            var rest = word
            while rest.count > width {
                let end = rest.index(rest.startIndex, offsetBy: width)
                lines.append(String(rest[..<end]))
                rest = String(rest[end...])
            }
            line = rest
        }
        push()
        return lines
    }

    /// True when `lines` contain every word of `text`, in order, and no line is an ellipsis or a "+N more" stand-in.
    public static func showsEveryWord(_ text: String, lines: [String]) -> Bool {
        let expected = words(in: text)
        if expected.isEmpty { return lines.isEmpty }
        var index = 0
        var pending = ""
        for line in lines {
            if line.isEmpty || line.contains("\u{2026}") { return false }
            if line.range(of: #"^\+\d+ more$"#, options: .regularExpression) != nil { return false }
            if Double(line.count) * bodyCharWidth > textWidth { return false }
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            if parts.isEmpty { return false }
            for part in parts {
                if index >= expected.count { return false }
                let target = expected[index]
                if pending.isEmpty {
                    if part == target {
                        index += 1
                    } else if target.hasPrefix(part), part.count == columns {
                        pending = part
                    } else {
                        return false
                    }
                } else if target.hasPrefix(pending + part) {
                    pending += part
                    if pending == target {
                        pending = ""
                        index += 1
                    } else if part.count != columns {
                        return false
                    }
                } else {
                    return false
                }
            }
        }
        return pending.isEmpty && index == expected.count
    }

    public struct Plan: Equatable, Sendable {
        public var agent: String
        public var status: String
        public var agentLines: [String]
        public var statusOnHeader: Bool
        public var project: String
        public var projectLines: [String]
        public var reason: String
        public var reasonLines: [String]
        public var actionTitle: String?
        public var height: Double
        public var headerHeight: Double
        public var contentTop: Double
        public var contentHeight: Double
        public var viewport: Double
        public var scrolls: Bool
        public var actionTop: Double
        public var showsEveryWord: Bool
        public var actionFits: Bool

        public var spoken: String {
            var parts = [agent, status]
            if !project.isEmpty { parts.append(project) }
            if !reason.isEmpty { parts.append(reason) }
            if let actionTitle { parts.append(actionTitle) }
            return parts.joined(separator: ". ")
        }
    }

    public static func contentHeight(projectLines: Int, reasonLines: Int) -> Double {
        var height = 0.0
        if projectLines > 0 { height += Double(projectLines) * projectLineHeight }
        if reasonLines > 0 { height += Double(reasonLines) * lineHeight }
        if projectLines > 0, reasonLines > 0 { height += sectionGap }
        return height
    }

    /// How much of the word block is on screen. The rest stays in the card and scrolls.
    static func viewport(projectLines: Int, reasonLines: Int, room: Double) -> (height: Double, scrolls: Bool) {
        let full = contentHeight(projectLines: projectLines, reasonLines: reasonLines)
        if full <= room { return (full, false) }
        var best = 0.0
        func consider(_ next: Double) {
            if next <= room { best = next }
        }
        if projectLines > 0 {
            for count in 1...projectLines {
                consider(Double(count) * projectLineHeight)
            }
        }
        if reasonLines > 0 {
            let base = Double(projectLines) * projectLineHeight + (projectLines > 0 ? sectionGap : 0)
            for count in 1...reasonLines {
                consider(base + Double(count) * lineHeight)
            }
        }
        if best <= 0 { best = min(room, full) }
        return (best, true)
    }

    public static func plan(agent: String, project: String, reason: String, status: String,
                            actionTitle: String?, barHeight: Double) -> Plan {
        let nameWidth = Double(agent.count) * agentCharWidth
        let chipWidth = Double(max(status.count, 1)) * chipCharWidth + chipExtra
        let shares = !agent.isEmpty && nameWidth + headerGap + chipWidth <= textWidth
        let agentLines = shares ? [agent] : wrap(agent, columns: columns)
        let header: Double
        if shares {
            header = headerHeight
        } else {
            let nameBlock = Double(max(agentLines.count, 1)) * lineHeight
            header = nameBlock + sectionGap + chipHeight
        }
        let projectLines = project.isEmpty ? [] : wrap(project, columns: columns)
        let reasonLines = reason.isEmpty ? [] : wrap(reason, columns: columns)
        let wordsFit = showsEveryWord(project, lines: projectLines) && showsEveryWord(reason, lines: reasonLines)
        let full = contentHeight(projectLines: projectLines.count, reasonLines: reasonLines.count)
        let hasAction = actionTitle.map { !$0.isEmpty } ?? false
        let actionBlock = hasAction ? sectionGap + actionHeight : 0
        let contentGap = full > 0 ? sectionGap : 0
        let fixed = verticalPad + header + contentGap + actionBlock + verticalPad
        let room = max(0, budget(barHeight: barHeight) - fixed)
        let fitted = viewport(projectLines: projectLines.count, reasonLines: reasonLines.count, room: room)
        var y = verticalPad + header
        let contentTop = y + (full > 0 ? sectionGap : 0)
        y = contentTop + fitted.height
        let actionTop: Double
        if hasAction {
            y += sectionGap
            actionTop = y
            y += actionHeight
        } else {
            actionTop = y
        }
        y += verticalPad
        let title = hasAction ? actionTitle : nil
        let fits = title.map { buttonWidth($0) <= textWidth } ?? true
        return Plan(agent: agent, status: status, agentLines: agentLines, statusOnHeader: shares,
                    project: project, projectLines: projectLines, reason: reason, reasonLines: reasonLines,
                    actionTitle: title, height: y, headerHeight: header, contentTop: contentTop,
                    contentHeight: full, viewport: fitted.height, scrolls: fitted.scrolls, actionTop: actionTop,
                    showsEveryWord: wordsFit, actionFits: fits)
    }
}
