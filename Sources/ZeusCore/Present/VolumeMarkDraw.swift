import Foundation

/// A spoken check of the volume mark on the black bar, and the cards drawn while Zeus answers it.
///
/// The mark stays after the volume HUD fades. It can be missing, muted, or lit at a percent.
/// The Mac's live volume and the everyday lights stay their own asks. Nothing is turned up or down.
public enum VolumeMarkAsk {
    public static let unread = "I can't read the volume mark."
    public static let sees = ["Off", "On"]
    public static let mutes = ["Hidden", "Quiet", "Loud"]

    /// True for a direct ask about the mark. The Mac's volume is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "volume", "mark", "on", "the", "bar"], ["is", "the", "volume", "mark", "muted"],
             ["volume", "mark", "settings"], ["how", "is", "the", "volume", "mark", "set"],
             ["how", "loud", "is", "the", "volume", "mark"], ["is", "there", "a", "volume", "mark"]:
            return true
        default:
            return false
        }
    }

    /// A mark the bar can show uses that sentence. Anything else is unread.
    public static func line(see: String, level: String, mute: String) -> String {
        guard known(see: see, level: level, mute: mute) else { return unread }
        if see == "Off" { return "There is no volume mark on the bar." }
        if mute == "Quiet" {
            return level == "0" ? "The volume mark is muted." : "The volume mark is muted, at \(level) percent."
        }
        return level == "1" ? "The volume mark is at 1 percent." : "The volume mark is at \(level) percent."
    }

    public static func known(see: String, level: String, mute: String) -> Bool {
        guard sees.contains(see), mutes.contains(mute) else { return false }
        if see == "Off" { return level == "Hidden" && mute == "Hidden" }
        guard let percent = number(level) else { return false }
        if mute == "Loud" { return (1...100).contains(percent) }
        return mute == "Quiet"
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...100).contains(number), String(number) == value else { return nil }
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

public struct VolumeMarkDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A loud mark at zero draws Can't. Otherwise Mark, then the three facts.
    public static func plan(see: String, level: String, mute: String) -> VolumeMarkDraw {
        guard VolumeMarkAsk.known(see: see, level: level, mute: mute) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Level: \(level)", "Mute: \(mute)"])
    }

    /// The short line beside the bolt. The first beat says Mark.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Mark" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Mark"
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

    private static func make(lines: [String]) -> VolumeMarkDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Mark"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return VolumeMarkDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
