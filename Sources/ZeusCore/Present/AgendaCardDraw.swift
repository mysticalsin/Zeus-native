import Foundation

/// A spoken check of the Home agenda card, and the cards drawn while Zeus answers it.
///
/// Whether that card is on Home, how many events are still coming up, and whether both rows fit.
/// Event names and the next event stay their own asks. Nothing is fetched or opened.
public enum AgendaCardAsk {
    public static let unread = "I can't read the agenda card."
    public static let sees = ["Off", "Clear", "Ready"]
    public static let lists = ["Hidden", "None", "All", "Some"]
    /// The agenda card draws at most this many events.
    public static let shown = 2

    /// True for a direct ask about the agenda card. The next event's name is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "events", "are", "coming", "up"], ["does", "the", "agenda", "card", "fit"],
             ["agenda", "card", "settings"], ["is", "the", "agenda", "list", "cut", "off"],
             ["how", "is", "the", "agenda", "card", "set"], ["are", "there", "more", "events", "than", "the", "agenda", "card"]:
            return true
        default:
            return false
        }
    }

    /// Off hides the list. A clear card has nothing coming up. A ready card fits one, both, or the first two.
    public static func line(see: String, count: String, list: String) -> String {
        guard known(see: see, count: count, list: list) else { return unread }
        switch see {
        case "Off":
            return "The agenda list is not on Home."
        case "Clear":
            return "Nothing is coming up on the agenda."
        default:
            guard let events = Int(count) else { return unread }
            let store = events == 1 ? "1 event is coming up" : "\(events) events are coming up"
            if list == "All" {
                return events == 1 ? "\(store), and the card has it." : "\(store), and the card has both."
            }
            return "\(store), and the card has the first \(shown)."
        }
    }

    public static func known(see: String, count: String, list: String) -> Bool {
        switch see {
        case "Off":
            return count == "Hidden" && list == "Hidden"
        case "Clear":
            return count == "0" && list == "None"
        case "Ready":
            guard let events = number(count), events >= 1 else { return false }
            return events > shown ? list == "Some" : list == "All"
        default:
            return false
        }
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

public struct AgendaCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A list word that does not match the count draws Can't.
    public static func plan(see: String, count: String, list: String) -> AgendaCardDraw {
        guard AgendaCardAsk.known(see: see, count: count, list: list) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Count: \(count)", "List: \(list)"])
    }

    /// The short line beside the bolt. The first beat says Coming.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Coming" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Coming"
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

    private static func make(lines: [String]) -> AgendaCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Coming"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AgendaCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
