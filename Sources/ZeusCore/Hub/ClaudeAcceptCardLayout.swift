import CoreGraphics

/// How a Claude Code approval lays out under the notch bar.
///
/// The notice or command is its own block. Deny sits on the next row. Accept (or Approve, or
/// Approve Plan) is alone on the last action row, at least as wide as the word, and that row
/// stays inside the notch window. Nothing here approves or denies.
public struct ClaudeAcceptCardLayout: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public enum Kind: String, Equatable, Sendable {
            case message, more, deny, accept, meta
        }

        public var kind: Kind
        public var text: String
        public var top: CGFloat
        public var height: CGFloat
        public var bottom: CGFloat { top + height }
    }

    public static let gap: CGFloat = 8
    public static let messageLineHeight: CGFloat = 16
    public static let messageVerticalPadding: CGFloat = 14
    public static let denyRowHeight: CGFloat = 28
    public static let acceptRowHeight: CGFloat = 36
    public static let metaRowHeight: CGFloat = 16
    public static let moreLineHeight: CGFloat = 16
    public static let planScrollHeight: CGFloat = 150
    /// Gap under the bar, the header, and the gap before the first block.
    public static let chromeBeforeMessage: CGFloat = 40
    /// What the plain peek already reserves under the bar. Growth beyond that is `peekExtension`.
    public static let reservedPlainBody: CGFloat = 98
    /// Shoulder 8 plus the peek's 14 pt inset, each side.
    public static let peekHorizontalPadding: CGFloat = 22
    public static let plainPeekWidth: CGFloat = 440
    public static let standardContentWidth: CGFloat = plainPeekWidth - 2 * peekHorizontalPadding
    public static let maximumMessageLines = 8
    /// 12 pt semibold, about this wide per character, plus the capsule's horizontal padding.
    public static let titlePointWidth: CGFloat = 7.2
    public static let titlePadding: CGFloat = 28
    /// Tallest bar this budget assumes, so Accept still fits when the notch is deep.
    public static let budgetBarHeight: CGFloat = 38

    public var rows: [Row]
    public var hiddenLineCount: Int
    public var contentWidth: CGFloat
    public var acceptTitle: String
    public var blockHeight: CGFloat
    public var belowBar: CGFloat
    public var acceptCenterFromBarBottom: CGFloat

    public var peekExtension: CGFloat { belowBar - Self.reservedPlainBody }
    public var moreText: String? { hiddenLineCount > 0 ? "+\(hiddenLineCount) more" : nil }
    public var acceptRow: Row? { rows.first { $0.kind == .accept } }
    public var messageHeight: CGFloat { rows.first { $0.kind == .message }?.height ?? 0 }

    public static func minimumWidth(for title: String) -> CGFloat {
        CGFloat(title.count) * titlePointWidth + titlePadding
    }

    /// The farthest the card may extend below the top of the screen and still leave Accept on screen.
    public static var bodyBudget: CGFloat {
        GlanceTopBar.windowHeight - TopBarPosition.maximum - budgetBarHeight
    }

    /// Command or hidden notice. `detailAbove` is a diff drawn before this block.
    public static func action(message: String, acceptTitle: String, denyTitle: String,
                              contentWidth: CGFloat = standardContentWidth, detailAbove: CGFloat = 0) -> ClaudeAcceptCardLayout {
        let width = max(contentWidth, minimumWidth(for: acceptTitle))
        let wrapped = wrap(message.isEmpty ? " " : message, columns: columns(for: width))
        var visible = Array(wrapped.prefix(maximumMessageLines))
        if visible.isEmpty { visible = [" "] }
        while visible.count > 1 && belowBar(messageLines: visible.count, showsMore: wrapped.count > visible.count, detailAbove: detailAbove) > bodyBudget {
            visible.removeLast()
        }
        let hidden = max(0, wrapped.count - visible.count)
        return make(messageLines: visible, hidden: hidden, acceptTitle: acceptTitle, denyTitle: denyTitle,
                    contentWidth: width, detailAbove: detailAbove, plan: false)
    }

    /// A question card keeps the height it already reserved. Its buttons stay inside that detail.
    public static func reservedDetail(height: CGFloat) -> ClaudeAcceptCardLayout {
        let detail = max(0, height)
        return ClaudeAcceptCardLayout(rows: [], hiddenLineCount: 0, contentWidth: standardContentWidth, acceptTitle: "",
                                      blockHeight: 0, belowBar: reservedPlainBody + detail,
                                      acceptCenterFromBarBottom: 55 + detail + gap)
    }

    /// A shown plan: the scroll, then Keep Planning, then Approve Plan alone.
    public static func planReview(contentWidth: CGFloat = standardContentWidth) -> ClaudeAcceptCardLayout {
        let title = "Approve Plan"
        let width = max(contentWidth, minimumWidth(for: title))
        return make(messageLines: [], hidden: 0, acceptTitle: title, denyTitle: "Keep Planning",
                    contentWidth: width, detailAbove: 0, plan: true)
    }

    private static func make(messageLines: [String], hidden: Int, acceptTitle: String, denyTitle: String,
                             contentWidth: CGFloat, detailAbove: CGFloat, plan: Bool) -> ClaudeAcceptCardLayout {
        var rows: [Row] = []
        var cursor: CGFloat = 0
        if plan {
            rows.append(Row(kind: .message, text: "", top: cursor, height: planScrollHeight))
            cursor += planScrollHeight + gap
            rows.append(Row(kind: .deny, text: denyTitle, top: cursor, height: denyRowHeight))
            cursor += denyRowHeight + gap
        } else {
            let messageHeight = messageVerticalPadding + messageLineHeight * CGFloat(max(messageLines.count, 1))
            rows.append(Row(kind: .message, text: messageLines.joined(separator: "\n"), top: cursor, height: messageHeight))
            cursor += messageHeight
            if hidden > 0 {
                cursor += gap
                rows.append(Row(kind: .more, text: "+\(hidden) more", top: cursor, height: moreLineHeight))
                cursor += moreLineHeight
            }
            cursor += gap
            rows.append(Row(kind: .deny, text: denyTitle, top: cursor, height: denyRowHeight))
            cursor += denyRowHeight + gap
        }
        let accept = Row(kind: .accept, text: acceptTitle, top: cursor, height: acceptRowHeight)
        rows.append(accept)
        cursor += acceptRowHeight + gap
        rows.append(Row(kind: .meta, text: "", top: cursor, height: metaRowHeight))
        cursor += metaRowHeight

        let lead = chromeBeforeMessage + detailAbove + (detailAbove > 0 ? gap : 0)
        let center = lead + accept.top + accept.height / 2
        return ClaudeAcceptCardLayout(rows: rows, hiddenLineCount: hidden, contentWidth: contentWidth,
                                      acceptTitle: acceptTitle, blockHeight: cursor, belowBar: lead + cursor,
                                      acceptCenterFromBarBottom: center)
    }

    private static func belowBar(messageLines: Int, showsMore: Bool, detailAbove: CGFloat) -> CGFloat {
        var block = messageVerticalPadding + messageLineHeight * CGFloat(messageLines)
        if showsMore { block += gap + moreLineHeight }
        block += gap + denyRowHeight + gap + acceptRowHeight + gap + metaRowHeight
        let lead = chromeBeforeMessage + detailAbove + (detailAbove > 0 ? gap : 0)
        return lead + block
    }

    private static func columns(for width: CGFloat) -> Int {
        let textWidth = max(width - 20, titlePointWidth)
        return max(16, Int(textWidth / titlePointWidth))
    }

    private static func wrap(_ message: String, columns: Int) -> [String] {
        var lines: [String] = []
        for paragraph in message.split(separator: "\n", omittingEmptySubsequences: false) {
            var rest = String(paragraph)
            if rest.isEmpty {
                lines.append("")
                continue
            }
            while rest.count > columns {
                let end = rest.index(rest.startIndex, offsetBy: columns)
                let slice = rest[..<end]
                if let space = slice.lastIndex(of: " "), space > slice.startIndex {
                    lines.append(String(slice[..<space]))
                    rest = String(rest[rest.index(after: space)...])
                } else {
                    lines.append(String(slice))
                    rest = String(rest[end...])
                }
            }
            lines.append(rest)
        }
        return lines
    }
}
