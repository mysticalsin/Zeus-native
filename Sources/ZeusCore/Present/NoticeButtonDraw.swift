import Foundation

/// A spoken check of the Recordly notice buttons, and the cards drawn while Zeus answers it.
///
/// Try again is on the capture screen only after a recording fails. Open Screen Recording settings
/// is on that screen only while Screen Recording is off. The editor hides both. The notice words
/// stay unspoken. Nothing is retried or opened.
public enum NoticeButtonAsk {
    public static let unread = "I can't read the recordly notice button."
    public static let sees = ["Away", "Here"]
    public static let faces = ["Hidden", "Shown"]

    /// Pairs the capture screen can actually draw. The editor hides both buttons.
    private static let pairs: Set<String> = [
        "Away|Hidden|Hidden",
        "Here|Hidden|Hidden",
        "Here|Shown|Hidden",
        "Here|Hidden|Shown",
        "Here|Shown|Shown",
    ]

    /// True for a direct ask about those buttons. Whether a notice is waiting stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "recordly", "notice", "button", "say"],
             ["does", "the", "recordly", "notice", "button", "say", "try", "again"],
             ["recordly", "notice", "button", "settings"],
             ["how", "is", "the", "recordly", "notice", "button", "set"],
             ["does", "the", "recordly", "notice", "button", "say", "open", "settings"],
             ["is", "the", "recordly", "notice", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the capture screen can show uses that sentence. Anything else is unread.
    public static func line(see: String, retry: String, open: String) -> String {
        guard known(see: see, retry: retry, open: open) else { return unread }
        if see == "Away" { return "Recordly is not choosing a source, so Try again and Open Screen Recording settings are hidden." }
        switch (retry, open) {
        case ("Shown", "Shown"):
            return "The button says Try again, and the button says Open Screen Recording settings."
        case ("Shown", "Hidden"):
            return "The button says Try again, and Open Screen Recording settings is hidden."
        case ("Hidden", "Shown"):
            return "Try again is hidden, and the button says Open Screen Recording settings."
        default:
            return "Recordly is choosing a source. Try again is hidden, and Open Screen Recording settings is hidden."
        }
    }

    public static func known(see: String, retry: String, open: String) -> Bool {
        pairs.contains("\(see)|\(retry)|\(open)")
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

public struct NoticeButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Notice, then the two facts.
    public static func plan(see: String, retry: String, open: String) -> NoticeButtonDraw {
        guard NoticeButtonAsk.known(see: see, retry: retry, open: open) else { return make(lines: ["Can't"]) }
        return make(lines: ["Try: \(retry)", "Open: \(open)"])
    }

    /// The short line beside the bolt. The first beat says Notice.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Notice" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Notice"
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

    private static func make(lines: [String]) -> NoticeButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Notice"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return NoticeButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
