import Foundation

/// A spoken check of the notch tab row, and the cards drawn while Zeus answers it.
///
/// How many tabs are switched on, and whether the row fits every one.
/// The open page and the names stay their own asks. Nothing is switched.
public enum TabRowAsk {
    public static let unread = "I can't read the tab row."
    /// The row draws at most this many tabs.
    public static let shown = 14

    /// True for a direct ask about the tab row. Which page is open is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "tabs", "are", "in", "the", "row"], ["does", "the", "tab", "row", "fit"],
             ["tab", "row", "settings"], ["how", "is", "the", "tab", "row", "set"],
             ["are", "any", "tabs", "left", "out", "of", "the", "row"], ["is", "the", "tab", "row", "full"]:
            return true
        default:
            return false
        }
    }

    /// No tabs is empty. Up to 14 fit. More than that leaves some out.
    public static func line(count: String, fit: String) -> String {
        guard known(count: count, fit: fit), let tabs = Int(count) else { return unread }
        if tabs == 0 { return "No tabs are switched on." }
        let store = tabs == 1 ? "1 tab is switched on" : "\(tabs) tabs are switched on"
        if fit == "All" {
            return tabs == 1 ? "\(store), and the row has it." : "\(store), and the row has all of them."
        }
        return "\(store), and the row fits \(shown) of them."
    }

    public static func known(count: String, fit: String) -> Bool {
        guard let tabs = number(count) else { return false }
        switch fit {
        case "None": return tabs == 0
        case "All": return (1...shown).contains(tabs)
        case "Some": return (shown + 1...99).contains(tabs)
        default: return false
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
        return number
    }

    private static func words(in text: String) -> [String] {
        var folded = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        folded = folded.replacingOccurrences(of: "how's", with: "how is")
        folded = folded.replacingOccurrences(of: "hows", with: "how is")
        folded = folded.replacingOccurrences(of: "what's", with: "what is")
        folded = folded.replacingOccurrences(of: "whats", with: "what is")
        let raw = folded.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map { String($0).replacingOccurrences(of: "'", with: "") }
        var words = raw.filter { !$0.isEmpty }
        let lead: Set<String> = ["hey", "hi", "ok", "okay", "zeus", "please", "um", "uh"]
        let tail: Set<String> = ["please", "now", "thanks"]
        while let first = words.first, lead.contains(first), words.count > 1 { words.removeFirst() }
        while let last = words.last, tail.contains(last), words.count > 1 { words.removeLast() }
        return words
    }
}

public struct TabRowDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A full row with tabs left out draws Can't.
    public static func plan(count: String, fit: String) -> TabRowDraw {
        guard TabRowAsk.known(count: count, fit: fit) else { return make(lines: ["Can't"]) }
        return make(lines: ["Count: \(count)", "Fit: \(fit)"])
    }

    /// The short line beside the bolt. The first beat says Tabs.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Tabs" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Tabs"
    }

    /// Where the bolt sits: the ring first, then the newest card.
    public func guideBolt(at elapsed: TimeInterval) -> TalkDraw.Point? {
        let shown = Set(schedule.revealed(at: elapsed))
        let marks = draw.marks.filter { shown.contains($0.at) }
        guard let beat = marks.map(\.at).max() else { return nil }
        let placed = marks.filter { $0.at == beat }.compactMap { mark -> (Int, TalkDraw.Point)? in
            guard let point = Self.anchor(of: mark) else { return nil }
            return (Self.preference(mark), point)
        }
        return placed.min { $0.0 < $1.0 }?.1
    }

    private static func make(lines: [String]) -> TabRowDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Tabs"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TabRowDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
    }

    private static func preference(_ mark: TalkDraw.Mark) -> Int {
        switch mark.shape {
        case .ring: return 0
        case .arrow: return 1
        case .ink: return 2
        case .card: return 3
        }
    }

    private static func anchor(of mark: TalkDraw.Mark) -> TalkDraw.Point? {
        switch mark.shape {
        case .ring(let center, let radius):
            guard radius.isFinite, radius > 0, center.x.isFinite, center.y.isFinite else { return nil }
            return center
        case .arrow(let from, let to):
            let point = TalkDraw.Point(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            guard point.x.isFinite, point.y.isFinite else { return nil }
            return point
        case .ink(let points):
            return points.last
        case .card(let origin, _):
            guard origin.x.isFinite, origin.y.isFinite else { return nil }
            return origin
        }
    }
}
