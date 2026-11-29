import Foundation

/// A spoken check of the license card buttons, and the cards drawn while Zeus answers it.
///
/// Off that card, both are hidden. On it, one says Activate a license, and it can be dim.
/// The other says Use another license or Try again, and it can be dim. The key stays unspoken.
/// Nothing is activated.
public enum SeatButtonAsk {
    public static let unread = "I can't read the license card button."
    public static let seats = ["Away", "Hidden", "Use", "Soft", "Again", "Wait"]
    public static let keys = ["Away", "Hidden", "Ready", "Dim"]

    /// True for a direct ask about that card. The other license page stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "license", "card", "button", "say"],
             ["does", "the", "license", "card", "say", "use", "another", "license"],
             ["license", "card", "button", "settings"],
             ["how", "is", "the", "license", "card", "button", "set"],
             ["does", "the", "license", "card", "say", "activate", "a", "license"],
             ["is", "use", "another", "license", "dim"]:
            return true
        default:
            return false
        }
    }

    /// A button pair the card can show uses that sentence. Anything else is unread.
    public static func line(seat: String, key: String) -> String {
        guard known(seat: seat, key: key) else { return unread }
        if seat == "Away" { return "The license card is not up, so Activate a license and Use another license are hidden." }
        return "\(seatLine(seat)), and \(keyLine(key))."
    }

    public static func known(seat: String, key: String) -> Bool {
        guard seats.contains(seat), keys.contains(key) else { return false }
        switch (seat, key) {
        case ("Away", "Away"):
            return true
        case ("Hidden", "Ready"), ("Hidden", "Dim"):
            return true
        case ("Use", "Hidden"), ("Soft", "Hidden"):
            return true
        case ("Again", "Hidden"), ("Again", "Ready"), ("Again", "Dim"):
            return true
        case ("Wait", "Hidden"), ("Wait", "Dim"):
            return true
        default:
            return false
        }
    }

    private static func seatLine(_ seat: String) -> String {
        switch seat {
        case "Use": "The button says Use another license"
        case "Soft": "The button says Use another license, and it is dim"
        case "Again": "The button says Try again"
        case "Wait": "The button says Try again, and it is dim"
        default: "Use another license is hidden"
        }
    }

    private static func keyLine(_ key: String) -> String {
        switch key {
        case "Ready": "the other says Activate a license"
        case "Dim": "Activate a license is dim"
        default: "Activate a license is hidden"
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

public struct SeatButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Seat, then the two facts.
    public static func plan(seat: String, key: String) -> SeatButtonDraw {
        guard SeatButtonAsk.known(seat: seat, key: key) else { return make(lines: ["Can't"]) }
        return make(lines: ["Seat: \(seat)", "Key: \(key)"])
    }

    /// The short line beside the bolt. The first beat says Seat.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Seat" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Seat"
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

    private static func make(lines: [String]) -> SeatButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Seat"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return SeatButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
