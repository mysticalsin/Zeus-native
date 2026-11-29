import Foundation

/// A spoken check of the to-do notices, and the cards drawn while Zeus answers it.
///
/// A microphone problem and a warning are showing or not. The list is kept on this Mac,
/// synced with a note, or read only. The words, the note name, and the source stay unspoken.
/// Nothing is added or heard.
public enum TodoNoticeAsk {
    public static let unread = "I can't read the to-do notices."
    public static let flags = ["Clear", "Problem"]
    public static let keeps = ["Mac", "Note", "Locked"]

    /// True for a direct ask about the notices. The mic and the line are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "there", "a", "to", "do", "warning"], ["is", "there", "a", "to", "do", "microphone", "problem"],
             ["to", "do", "notice", "settings"], ["how", "is", "the", "to", "do", "notice", "set"],
             ["are", "to", "dos", "kept", "on", "this", "mac"], ["are", "to", "dos", "read", "only"]:
            return true
        default:
            return false
        }
    }

    /// Clear notices say where the list is kept. A problem names the microphone, the warning, or both.
    public static func line(hear: String, warn: String, keep: String) -> String {
        guard known(hear: hear, warn: warn, keep: keep) else { return unread }
        let place = keepLine(keep)
        switch (hear, warn) {
        case ("Clear", "Clear"):
            return "To-dos are clear, and \(place)."
        case ("Problem", "Clear"):
            return "There is a to-do microphone problem, and \(place)."
        case ("Clear", "Problem"):
            return "There is a to-do warning, and \(place)."
        default:
            return "There is a to-do microphone problem and a warning, and \(place)."
        }
    }

    public static func known(hear: String, warn: String, keep: String) -> Bool {
        flags.contains(hear) && flags.contains(warn) && keeps.contains(keep)
    }

    private static func keepLine(_ keep: String) -> String {
        switch keep {
        case "Note": "to-dos are synced with a note"
        case "Locked": "the list is read only"
        default: "to-dos are kept on this Mac"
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

public struct TodoNoticeDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown place draws Can't.
    public static func plan(hear: String, warn: String, keep: String) -> TodoNoticeDraw {
        guard TodoNoticeAsk.known(hear: hear, warn: warn, keep: keep) else { return make(lines: ["Can't"]) }
        return make(lines: ["Hear: \(hear)", "Warn: \(warn)", "Keep: \(keep)"])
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

    private static func make(lines: [String]) -> TodoNoticeDraw {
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
        return TodoNoticeDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
