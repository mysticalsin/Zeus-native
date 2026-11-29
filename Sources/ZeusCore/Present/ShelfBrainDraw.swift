import Foundation

/// A spoken check of the shelf file menu, and the cards drawn while Zeus answers it.
///
/// With no loose file, Save to Brain and Make Sticky are hidden. Each loose file says Save to Brain.
/// Make Sticky is on a short text file. Names stay unspoken. Nothing is saved or stuck.
public enum ShelfBrainAsk {
    public static let unread = "I can't read the shelf file menu."
    public static let faces = ["Empty", "Files"]
    public static let sticks = ["Hidden", "None", "Some", "All"]

    /// True for a direct ask about that menu. AirDrop and a stack stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "shelf", "file", "menu", "say"], ["is", "make", "sticky", "on", "a", "shelf", "file"],
             ["shelf", "file", "menu", "settings"], ["how", "is", "the", "shelf", "file", "menu", "set"],
             ["is", "save", "to", "brain", "on", "a", "shelf", "file"], ["is", "make", "sticky", "on", "every", "shelf", "file"]:
            return true
        default:
            return false
        }
    }

    /// A menu the shelf can draw uses that sentence. Anything else is unread.
    public static func line(face: String, stick: String) -> String {
        guard known(face: face, stick: stick) else { return unread }
        if face == "Empty" { return "There is no loose file, so Save to Brain and Make Sticky are hidden." }
        switch stick {
        case "All": return "Each file says Save to Brain and Make Sticky."
        case "Some": return "Each file says Save to Brain, and Make Sticky is on a text file."
        default: return "Each file says Save to Brain, and Make Sticky is hidden."
        }
    }

    public static func known(face: String, stick: String) -> Bool {
        guard faces.contains(face), sticks.contains(stick) else { return false }
        if face == "Empty" { return stick == "Hidden" }
        return stick == "None" || stick == "Some" || stick == "All"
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

public struct ShelfBrainDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Make Sticky with no file draws Can't. Otherwise Brain, then the two facts.
    public static func plan(face: String, stick: String) -> ShelfBrainDraw {
        guard ShelfBrainAsk.known(face: face, stick: stick) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Stick: \(stick)"])
    }

    /// The short line beside the bolt. The first beat says Brain.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Brain" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Brain"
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

    private static func make(lines: [String]) -> ShelfBrainDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Brain"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ShelfBrainDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
