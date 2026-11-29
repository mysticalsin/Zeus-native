import Foundation

/// A spoken check of routine history, and the cards drawn while Zeus answers it.
///
/// How many runs are kept, and how many of the ones on screen failed.
/// Names, prompts, and what they wrote stay off the card. Nothing is run.
public enum RoutineHistoryAsk {
    public static let unread = "I can't read the routine history."
    public static let lists = ["All", "Some"]
    /// The History section draws at most this many runs.
    public static let shownLimit = 15

    /// True for a direct ask about history. The saved list is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "routines", "have", "run"], ["how", "many", "routine", "runs", "failed"],
             ["routine", "history", "settings"], ["have", "any", "routines", "run"],
             ["how", "is", "the", "routine", "history", "set"], ["did", "a", "routine", "run", "fail"]:
            return true
        default:
            return false
        }
    }

    /// A count up to 15 shows every run. A higher count, up to 999, shows the first 15, and failures are among those.
    public static func line(kept: String, list: String, fail: String) -> String {
        guard known(kept: kept, list: list, fail: fail), let runs = Int(kept), let failed = Int(fail) else { return unread }
        if runs == 0 { return "Nothing has run yet." }
        let store = runs == 1 ? "1 routine has run" : "\(runs) routines have run"
        if list == "All" { return "\(store), and \(failLine(failed, of: runs, limited: false))." }
        return "\(store), the list shows \(shownLimit), and \(failLine(failed, of: shownLimit, limited: true))."
    }

    public static func known(kept: String, list: String, fail: String) -> Bool {
        guard lists.contains(list), let runs = number(kept), let failed = number(fail) else { return false }
        let visible = min(runs, shownLimit)
        guard failed <= visible else { return false }
        if runs == 0 { return list == "All" && failed == 0 }
        return runs > shownLimit ? list == "Some" : list == "All"
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...999).contains(number), String(number) == value else { return nil }
        return number
    }

    private static func failLine(_ failed: Int, of total: Int, limited: Bool) -> String {
        if limited {
            if failed == 0 { return "none of those failed" }
            if failed == total { return "all of those failed" }
            if failed == 1 { return "1 of those failed" }
            return "\(failed) of those failed"
        }
        if failed == 0 { return total == 1 ? "it did not fail" : "none failed" }
        if failed == total { return total == 1 ? "it failed" : "all failed" }
        if failed == 1 { return "1 failed" }
        return "\(failed) failed"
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

public struct RoutineHistoryDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count above 999, a failure above the visible rows, or a list word that does not match, draws Can't.
    public static func plan(kept: String, list: String, fail: String) -> RoutineHistoryDraw {
        guard RoutineHistoryAsk.known(kept: kept, list: list, fail: fail) else { return make(lines: ["Can't"]) }
        return make(lines: ["Kept: \(kept)", "List: \(list)", "Fail: \(fail)"])
    }

    /// The short line beside the bolt. The first beat says History.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "History" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "History"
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

    private static func make(lines: [String]) -> RoutineHistoryDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "History"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return RoutineHistoryDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
