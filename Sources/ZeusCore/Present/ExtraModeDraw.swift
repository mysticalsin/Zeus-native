import Foundation

/// A spoken check of extra dictation modes, and the cards drawn while Zeus answers it.
///
/// How many modes you added, and whether the one in use is one of those or a built-in.
/// The built-in name, switch by app, and a mode's instructions stay their own asks. Nothing is added.
public enum ExtraModeAsk {
    public static let unread = "I can't read the extra dictation modes."
    public static let uses = ["Built-in", "Yours"]

    /// True for a direct ask about modes you added. The built-in mode in use is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "extra", "dictation", "modes"], ["are", "any", "dictation", "modes", "yours"],
             ["extra", "dictation", "mode", "settings"], ["is", "a", "custom", "dictation", "mode", "in", "use"],
             ["how", "are", "extra", "dictation", "modes", "set"], ["did", "you", "add", "a", "dictation", "mode"]:
            return true
        default:
            return false
        }
    }

    /// A count from 0 to 99, and Built-in, or Yours only when at least one extra mode exists.
    public static func line(extra: String, using: String) -> String {
        guard known(extra: extra, using: using), let count = Int(extra) else { return unread }
        let saved: String
        switch count {
        case 0: saved = "No extra dictation modes are saved"
        case 1: saved = "1 extra dictation mode is saved"
        default: saved = "\(count) extra dictation modes are saved"
        }
        let chosen = using == "Yours" ? "one you added" : "built in"
        return "\(saved), and the one in use is \(chosen)."
    }

    public static func known(extra: String, using: String) -> Bool {
        guard let count = Int(extra), (0...99).contains(count), String(count) == extra, uses.contains(using) else { return false }
        return using == "Built-in" || count >= 1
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

public struct ExtraModeDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown count draws Can't. Otherwise Extra, then how many you added and which kind is in use.
    public static func plan(extra: String, using: String) -> ExtraModeDraw {
        guard ExtraModeAsk.known(extra: extra, using: using) else { return make(lines: ["Can't"]) }
        return make(lines: ["Extra: \(extra)", "Using: \(using)"])
    }

    /// The short line beside the bolt. The first beat says Extra.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Extra" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Extra"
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

    private static func make(lines: [String]) -> ExtraModeDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Extra"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ExtraModeDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
