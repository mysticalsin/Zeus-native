import Foundation

/// A spoken check of the lines on a live Scribe recording, and the cards drawn while Zeus answers it.
///
/// The microphone line can be clear, say mute is unknown, or say another app is using it.
/// System sound can be stalled, and the transcript line can have a problem.
/// Off the recording page those lines are hidden. The warning words stay unspoken.
/// Nothing is started, ended, or discarded.
public enum ScribeLineAsk {
    public static let unread = "I can't read the Scribe lines."
    public static let sees = ["Live", "Away"]
    public static let hears = ["Clear", "Unknown", "Shared", "Hidden"]
    public static let sounds = ["Clear", "Stalled", "Hidden"]
    public static let writes = ["Clear", "Problem", "Hidden"]

    /// True for a direct ask about the live lines. The stage and the storage notices are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "scribe", "microphone", "line", "clear"], ["has", "the", "scribe", "system", "sound", "stalled"],
             ["scribe", "live", "line", "settings"], ["how", "is", "the", "scribe", "live", "line", "set"],
             ["does", "the", "scribe", "transcript", "line", "have", "a", "problem"], ["is", "scribe", "on", "the", "recording", "page"]:
            return true
        default:
            return false
        }
    }

    /// A recording page uses that sentence. Anything else is unread.
    public static func line(see: String, hear: String, sound: String, write: String) -> String {
        guard known(see: see, hear: hear, sound: sound, write: write) else { return unread }
        if see == "Away" { return "Scribe is not on the recording page, so those lines are hidden." }
        let parts = liveParts(hear: hear, sound: sound, write: write)
        if parts.isEmpty { return "Scribe is recording, and those lines are clear." }
        if parts.count == 1 { return "Scribe is recording, and \(parts[0])." }
        if parts.count == 2 { return "Scribe is recording, \(parts[0]), and \(parts[1])." }
        return "Scribe is recording, \(parts[0]), \(parts[1]), and \(parts[2])."
    }

    public static func known(see: String, hear: String, sound: String, write: String) -> Bool {
        guard sees.contains(see), hears.contains(hear), sounds.contains(sound), writes.contains(write) else { return false }
        if see == "Away" { return hear == "Hidden" && sound == "Hidden" && write == "Hidden" }
        return hear != "Hidden" && sound != "Hidden" && write != "Hidden"
    }

    private static func liveParts(hear: String, sound: String, write: String) -> [String] {
        var parts: [String] = []
        switch hear {
        case "Unknown": parts.append("the microphone line says mute is unknown")
        case "Shared": parts.append("the microphone line says another app is using it")
        default: break
        }
        if sound == "Stalled" { parts.append("the system sound has stalled") }
        if write == "Problem" { parts.append("the transcript line has a problem") }
        return parts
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

public struct ScribeLineDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A stalled line off the recording page draws Can't. Otherwise Lines, then the four facts.
    public static func plan(see: String, hear: String, sound: String, write: String) -> ScribeLineDraw {
        guard ScribeLineAsk.known(see: see, hear: hear, sound: sound, write: write) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Hear: \(hear)", "Sound: \(sound)", "Write: \(write)"])
    }

    /// The short line beside the bolt. The first beat says Lines.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Lines" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Lines"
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

    private static func make(lines: [String]) -> ScribeLineDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Lines"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ScribeLineDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
