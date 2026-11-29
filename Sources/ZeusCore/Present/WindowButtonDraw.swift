import Foundation

/// A spoken check of the Recordly source buttons, and the cards drawn while Zeus answers it.
///
/// On the capture screen, Display and Window can be pressed, or they are dim while a recording is
/// going. The window list says Load windows, Cancel, Check again, or Refresh. Nothing is listed or started.
public enum WindowButtonAsk {
    public static let unread = "I can't read the Recordly source buttons."
    public static let picks = ["Away", "Ready", "Dim"]
    public static let lists = ["Hidden", "Load", "Cancel", "Check", "Refresh", "Dim"]

    /// Pairs the capture screen can actually draw.
    private static let pairs: Set<String> = [
        "Away|Hidden",
        "Ready|Hidden", "Dim|Hidden",
        "Ready|Load", "Dim|Load",
        "Ready|Cancel", "Dim|Cancel",
        "Ready|Check", "Dim|Check",
        "Ready|Refresh", "Dim|Refresh",
        "Dim|Dim",
    ]

    /// True for a direct ask about those buttons. What Recordly captures stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "recordly", "source", "button", "say"],
             ["does", "the", "recordly", "source", "button", "say", "load", "windows"],
             ["recordly", "source", "button", "settings"],
             ["how", "is", "the", "recordly", "source", "button", "set"],
             ["is", "the", "recordly", "window", "button", "dim"],
             ["does", "the", "recordly", "source", "button", "say", "cancel"]:
            return true
        default:
            return false
        }
    }

    /// A pair the capture screen can show uses that sentence. Anything else is unread.
    public static func line(pick: String, list: String) -> String {
        guard known(pick: pick, list: list) else { return unread }
        if pick == "Away" { return "The Recordly source buttons are hidden." }
        let first = pick == "Dim" ? "Display and Window are dim" : "Display and Window can be pressed"
        let second: String
        switch list {
        case "Load": second = "the button says Load windows"
        case "Cancel": second = "the button says Cancel"
        case "Check": second = "the button says Check again"
        case "Refresh": second = "the button says Refresh"
        case "Dim": second = "Refresh is dim"
        default: second = "Load windows is hidden"
        }
        return "\(first), and \(second)."
    }

    public static func known(pick: String, list: String) -> Bool {
        pairs.contains("\(pick)|\(list)")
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

public struct WindowButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Window, then the two facts.
    public static func plan(pick: String, list: String) -> WindowButtonDraw {
        guard WindowButtonAsk.known(pick: pick, list: list) else { return make(lines: ["Can't"]) }
        return make(lines: ["Pick: \(pick)", "List: \(list)"])
    }

    /// The short line beside the bolt. The first beat says Window.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Window" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Window"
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

    private static func make(lines: [String]) -> WindowButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Window"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return WindowButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
