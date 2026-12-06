import Foundation

/// Reading order for the notch permission card that says Needs you.
///
/// The peek bar already names the agent and says Needs you, so the card under it does not repeat them.
/// The open panel has no such bar, so that card names the agent and shows the status chip.
/// Danger stays its own chip, never a word that a long project name can push off the row.
/// The one-line command keeps its start (the verb and the first flags). The full command stays the
/// accessibility label. Allow this whole chat is its own action, never a tail on the countdown sentence.
public enum NeedsYouPermissionCard {
    public static let statusLabel = "Needs you"
    public static let dangerLabel = "DANGER"
    public static let trustTitle = "Allow this whole chat"
    /// Tail truncation. Middle truncation can hide `--force` between a short verb and a short remote.
    public static let commandTruncatesTail = true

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

    private static func shown(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
