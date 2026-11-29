import Foundation

/// A spoken check of the shelf remove button, and the cards drawn while Zeus answers it.
///
/// Remove is on each loose file. It stays faded until the pointer is over that file.
/// An empty shelf, a shelf of only stacks, or an open stack hides it. Nothing is removed.
public enum BinButtonAsk {
    public static let unread = "I can't read the shelf remove button."
    public static let sees = ["Away", "Empty", "Stacks", "Ribbon", "Files"]
    public static let spots = ["Away", "Hidden", "Shown"]

    /// Pairs the shelf page can actually draw. Remove on a file needs that page, and a pointer over one.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Empty|Hidden",
        "Stacks|Hidden",
        "Ribbon|Hidden",
        "Files|Hidden",
        "Files|Shown",
    ]

    /// True for a direct ask about that button. AirDrop, a stack, and the file menu stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "shelf", "remove", "button", "say"],
             ["does", "the", "shelf", "remove", "button", "say", "remove"],
             ["shelf", "remove", "button", "settings"],
             ["how", "is", "the", "shelf", "remove", "button", "set"],
             ["is", "remove", "on", "a", "shelf", "file"],
             ["is", "the", "shelf", "remove", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the page can show uses that sentence. Anything else is unread.
    public static func line(see: String, spot: String) -> String {
        guard known(see: see, spot: spot) else { return unread }
        switch see {
        case "Away":
            return "The shelf page is not up, so Remove is hidden."
        case "Empty":
            return "The shelf is empty, so Remove is hidden."
        case "Stacks":
            return "The shelf is only stacks, so Remove is not on a file."
        case "Ribbon":
            return "A stack is open, so Remove is not on a file."
        default:
            return spot == "Shown"
                ? "The file under the pointer says Remove."
                : "Each file says Remove, and it is hidden until the pointer is over one."
        }
    }

    public static func known(see: String, spot: String) -> Bool {
        pairs.contains("\(see)|\(spot)")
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

public struct BinButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Bin, then the two facts.
    public static func plan(see: String, spot: String) -> BinButtonDraw {
        guard BinButtonAsk.known(see: see, spot: spot) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Spot: \(spot)"])
    }

    /// The short line beside the bolt. The first beat says Bin.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Bin" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Bin"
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

    private static func make(lines: [String]) -> BinButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Bin"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BinButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
