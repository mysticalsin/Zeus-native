import Foundation

/// A spoken check of the Home battery card, and the cards drawn while Zeus answers it.
///
/// The card is off Home, on a Mac with no battery, or ready. A ready card says Charging,
/// Plugged in, or On battery, and the percent. A percent at 20 or below is marked low unless it is charging.
/// Nothing is changed.
public enum BatteryCardAsk {
    public static let unread = "I can't read the battery card."
    public static let sees = ["Off", "None", "Ready"]
    public static let words = ["Hidden", "None", "Charging", "Plugged", "Battery"]
    /// The card marks a percent at or below this, unless it is charging.
    public static let low = 20

    /// True for a direct ask about the battery card. The Mac's battery is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "battery", "card", "on", "home"], ["what", "does", "the", "battery", "card", "say"],
             ["battery", "card", "settings"], ["how", "is", "the", "battery", "card", "set"],
             ["is", "the", "battery", "number", "marked", "low"], ["is", "the", "home", "battery", "card", "missing", "a", "battery"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the card. None has no battery. A ready card names the caption and the percent.
    public static func line(see: String, word: String, level: String) -> String {
        guard known(see: see, word: word, level: level) else { return unread }
        switch see {
        case "Off":
            return "The battery card is not on Home."
        case "None":
            return "The battery card is on Home, and this Mac has no battery."
        default:
            guard let percent = Int(level) else { return unread }
            let charge = percent == 1 ? "1 percent" : "\(percent) percent"
            let marked = word != "Charging" && percent <= low ? ", and the number is marked low" : ""
            return "The battery card says \(caption(word)), at \(charge)\(marked)."
        }
    }

    public static func known(see: String, word: String, level: String) -> Bool {
        switch see {
        case "Off":
            return word == "Hidden" && level == "Hidden"
        case "None":
            return word == "None" && level == "Hidden"
        case "Ready":
            return (word == "Charging" || word == "Plugged" || word == "Battery") && number(level) != nil
        default:
            return false
        }
    }

    private static func caption(_ word: String) -> String {
        switch word {
        case "Charging": "Charging"
        case "Plugged": "Plugged in"
        default: "On battery"
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...100).contains(number), String(number) == value else { return nil }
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

public struct BatteryCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A percent while the card is off draws Can't.
    public static func plan(see: String, word: String, level: String) -> BatteryCardDraw {
        guard BatteryCardAsk.known(see: see, word: word, level: level) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Word: \(word)", "Level: \(level)"])
    }

    /// The short line beside the bolt. The first beat says Cell.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Cell" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Cell"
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

    private static func make(lines: [String]) -> BatteryCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Cell"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BatteryCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
