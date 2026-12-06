import CoreGraphics
import Foundation

/// Reading order and hit size for the notch card that says Needs you.
///
/// The peek bar already names the agent and says Needs you, so the card under it does not repeat them.
/// The open panel has no such bar, so that card names the agent and shows the status chip.
/// Danger stays its own chip. A blank project or tool leaves no stray separator.
/// The one-line command keeps its start. The full command stays the accessibility label.
/// Deny and Approve sit on the next row, each tall and wide enough to use. Allow this whole chat
/// is its own control, never a tail on the countdown. A change preview already fills the command slot.
/// The hub's allow control keeps the name Allow once. This type does not read a screen, a pointer,
/// a clock, or a stored setting.
public enum NeedsYouPermissionCard {
    public static let needsYouTitle = "Needs you"
    public static let statusLabel = "Needs you"
    public static let dangerLabel = "DANGER"
    public static let denyTitle = "Deny"
    public static let approveTitle = "Approve"
    public static let trustTitle = "Allow this whole chat"
    /// Tail truncation. Middle truncation can hide the verb between a short path and a short flag.
    public static let commandTruncatesTail = true

    public static let compactHeaderHeight: CGFloat = 22
    public static let stackSpacing: CGFloat = 8
    public static let peekGap: CGFloat = 10
    /// One monospaced line, pinned so a long command cannot grow into the action row.
    public static let commandTextHeight: CGFloat = 16
    public static let commandVerticalPadding: CGFloat = 7
    public static let commandBlockHeight: CGFloat = commandTextHeight + commandVerticalPadding * 2
    public static let actionHeight: CGFloat = 28
    public static let actionMinWidth: CGFloat = 76
    /// The previous footer was a short line. The trust control now uses `actionHeight`.
    public static let footerLineHeight: CGFloat = 12
    public static let footerGrowth: CGFloat = actionHeight - footerLineHeight
    /// The command block plus the gap before the action row.
    public static let commandRowAddition: CGFloat = commandBlockHeight + stackSpacing

    /// The peek used to reserve this much under the bar.
    public static let legacyPeekReserve: CGFloat = 98
    /// Centre of that shared button row below the peek bar.
    public static let legacyApproveCenterBelowBar: CGFloat = 55
    public static let legacyPanelReserve: CGFloat = 126
    public static let legacyPlainPanelReserve: CGFloat = 110

    public struct Part: Equatable, Sendable, Identifiable {
        public enum Role: String, Hashable, Sendable {
            case agent, project, tool
        }

        public var role: Role
        public var text: String
        public var id: Role { role }
    }

    public struct Identity: Equatable, Sendable {
        public var line: [Part]
        public var danger: Bool
        /// Nil on the peek, where the bar already says Needs you.
        public var status: String?
        public var namesAgent: Bool { line.contains { $0.role == .agent } }
    }

    public struct Footer: Equatable, Sendable {
        public var countdown: String?
        /// Nil hides the action. It is never concatenated onto `countdown`.
        public var trustTitle: String?
    }

    /// `compact` is the peek. Hidden details drop the project and keep who is asking and which tool.
    public static func identity(compact: Bool, agent: String, project: String, tool: String, danger: Bool, detailsHidden: Bool) -> Identity {
        var line: [Part] = []
        if !compact, let name = shown(agent) {
            line.append(Part(role: .agent, text: name))
        }
        if !detailsHidden, let name = shown(project) {
            line.append(Part(role: .project, text: name))
        }
        if let name = shown(tool) {
            line.append(Part(role: .tool, text: name.uppercased(with: Locale(identifier: "en_US_POSIX"))))
        }
        return Identity(line: line, danger: danger, status: compact ? nil : statusLabel)
    }

    /// A missing deadline hides the countdown. An empty note does not leave a trailing comma.
    /// Negative time reads as zero. The trust title is only present when the card offers it.
    public static func footer(secondsLeft: Int?, timeoutNote: String, offersTrust: Bool) -> Footer {
        let countdown: String?
        if let secondsLeft {
            let left = max(0, secondsLeft)
            let note = timeoutNote.trimmingCharacters(in: .whitespacesAndNewlines)
            countdown = note.isEmpty ? "\(left) s left" : "\(left) s left, \(note)"
        } else {
            countdown = nil
        }
        return Footer(countdown: countdown, trustTitle: offersTrust ? trustTitle : nil)
    }

    /// Room under the peek bar. The plain card adds the command row so the actions stay on screen.
    public static func peekReserve(commandOnItsOwnRow: Bool) -> CGFloat {
        legacyPeekReserve + footerGrowth + (commandOnItsOwnRow ? commandRowAddition : 0)
    }

    /// Extra height of the open top-bar panel while an approval is showing, before the detail or preview.
    public static func panelReserve(commandOnItsOwnRow: Bool) -> CGFloat {
        legacyPanelReserve + footerGrowth + (commandOnItsOwnRow ? commandRowAddition : 0)
    }

    /// Extra height of the session panel (no top bar) while an approval is showing.
    public static func plainPanelReserve(commandOnItsOwnRow: Bool) -> CGFloat {
        legacyPlainPanelReserve + footerGrowth + (commandOnItsOwnRow ? commandRowAddition : 0)
    }

    /// The outer card draws the command, or the hidden-details line, above Deny and Approve.
    /// A plan or question draws its own actions. A visible change preview already has that slot.
    public static func commandOnItsOwnRow(hasOwnActions: Bool, isChangePreview: Bool) -> Bool {
        !hasOwnActions && !isChangePreview
    }

    /// Centre of the filled verdict button below the peek bar.
    /// Detail and preview keep the previous offset and add their own push. The plain command row moves the button down.
    public static func approveCenterBelowBar(commandOnItsOwnRow: Bool, detailPush: CGFloat) -> CGFloat {
        legacyApproveCenterBelowBar + detailPush + (commandOnItsOwnRow ? commandRowAddition : 0)
    }

    private static func shown(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
