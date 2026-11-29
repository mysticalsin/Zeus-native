import Foundation

/// A spoken check of the drawn-notch buttons, and the cards drawn while Zeus answers it.
///
/// Calibrate is on a saved Notch. Choose displays is on when that Notch is not shown.
/// Reset, Cancel, and Done are on together while calibrating. Those faces are not on together.
/// Nothing is calibrated, reset, or saved.
public enum DrawButtonAsk {
    public static let unread = "I can't read the drawn notch button."
    public static let faces = ["Away", "Hidden", "Calibrate", "Choose"]
    public static let adjusts = ["Away", "Hidden", "Shown"]

    /// Pairs the card can actually draw. Calibration replaces Calibrate and Choose displays.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Hidden|Hidden",
        "Calibrate|Hidden",
        "Choose|Hidden",
        "Hidden|Shown",
    ]

    /// True for a direct ask about those buttons. The size and the pill or notch stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "drawn", "notch", "button", "say"],
             ["does", "the", "drawn", "notch", "button", "say", "calibrate"],
             ["drawn", "notch", "button", "settings"],
             ["how", "is", "the", "drawn", "notch", "button", "set"],
             ["does", "the", "drawn", "notch", "button", "say", "choose", "displays"],
             ["is", "the", "drawn", "notch", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the card can show uses that sentence. Anything else is unread.
    public static func line(face: String, adjust: String) -> String {
        guard known(face: face, adjust: adjust) else { return unread }
        switch (face, adjust) {
        case ("Away", "Away"):
            return "The drawn notch buttons are hidden."
        case ("Hidden", "Hidden"):
            return "Calibrate, Choose displays, Reset, Cancel, and Done are hidden."
        case ("Calibrate", "Hidden"):
            return "The button says Calibrate, and Reset, Cancel, and Done are hidden."
        case ("Choose", "Hidden"):
            return "The button says Choose displays, and Reset, Cancel, and Done are hidden."
        case ("Hidden", "Shown"):
            return "The buttons say Reset, Cancel, and Done, and Calibrate and Choose displays are hidden."
        default:
            return unread
        }
    }

    public static func known(face: String, adjust: String) -> Bool {
        pairs.contains("\(face)|\(adjust)")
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

public struct DrawButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Draw, then the two facts.
    public static func plan(face: String, adjust: String) -> DrawButtonDraw {
        guard DrawButtonAsk.known(face: face, adjust: adjust) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Adjust: \(adjust)"])
    }

    /// The short line beside the bolt. The first beat says Draw.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Draw" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Draw"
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

    private static func make(lines: [String]) -> DrawButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Draw"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return DrawButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
