import Foundation

/// A spoken check of today's brain list, and the cards drawn while Zeus answers it.
///
/// Whether the list is still being read, has no folder, is empty, or is showing tasks, and how many of those are for today.
/// Task names, the vault path, and how the second brain is connected stay their own asks. Nothing is scanned or connected.
public enum BrainTodayAsk {
    public static let unread = "I can't read today's brain list."
    public static let sees = ["Reading", "Missing", "Clear", "Ready"]

    /// True for a direct ask about today's brain list. The second brain setup is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "brain", "tasks", "are", "showing"], ["are", "any", "brain", "tasks", "for", "today"],
             ["brain", "today", "settings"], ["is", "the", "brain", "today", "list", "empty"],
             ["how", "is", "the", "brain", "today", "list", "set"], ["is", "todays", "brain", "list", "still", "loading"]:
            return true
        default:
            return false
        }
    }

    /// A list that is not ready hides the counts. A shown list counts how many are for today.
    public static func line(see: String, shown: String, today: String) -> String {
        guard known(see: see, shown: shown, today: today) else { return unread }
        switch see {
        case "Reading":
            return "Today's brain list is still being read."
        case "Missing":
            return "No brain folder is open, so today's tasks are hidden."
        case "Clear":
            return "Nothing is open in the brain for today."
        default:
            guard let kept = Int(shown), let fresh = Int(today) else { return unread }
            let store = kept == 1 ? "1 brain task is showing" : "\(kept) brain tasks are showing"
            return "\(store), and \(todayLine(fresh: fresh, kept: kept))."
        }
    }

    public static func known(see: String, shown: String, today: String) -> Bool {
        switch see {
        case "Reading", "Missing":
            return shown == "Hidden" && today == "Hidden"
        case "Clear":
            return shown == "0" && today == "None"
        case "Ready":
            guard let kept = number(shown), kept >= 1, let fresh = number(today), fresh <= kept else { return false }
            return true
        default:
            return false
        }
    }

    private static func todayLine(fresh: Int, kept: Int) -> String {
        if fresh == 0 { return kept == 1 ? "it is not for today" : "none are for today" }
        if fresh == kept { return kept == 1 ? "it is for today" : "all are for today" }
        return fresh == 1 ? "1 is for today" : "\(fresh) are for today"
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

public struct BrainTodayDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count that does not belong on that list draws Can't.
    public static func plan(see: String, shown: String, today: String) -> BrainTodayDraw {
        guard BrainTodayAsk.known(see: see, shown: shown, today: today) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Shown: \(shown)", "Today: \(today)"])
    }

    /// The short line beside the bolt. The first beat says Brain.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Brain" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Brain"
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

    private static func make(lines: [String]) -> BrainTodayDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Brain"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BrainTodayDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
