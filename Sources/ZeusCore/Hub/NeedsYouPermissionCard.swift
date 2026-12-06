import CoreGraphics
import Foundation

/// Layout of the notch card that says Needs you.
///
/// The command is one full-width row. Deny and Approve sit on the next row, at opposite ends,
/// each `verdictMinWidth` by `verdictHitHeight`, so a long command cannot shrink them and a press
/// between them does not hit the other answer. Allow this whole chat stays in the footer.
/// `NotchView` frames each row to these sizes. The peek window is the bar plus `measure.belowBar`,
/// which is also where the Approve spark aims.
public enum NeedsYouPermissionCard {
    public static let denyTitle = "Deny"
    public static let approveTitle = "Approve"
    public static let trustTitle = "Allow this whole chat"
    public static let dangerLabel = "DANGER"
    public static let statusLabel = "Needs you"
    /// The one-line command keeps its verb. The full command stays the accessibility label.
    public static let commandTruncatesTail = true

    public static let headerHeight: CGFloat = 22
    public static let rowGap: CGFloat = 8
    public static let underBarGap: CGFloat = 10
    public static let commandRowHeight: CGFloat = 28
    public static let noticeHeight: CGFloat = 36
    public static let verdictHitHeight: CGFloat = 32
    public static let verdictMinWidth: CGFloat = 84
    public static let footerHeight: CGFloat = 28
    /// Empty room under the footer so the buttons stay inside the clickable card.
    public static let slack: CGFloat = 8
    /// Peek content inset. Approve's centre is this plus half a verdict button in from the trailing edge.
    public static let contentPadding: CGFloat = 22
    /// The plain card is at least this wide, which is what the peek uses when the notch is narrow.
    public static let plainCardWidth: CGFloat = 440
    /// A plan or question draws its own button at the bottom of its block. 150 pt of text, an 8 pt gap
    /// and a 26 pt button put that button's centre 19 pt above a 190 pt block.
    public static let detailButtonInset: CGFloat = 19

    /// Reading order of a plain permission card. The verdict row never shares a line with the command.
    public static let plainRows = ["identity", "command", "verdict", "footer"]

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

    public struct Measure: Equatable, Sendable {
        /// Height under the peek bar, including the gap under the bar and the slack under the footer.
        public var belowBar: CGFloat
        /// Centre of Approve, or Accept, measured down from the bottom of the peek bar.
        public var primaryCenterBelowBar: CGFloat
        /// Centre of that button, measured in from the card's trailing edge.
        public var primaryFromTrailing: CGFloat
    }

    /// The framed plain body (header, command, verdict, footer and the gaps). No bar gap, no slack.
    public static var plainBodyHeight: CGFloat {
        let card = measure(hasOwnActions: false, detailsHidden: false, detailHeight: 0, previewHeight: 0)
        return card.belowBar - underBarGap - slack
    }

    /// Room the open top bar adds for a plain card: the body, 12 pt of padding on each side,
    /// the 8 pt gap before the page, and 20 pt so the footer is not clipped.
    public static var topBarSlot: CGFloat { plainBodyHeight + 24 + 8 + 20 }

    /// Room the legacy panel adds: the body plus the 12 pt padding above and below the card.
    public static var legacyPanelSlot: CGFloat { plainBodyHeight + 24 }

    /// Gap between Deny and Approve on the narrowest card. Wider cards only add to it.
    public static var verdictSeparation: CGFloat {
        let content = plainCardWidth - 2 * contentPadding
        return content - 2 * verdictMinWidth
    }

    /// `compact` is the peek. Hidden details drop the project. A blank name leaves no separator slot.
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

    /// `previewHeight` is the model's change-preview block, which already includes one row gap.
    /// A hidden plan or question uses the compact notice and still draws Accept and Deny.
    /// A visible plan or question keeps its own button inside the detail block.
    public static func measure(hasOwnActions: Bool, detailsHidden: Bool, detailHeight: CGFloat, previewHeight: CGFloat) -> Measure {
        let hiddenOwn = detailsHidden && hasOwnActions
        var bands: [CGFloat] = [headerHeight]
        if hiddenOwn {
            bands.append(noticeHeight)
            bands.append(verdictHitHeight)
        } else {
            if !detailsHidden, detailHeight > 0 {
                bands.append(detailHeight)
            }
            if !hasOwnActions {
                if !detailsHidden, previewHeight > 0 {
                    bands.append(max(0, previewHeight - rowGap))
                } else {
                    bands.append(commandRowHeight)
                }
                bands.append(verdictHitHeight)
            }
        }
        bands.append(footerHeight)
        let body = bands.reduce(0, +) + CGFloat(bands.count - 1) * rowGap
        let below = underBarGap + body + slack
        let center = primaryCenter(hasOwnActions: hasOwnActions, detailsHidden: detailsHidden,
                                   detailHeight: detailHeight, previewHeight: previewHeight, hiddenOwn: hiddenOwn)
        return Measure(belowBar: below, primaryCenterBelowBar: center,
                       primaryFromTrailing: contentPadding + verdictMinWidth / 2)
    }

    private static func primaryCenter(hasOwnActions: Bool, detailsHidden: Bool, detailHeight: CGFloat,
                                     previewHeight: CGFloat, hiddenOwn: Bool) -> CGFloat {
        if hasOwnActions, !hiddenOwn {
            let detail = detailsHidden ? 0 : detailHeight
            if detail > 0 {
                return underBarGap + headerHeight + rowGap + detail - detailButtonInset
            }
            return underBarGap + headerHeight + rowGap + verdictHitHeight / 2
        }
        var cursor = underBarGap + headerHeight + rowGap
        if hiddenOwn {
            cursor += noticeHeight + rowGap
        } else {
            if !detailsHidden, detailHeight > 0 {
                cursor += detailHeight + rowGap
            }
            let commandBand = (!detailsHidden && previewHeight > 0) ? max(0, previewHeight - rowGap) : commandRowHeight
            cursor += commandBand + rowGap
        }
        return cursor + verdictHitHeight / 2
    }

    private static func shown(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
