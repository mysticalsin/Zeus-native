import Foundation

/// A spoken check of Memory review, and the cards drawn while Zeus answers it.
///
/// How many pages need review, which blocks export, and how many are shared.
/// An unreadable folder hides both. Page titles and review reasons stay unspoken.
/// Nothing is reviewed, exported, or promoted.
public enum MemoryReviewAsk {
    public static let unread = "I can't read the memory review."
    public static let files = ["Clear", "Unread"]

    /// True for a direct ask about review. The saved count and the banners are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "memory", "pages", "need", "review"], ["how", "many", "memory", "pages", "are", "shared"],
             ["memory", "review", "settings"], ["how", "is", "the", "memory", "review", "set"],
             ["can", "a", "memory", "page", "that", "needs", "review", "be", "exported"], ["are", "any", "memory", "pages", "shared"]:
            return true
        default:
            return false
        }
    }

    /// A readable folder uses that sentence. Anything else is unread.
    public static func line(file: String, wait: String, share: String) -> String {
        guard known(file: file, wait: wait, share: share) else { return unread }
        if file == "Unread" { return "The memory pages could not be read, so review is hidden." }
        guard let waiting = Int(wait), let shared = Int(share) else { return unread }
        return "\(waitLine(waiting)), and \(shareLine(shared))."
    }

    public static func known(file: String, wait: String, share: String) -> Bool {
        guard files.contains(file) else { return false }
        if file == "Unread" { return wait == "Hidden" && share == "Hidden" }
        return number(wait) != nil && number(share) != nil
    }

    private static func waitLine(_ waiting: Int) -> String {
        switch waiting {
        case 0: "No memory pages need review"
        case 1: "1 memory page needs review, so it cannot be exported"
        default: "\(waiting) memory pages need review, so they cannot be exported"
        }
    }

    private static func shareLine(_ shared: Int) -> String {
        switch shared {
        case 0: "none are shared"
        case 1: "1 is shared"
        default: "\(shared) are shared"
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...999).contains(number), String(number) == value else { return nil }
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

public struct MemoryReviewDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count on an unreadable folder draws Can't. Otherwise Review, then the three facts.
    public static func plan(file: String, wait: String, share: String) -> MemoryReviewDraw {
        guard MemoryReviewAsk.known(file: file, wait: wait, share: share) else { return make(lines: ["Can't"]) }
        return make(lines: ["File: \(file)", "Wait: \(wait)", "Share: \(share)"])
    }

    /// The short line beside the bolt. The first beat says Review.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Review" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Review"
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

    private static func make(lines: [String]) -> MemoryReviewDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Review"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return MemoryReviewDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
