import Foundation

/// A spoken check of the shelf drop well, and the cards drawn while Zeus answers it.
///
/// The well is quiet, or a file is over it. The shelf is empty, or it is already holding files.
/// File names stay unspoken. Nothing is added or moved.
public enum ShelfDropAsk {
    public static let unread = "I can't read the shelf drop well."
    public static let aims = ["Rest", "Hot"]
    public static let holds = ["Empty", "Holding"]

    /// True for a direct ask about the drop well. The grid counts are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "a", "file", "over", "the", "shelf"], ["is", "the", "shelf", "drop", "lit"],
             ["shelf", "drop", "settings"], ["how", "is", "the", "shelf", "drop", "set"],
             ["is", "the", "shelf", "drop", "well", "empty"], ["can", "i", "drop", "a", "file", "on", "the", "shelf"]:
            return true
        default:
            return false
        }
    }

    /// A quiet or lit well, with an empty or holding shelf, uses that sentence.
    public static func line(aim: String, hold: String) -> String {
        guard known(aim: aim, hold: hold) else { return unread }
        let well = aim == "Hot" ? "A file is over the shelf" : "The shelf drop well is quiet"
        let shelf = hold == "Holding" ? "the shelf is holding files" : "the shelf is empty"
        return "\(well), and \(shelf)."
    }

    public static func known(aim: String, hold: String) -> Bool {
        aims.contains(aim) && holds.contains(hold)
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

public struct ShelfDropDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown well draws Can't.
    public static func plan(aim: String, hold: String) -> ShelfDropDraw {
        guard ShelfDropAsk.known(aim: aim, hold: hold) else { return make(lines: ["Can't"]) }
        return make(lines: ["Aim: \(aim)", "Hold: \(hold)"])
    }

    /// The short line beside the bolt. The first beat says Drop.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Drop" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Drop"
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

    private static func make(lines: [String]) -> ShelfDropDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Drop"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ShelfDropDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
