import Foundation

/// A spoken check of learned shortcuts, and the cards drawn while Zeus answers it.
///
/// How many are saved, and whether one was saved today.
/// The phrases and the steps stay off the card. Nothing is learned, undone, or run.
public enum LearnedBoardAsk {
    public static let unread = "I can't read the learned shortcuts."
    public static let todays = ["None", "Today"]

    /// True for a direct ask about learned shortcuts. A routine list is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "learned", "shortcuts", "are", "saved"], ["are", "any", "learned", "shortcuts", "saved"],
             ["learned", "shortcut", "settings"], ["was", "a", "shortcut", "learned", "today"],
             ["how", "are", "learned", "shortcuts", "set"], ["did", "you", "learn", "a", "shortcut", "today"]:
            return true
        default:
            return false
        }
    }

    /// A count from 0 to 999, and Today only when at least one is saved.
    public static func line(saved: String, today: String) -> String {
        guard known(saved: saved, today: today), let count = Int(saved) else { return unread }
        if count == 0 { return "No learned shortcuts are saved." }
        let kept = count == 1 ? "1 learned shortcut is saved" : "\(count) learned shortcuts are saved"
        let when = today == "Today" ? "at least one was saved today" : "none were saved today"
        return "\(kept), and \(when)."
    }

    public static func known(saved: String, today: String) -> Bool {
        guard let count = Int(saved), (0...999).contains(count), String(count) == saved, todays.contains(today) else { return false }
        return today == "None" || count >= 1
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

public struct LearnedBoardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count outside 0 to 999, or today with none saved, draws Can't.
    public static func plan(saved: String, today: String) -> LearnedBoardDraw {
        guard LearnedBoardAsk.known(saved: saved, today: today) else { return make(lines: ["Can't"]) }
        return make(lines: ["Saved: \(saved)", "Today: \(today)"])
    }

    /// The short line beside the bolt. The first beat says Learned.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Learned" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Learned"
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

    private static func make(lines: [String]) -> LearnedBoardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Learned"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return LearnedBoardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
