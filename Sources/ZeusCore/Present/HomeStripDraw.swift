import Foundation

/// A spoken check of the Home strip buttons, and the cards drawn while Zeus answers it.
///
/// Off Home, or with nothing to say, the buttons are hidden. Customizing Home hides them too.
/// A timed session puts Add 15 minutes beside End keep-awake. An open-ended one has only End.
/// A battery chip can sit beside them. The percent and the ended reason stay unspoken.
/// Nothing is added or ended.
public enum HomeStripAsk {
    public static let unread = "I can't read the Home strip buttons."
    public static let cups = ["Away", "Edit", "Quiet", "Ended", "Open", "Timed"]
    public static let cells = ["Hidden", "Low", "Charge", "Plain"]

    /// True for a direct ask about those buttons. The battery card and the session stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "home", "strip", "button", "say"], ["is", "add", "15", "minutes", "on", "the", "home", "strip"],
             ["home", "strip", "button", "settings"], ["how", "is", "the", "home", "strip", "button", "set"],
             ["is", "end", "keep", "awake", "on", "the", "home", "strip"], ["is", "a", "battery", "chip", "on", "the", "home", "strip"]:
            return true
        default:
            return false
        }
    }

    /// A strip the Home page can draw uses that sentence. Anything else is unread.
    public static func line(cup: String, cell: String) -> String {
        guard known(cup: cup, cell: cell) else { return unread }
        switch cup {
        case "Away":
            return "The Home strip is not up, so Add 15 minutes and End keep-awake are hidden."
        case "Edit":
            return "Home is being customized, so Add 15 minutes and End keep-awake are hidden."
        case "Quiet":
            return "The Home strip has \(cellLine(cell)), and the keep-awake buttons are hidden."
        case "Ended":
            return cell == "Hidden"
                ? "Keep awake just ended on the Home strip, and those buttons are hidden."
                : "Keep awake just ended on the Home strip, beside \(cellLine(cell)), and those buttons are hidden."
        case "Open":
            return cell == "Hidden"
                ? "The Home strip says End keep-awake, and Add 15 minutes is hidden."
                : "The Home strip says End keep-awake, beside \(cellLine(cell)), and Add 15 minutes is hidden."
        default:
            return cell == "Hidden"
                ? "The Home strip says Add 15 minutes and End keep-awake."
                : "The Home strip says Add 15 minutes and End keep-awake, beside \(cellLine(cell))."
        }
    }

    public static func known(cup: String, cell: String) -> Bool {
        guard cups.contains(cup), cells.contains(cell) else { return false }
        if cup == "Away" || cup == "Edit" { return cell == "Hidden" }
        if cup == "Quiet" { return cell != "Hidden" }
        return true
    }

    private static func cellLine(_ cell: String) -> String {
        switch cell {
        case "Low": "a low battery chip"
        case "Charge": "a charging chip"
        default: "an on-battery chip"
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

public struct HomeStripDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A quiet strip with no battery chip draws Can't. Otherwise Strip, then the two facts.
    public static func plan(cup: String, cell: String) -> HomeStripDraw {
        guard HomeStripAsk.known(cup: cup, cell: cell) else { return make(lines: ["Can't"]) }
        return make(lines: ["Cup: \(cup)", "Cell: \(cell)"])
    }

    /// The short line beside the bolt. The first beat says Strip.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Strip" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Strip"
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

    private static func make(lines: [String]) -> HomeStripDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Strip"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return HomeStripDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
