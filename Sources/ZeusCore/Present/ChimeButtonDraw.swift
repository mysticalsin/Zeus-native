import Foundation

/// A spoken check of the lock and wake chime buttons, and the cards drawn while Zeus answers it.
///
/// Each row says Play, Choose sound, and Use default. Play is dim on both rows together while the
/// chimes are off. Use default is dim while that row is still the built-in chime.
/// Nothing is played or chosen.
public enum ChimeButtonAsk {
    public static let unread = "I can't read the chime button."
    public static let faces = ["Away", "Off", "Pick", "Built", "File"]

    /// True for a direct ask about those buttons. Whether the chimes are on stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "chime", "button", "say"],
             ["does", "the", "chime", "button", "say", "play"],
             ["chime", "button", "settings"],
             ["how", "is", "the", "chime", "button", "set"],
             ["does", "the", "chime", "button", "say", "use", "default"],
             ["is", "the", "chime", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the card can show uses that sentence. Anything else is unread.
    public static func line(lock: String, wake: String) -> String {
        guard known(lock: lock, wake: wake) else { return unread }
        if lock == "Away" { return "The chime buttons are hidden." }
        let first = side("lock", lock)
        let second = side("wake", wake)
        return "\(first.prefix(1).uppercased())\(first.dropFirst()), \(second), and Choose sound can be pressed on both rows."
    }

    public static func known(lock: String, wake: String) -> Bool {
        if lock == "Away" || wake == "Away" { return lock == "Away" && wake == "Away" }
        let quiet: Set<String> = ["Off", "Pick"]
        let live: Set<String> = ["Built", "File"]
        if quiet.contains(lock) { return quiet.contains(wake) }
        if live.contains(lock) { return live.contains(wake) }
        return false
    }

    private static func side(_ name: String, _ face: String) -> String {
        switch face {
        case "Off": "on \(name), Play is dim and Use default is dim"
        case "Pick": "on \(name), Play is dim and the button says Use default"
        case "Built": "on \(name), the button says Play and Use default is dim"
        default: "on \(name), the buttons say Play and Use default"
        }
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

public struct ChimeButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Chime, then the two facts.
    public static func plan(lock: String, wake: String) -> ChimeButtonDraw {
        guard ChimeButtonAsk.known(lock: lock, wake: wake) else { return make(lines: ["Can't"]) }
        return make(lines: ["Lock: \(lock)", "Wake: \(wake)"])
    }

    /// The short line beside the bolt. The first beat says Chime.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Chime" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Chime"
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

    private static func make(lines: [String]) -> ChimeButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Chime"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ChimeButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
