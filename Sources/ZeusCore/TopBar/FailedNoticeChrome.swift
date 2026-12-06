import CoreGraphics
import Foundation

/// The Claude Code failure peek: the whole reason stays in the card, and Accept stays inside the window.
///
/// The bar splits evenly around the hardware notch. A long name such as "Claude Code" used to ellipsize
/// in that half, and the reason was cut to one line. This measures both so the peek grows until the name,
/// the word Failed, and the Accept row all fit. A reason taller than the window scrolls; Accept does not.
public enum FailedNoticeChrome {
    public static let acceptTitle = "Accept"
    public static let fallback = "The agent stopped with an error"

    /// 12 pt semibold, wide enough that "Claude Code" is not ellipsized.
    public static let nameGlyph: CGFloat = 8
    /// 11 pt body, wider than an em at that size so a measured line is not ellipsized on screen.
    public static let reasonGlyph: CGFloat = 10
    public static let reasonLineHeight: CGFloat = 16
    public static let boltBlock: CGFloat = 18
    /// Stop control (28 pt) plus the gap before the status word.
    public static let stopReserve: CGFloat = 35
    public static let clusterGap: CGFloat = 7
    /// Peek shoulder (8) plus the content pad (14), each side.
    public static let horizontalInset: CGFloat = 22
    public static let sideSlack: CGFloat = 8
    public static let headerHeight: CGFloat = 30
    public static let acceptRowHeight: CGFloat = 28
    public static let sectionGap: CGFloat = 8
    public static let cardPadding: CGFloat = 4

    public struct Layout: Equatable, Sendable {
        public var notice: String
        public var lines: [String]
        public var scrolls: Bool
        public var reasonHeight: CGFloat
        public var cardHeight: CGFloat
        public var peekWidth: CGFloat
        public var agentWidth: CGFloat
        public var statusWidth: CGFloat
        public var notchGap: CGFloat
        public var barHeight: CGFloat

        /// Width of one side of the bar once the peek is `peekWidth`.
        public var sideBudget: CGFloat {
            FailedNoticeChrome.sideBudget(peekWidth: peekWidth, notchGap: notchGap)
        }

        public var agentFits: Bool { sideBudget + 0.5 >= agentWidth }
        public var statusFits: Bool { sideBudget + 0.5 >= statusWidth }

        /// Distance from the top of the screen to the middle of Accept, at the lowest bar position.
        public func acceptFromScreenTop(topOffset: CGFloat = CGFloat(TopBarPosition.maximum)) -> CGFloat {
            topOffset + barHeight + 10 + cardHeight - acceptRowHeight / 2
        }

        /// Accept's row is inside the 470 pt window, so the button is drawn and can take the mouse.
        public func acceptFits(windowHeight: CGFloat = GlanceTopBar.windowHeight,
                               topOffset: CGFloat = CGFloat(TopBarPosition.maximum)) -> Bool {
            let bottom = topOffset + barHeight + 10 + cardHeight
            return bottom <= windowHeight + 0.5 && acceptFromScreenTop(topOffset: topOffset) < windowHeight
        }
    }

    /// Newlines become spaces. A blank detail keeps the fallback. Nothing is ellipsized.
    public static func shownReason(_ reason: String) -> String {
        let flat = reason.split(whereSeparator: \.isNewline).joined(separator: " ")
        let trimmed = AgentHealthBox.trimmedDetail(flat)
        return trimmed.isEmpty ? fallback : trimmed
    }

    /// Every character of `text` is in `lines`, in order. `lines.joined() == text`.
    public static func wrap(_ text: String, columns: Int) -> [String] {
        let width = max(columns, 1)
        if text.isEmpty { return [""] }
        var lines: [String] = []
        var rest = text[...]
        while !rest.isEmpty {
            if rest.count <= width {
                lines.append(String(rest))
                break
            }
            let end = rest.index(rest.startIndex, offsetBy: width)
            let head = rest[..<end]
            if let space = head.lastIndex(of: " "), space > head.startIndex {
                let cut = rest.index(after: space)
                lines.append(String(rest[..<cut]))
                rest = rest[cut...]
            } else {
                lines.append(String(head))
                rest = rest[end...]
            }
        }
        return lines
    }

    /// The equal half beside the notch. This is what clipped "Claude Code" when the half was too narrow.
    public static func sideBudget(peekWidth: CGFloat, notchGap: CGFloat) -> CGFloat {
        let bar = peekWidth - 2 * horizontalInset
        return (bar - 2 * clusterGap - notchGap) / 2
    }

    public static func layout(reason: String, agent: String, status: String, notchGap: CGFloat,
                              barHeight: CGFloat, windowHeight: CGFloat = GlanceTopBar.windowHeight,
                              topOffset: CGFloat = CGFloat(TopBarPosition.maximum)) -> Layout {
        let notice = shownReason(reason)
        let agentWidth = boltBlock + CGFloat(agent.count) * nameGlyph
        let statusWidth = stopReserve + CGFloat(status.count) * nameGlyph
        let half = max(agentWidth, statusWidth) + sideSlack
        let peekWidth = 2 * half + 2 * clusterGap + notchGap + 2 * horizontalInset
        let textWidth = max(peekWidth - 2 * horizontalInset - cardPadding, reasonGlyph)
        let columns = max(8, Int((textWidth / reasonGlyph).rounded(.down)))
        let lines = wrap(notice, columns: columns)
        let chrome = headerHeight + sectionGap + sectionGap + acceptRowHeight
        let room = windowHeight - topOffset - barHeight - 10 - chrome
        let full = CGFloat(lines.count) * reasonLineHeight
        let scrolls = full > room
        let reasonHeight = scrolls ? max(reasonLineHeight, room) : full
        let cardHeight = chrome + reasonHeight
        return Layout(notice: notice, lines: lines, scrolls: scrolls, reasonHeight: reasonHeight,
                      cardHeight: cardHeight, peekWidth: peekWidth, agentWidth: agentWidth,
                      statusWidth: statusWidth, notchGap: notchGap, barHeight: barHeight)
    }
}
