import Foundation

/// A spoken check of the license buttons, and the cards drawn while Zeus answers it.
///
/// Activate says Checking while a check is running, and it is dim while the field is empty.
/// Deactivate is hidden until a key or a failed seat release is on the page. It can say
/// Deactivate, Try again, or Press again. The key itself stays unspoken. Nothing is activated.
public enum LicenseButtonAsk {
    public static let unread = "I can't read the license buttons."
    public static let keys = ["Check", "Ready", "Dim"]
    public static let seats = ["Hidden", "Press", "Off", "Again"]

    /// True for a direct ask about those buttons. The license title stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "license", "button", "say"], ["does", "the", "license", "button", "say", "checking"],
             ["license", "button", "settings"], ["how", "is", "the", "license", "button", "set"],
             ["does", "the", "license", "page", "say", "press", "again"], ["is", "deactivate", "on", "the", "license", "page"]:
            return true
        default:
            return false
        }
    }

    /// A button pair the page can show uses that sentence. Anything else is unread.
    public static func line(key: String, seat: String) -> String {
        guard known(key: key, seat: seat) else { return unread }
        return "\(keyLine(key)), and \(seatLine(seat))."
    }

    public static func known(key: String, seat: String) -> Bool {
        keys.contains(key) && seats.contains(seat)
    }

    private static func keyLine(_ key: String) -> String {
        switch key {
        case "Check": "The license button says Checking"
        case "Dim": "The license button says Activate, and it is dim"
        default: "The license button says Activate"
        }
    }

    private static func seatLine(_ seat: String) -> String {
        switch seat {
        case "Hidden": "Deactivate is hidden"
        case "Press": "the other button says Press again"
        case "Again": "the other button says Try again"
        default: "the other button says Deactivate"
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

public struct LicenseButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown button draws Can't. Otherwise Activate, then the two facts.
    public static func plan(key: String, seat: String) -> LicenseButtonDraw {
        guard LicenseButtonAsk.known(key: key, seat: seat) else { return make(lines: ["Can't"]) }
        return make(lines: ["Key: \(key)", "Seat: \(seat)"])
    }

    /// The short line beside the bolt. The first beat says Activate.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Activate" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Activate"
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

    private static func make(lines: [String]) -> LicenseButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Activate"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return LicenseButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
