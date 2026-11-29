import Foundation

/// A spoken check of the dictation history teach buttons, and the cards drawn while Zeus answers it.
///
/// Copy is on a selected dictation. Add to Vocabulary and Not Now appear only while a suggestion is waiting.
/// The dictated text stays unspoken. Nothing is copied, taught, or dismissed.
public enum TeachButtonAsk {
    public static let unread = "I can't read the teach button."
    public static let copies = ["Hidden", "Shown"]
    public static let teaches = ["Hidden", "Shown"]

    /// Pairs the history window can actually draw. A suggestion needs a selected dictation.
    private static let pairs: Set<String> = [
        "Hidden|Hidden",
        "Shown|Hidden",
        "Shown|Shown",
    ]

    /// True for a direct ask about those buttons. Save Correction stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "teach", "button", "say"],
             ["is", "add", "to", "vocabulary", "on", "a", "dictation"],
             ["teach", "button", "settings"],
             ["how", "is", "the", "teach", "button", "set"],
             ["is", "not", "now", "on", "a", "dictation"],
             ["is", "the", "teach", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the window can show uses that sentence. Anything else is unread.
    public static func line(copy: String, teach: String) -> String {
        guard known(copy: copy, teach: teach) else { return unread }
        switch (copy, teach) {
        case ("Hidden", "Hidden"):
            return "Copy and Add to Vocabulary are hidden."
        case ("Shown", "Hidden"):
            return "The button says Copy, and Add to Vocabulary is hidden."
        default:
            return "The button says Copy, and the buttons say Add to Vocabulary and Not Now."
        }
    }

    public static func known(copy: String, teach: String) -> Bool {
        pairs.contains("\(copy)|\(teach)")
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

public struct TeachButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Teach, then the two facts.
    public static func plan(copy: String, teach: String) -> TeachButtonDraw {
        guard TeachButtonAsk.known(copy: copy, teach: teach) else { return make(lines: ["Can't"]) }
        return make(lines: ["Copy: \(copy)", "Teach: \(teach)"])
    }

    /// The short line beside the bolt. The first beat says Teach.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Teach" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Teach"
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

    private static func make(lines: [String]) -> TeachButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Teach"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TeachButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
