import Foundation

/// A spoken check of the explanation capture buttons, and the cards drawn while Zeus answers it.
///
/// Capture selected display is on the options panel, dim until a display is chosen and the scene can be touched.
/// Copy measurements is inside Performance diagnostics, dim until a measurement is kept.
/// The measurement text stays unspoken. Nothing is captured or copied.
public enum ShotButtonAsk {
    public static let unread = "I can't read the capture display button."
    public static let faces = ["Hidden", "Ready", "Dim"]

    /// Pairs the options panel can actually draw. Copy stays hidden until the options are open.
    private static let pairs: Set<String> = [
        "Hidden|Hidden",
        "Ready|Hidden", "Dim|Hidden",
        "Ready|Dim", "Dim|Dim",
        "Ready|Ready", "Dim|Ready",
    ]

    /// True for a direct ask about those buttons. The scene send stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "capture", "display", "button", "say"],
             ["is", "capture", "selected", "display", "dim"],
             ["capture", "display", "button", "settings"],
             ["how", "is", "the", "capture", "display", "button", "set"],
             ["is", "copy", "measurements", "dim"],
             ["is", "the", "capture", "display", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the options panel can show uses that sentence. Anything else is unread.
    public static func line(shot: String, copy: String) -> String {
        guard known(shot: shot, copy: copy) else { return unread }
        switch (shot, copy) {
        case ("Hidden", "Hidden"):
            return "Capture selected display is hidden, and Copy measurements is hidden."
        case ("Ready", "Hidden"):
            return "The button says Capture selected display, and Copy measurements is hidden."
        case ("Dim", "Hidden"):
            return "Capture selected display is dim, and Copy measurements is hidden."
        case ("Ready", "Dim"):
            return "The button says Capture selected display, and Copy measurements is dim."
        case ("Dim", "Dim"):
            return "Capture selected display is dim, and Copy measurements is dim."
        case ("Dim", "Ready"):
            return "Capture selected display is dim, and the button says Copy measurements."
        default:
            return "The button says Capture selected display, and the button says Copy measurements."
        }
    }

    public static func known(shot: String, copy: String) -> Bool {
        pairs.contains("\(shot)|\(copy)")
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

public struct ShotButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Capture, then the two facts.
    public static func plan(shot: String, copy: String) -> ShotButtonDraw {
        guard ShotButtonAsk.known(shot: shot, copy: copy) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(shot)", "Copy: \(copy)"])
    }

    /// The short line beside the bolt. The first beat says Capture.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Capture" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Capture"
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

    private static func make(lines: [String]) -> ShotButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Capture"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ShotButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
