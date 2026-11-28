import Foundation

/// A spoken check of the Scribe source chips, and the cards drawn while Zeus answers it.
///
/// The microphone chip, call audio, and whether names can be read.
/// A waiting meeting and a live recording stay their own asks. Nothing is started or asked for.
public enum SourceChipAsk {
    public static let unread = "I can't read the Scribe source chips."
    public static let mics = ["Hidden", "On", "Needs"]
    public static let calls = ["Hidden", "On", "Off"]
    public static let names = ["Hidden", "On", "Needs"]

    /// True for a direct ask about the chips. A live recording is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["does", "the", "microphone", "chip", "need", "permission"], ["is", "call", "audio", "on", "for", "scribe"],
             ["scribe", "source", "settings"], ["do", "scribe", "names", "need", "permission"],
             ["how", "is", "the", "scribe", "source", "chip", "row", "set"], ["is", "the", "microphone", "chip", "on"]:
            return true
        default:
            return false
        }
    }

    /// Hidden together when the idle page is not up. Otherwise each chip uses its own word.
    public static func line(mic: String, call: String, names: String) -> String {
        guard known(mic: mic, call: call, names: names) else { return unread }
        if mic == "Hidden" { return "The Scribe source chips are not on screen." }
        return "The microphone chip \(micWord(mic)), call audio \(callWord(call)), and names \(nameWord(names))."
    }

    public static func known(mic: String, call: String, names: String) -> Bool {
        guard mics.contains(mic), calls.contains(call), self.names.contains(names) else { return false }
        let hidden = mic == "Hidden"
        return hidden == (call == "Hidden") && hidden == (names == "Hidden")
    }

    private static func micWord(_ mic: String) -> String {
        mic == "On" ? "is on" : "needs permission"
    }

    private static func callWord(_ call: String) -> String {
        call == "On" ? "is on" : "is off"
    }

    private static func nameWord(_ names: String) -> String {
        names == "On" ? "are on" : "need permission"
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

public struct SourceChipDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A chip word that cannot sit with the others draws Can't.
    public static func plan(mic: String, call: String, names: String) -> SourceChipDraw {
        guard SourceChipAsk.known(mic: mic, call: call, names: names) else { return make(lines: ["Can't"]) }
        return make(lines: ["Mic: \(mic)", "Call: \(call)", "Names: \(names)"])
    }

    /// The short line beside the bolt. The first beat says Chips.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Chips" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Chips"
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

    private static func make(lines: [String]) -> SourceChipDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Chips"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return SourceChipDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
