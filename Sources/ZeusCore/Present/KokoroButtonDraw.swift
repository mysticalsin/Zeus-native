import Foundation

/// A spoken check of the Kokoro button, and the cards drawn while Zeus answers it.
///
/// Set up Kokoro is on the voice page while Kokoro is chosen and not ready.
/// A running setup hides that button. Once the files are ready, the voice menu takes its place.
/// Nothing is downloaded.
public enum KokoroButtonAsk {
    public static let unread = "I can't read the Kokoro button."
    public static let rows = ["Away", "Set", "Wait", "Ready"]
    public static let menus = ["Away", "Hidden", "Shown"]

    /// Pairs the voice page can actually draw. The voice menu needs Kokoro ready.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Set|Hidden",
        "Wait|Hidden",
        "Ready|Shown",
    ]

    /// True for a direct ask about that button. Whether Kokoro is ready stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "kokoro", "button", "say"],
             ["does", "the", "kokoro", "button", "say", "set", "up", "kokoro"],
             ["kokoro", "button", "settings"],
             ["how", "is", "the", "kokoro", "button", "set"],
             ["is", "the", "kokoro", "voice", "menu", "hidden"],
             ["is", "set", "up", "kokoro", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the page can show uses that sentence. Anything else is unread.
    public static func line(row: String, menu: String) -> String {
        guard known(row: row, menu: menu) else { return unread }
        if row == "Away" { return "The Kokoro button is hidden." }
        let first = row == "Set" ? "The button says Set up Kokoro" : "Set up Kokoro is hidden"
        let second = menu == "Shown" ? "The Kokoro voice menu is on the page" : "The Kokoro voice menu is hidden"
        return "\(first). \(second)."
    }

    public static func known(row: String, menu: String) -> Bool {
        pairs.contains("\(row)|\(menu)")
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

public struct KokoroButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Booth, then the two facts.
    public static func plan(row: String, menu: String) -> KokoroButtonDraw {
        guard KokoroButtonAsk.known(row: row, menu: menu) else { return make(lines: ["Can't"]) }
        return make(lines: ["Row: \(row)", "Menu: \(menu)"])
    }

    /// The short line beside the bolt. The first beat says Booth.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Booth" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Booth"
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

    private static func make(lines: [String]) -> KokoroButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Booth"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return KokoroButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
