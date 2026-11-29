import Foundation

/// A spoken check of the Scribe stage, and the cards drawn while Zeus answers it.
///
/// Scribe is ready, connecting, recording, ending, writing, showing notes, or needs attention.
/// The clock is running on a recording, an ending, or while notes are being written, unless a discard
/// question has replaced it. The transcript, the names, and the failure text stay unspoken.
/// Nothing is started, ended, or discarded.
public enum ScribeStageAsk {
    public static let unread = "I can't read the Scribe stage."
    public static let stages = ["Ready", "Connecting", "Recording", "Ending", "Writing", "Notes", "Failed"]
    public static let clocks = ["Hidden", "On"]

    /// True for a direct ask about the stage. A live recording count is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "stage", "is", "scribe", "on"], ["is", "scribe", "writing", "notes"],
             ["scribe", "stage", "settings"], ["how", "is", "the", "scribe", "stage", "set"],
             ["is", "scribe", "connecting"], ["is", "the", "scribe", "discard", "question", "up"]:
            return true
        default:
            return false
        }
    }

    /// The clock runs while recording, ending, or writing. A discard question hides it.
    public static func line(stage: String, clock: String) -> String {
        guard known(stage: stage, clock: clock) else { return unread }
        switch stage {
        case "Ready":
            return "Scribe is ready, and the clock is hidden."
        case "Connecting":
            return "Scribe is connecting, and the clock is hidden."
        case "Recording":
            return clock == "On"
                ? "Scribe is recording, and the clock is running."
                : "Scribe is recording, and it is asking before a discard."
        case "Ending":
            return "Scribe is ending the meeting, and the clock is running."
        case "Writing":
            return "Scribe is writing notes, and the clock is running."
        case "Notes":
            return "Scribe notes are on screen, and the clock is hidden."
        default:
            return "Scribe needs attention, and the clock is hidden."
        }
    }

    public static func known(stage: String, clock: String) -> Bool {
        guard stages.contains(stage), clocks.contains(clock) else { return false }
        switch stage {
        case "Recording":
            return true
        case "Ending", "Writing":
            return clock == "On"
        default:
            return clock == "Hidden"
        }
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

public struct ScribeStageDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A running clock while Scribe is ready draws Can't.
    public static func plan(stage: String, clock: String) -> ScribeStageDraw {
        guard ScribeStageAsk.known(stage: stage, clock: clock) else { return make(lines: ["Can't"]) }
        return make(lines: ["Stage: \(stage)", "Clock: \(clock)"])
    }

    /// The short line beside the bolt. The first beat says Stage.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Stage" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Stage"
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

    private static func make(lines: [String]) -> ScribeStageDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Stage"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ScribeStageDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
