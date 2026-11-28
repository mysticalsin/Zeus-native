import Foundation

/// A spoken check of the saved Recordly clip, and the cards drawn while Zeus answers it.
///
/// Off the editor the clip is hidden. On it, zoom regions are none, a count, or missing with the project,
/// and a save warning, a recovery note, or both may be up. The warning words and the file name stay unspoken.
/// Nothing is exported, opened, or discarded.
public enum RecordlyClipAsk {
    public static let unread = "I can't read the saved clip."
    public static let sees = ["Away", "Here"]
    public static let notes = ["Hidden", "None", "Save", "Recover", "Both"]

    /// True for a direct ask about the saved clip. The Recordly screen and the export are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "zoom", "regions", "are", "on", "the", "saved", "clip"], ["does", "the", "recordly", "editor", "have", "a", "warning"],
             ["saved", "clip", "settings"], ["how", "is", "the", "saved", "clip", "set"],
             ["is", "a", "recordly", "save", "warning", "up"], ["is", "a", "recordly", "recovery", "note", "up"]:
            return true
        default:
            return false
        }
    }

    /// A clip the editor can show uses that sentence. Anything else is unread.
    public static func line(see: String, zoom: String, note: String) -> String {
        guard known(see: see, zoom: zoom, note: note) else { return unread }
        if see == "Away" { return "Recordly is not in the editor, so the saved clip is hidden." }
        return "\(zoomLine(zoom)), and \(noteLine(note))."
    }

    public static func known(see: String, zoom: String, note: String) -> Bool {
        guard sees.contains(see), notes.contains(note) else { return false }
        if see == "Away" { return zoom == "Hidden" && note == "Hidden" }
        guard note != "Hidden" else { return false }
        if zoom == "None" || zoom == "Missing" { return true }
        return number(zoom) != nil
    }

    private static func zoomLine(_ zoom: String) -> String {
        switch zoom {
        case "None": "The saved clip has no zoom regions"
        case "Missing": "The saved clip has no project"
        case "1": "The saved clip has 1 zoom region"
        default: "The saved clip has \(zoom) zoom regions"
        }
    }

    private static func noteLine(_ note: String) -> String {
        switch note {
        case "Save": "the save warning is up"
        case "Recover": "a recovery note is up"
        case "Both": "a save warning and a recovery note are up"
        default: "there is no editor warning"
        }
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (1...99).contains(number), String(number) == value else { return nil }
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

public struct RecordlyClipDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A zoom count off the editor draws Can't. Otherwise Clip, then the three facts.
    public static func plan(see: String, zoom: String, note: String) -> RecordlyClipDraw {
        guard RecordlyClipAsk.known(see: see, zoom: zoom, note: note) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Zoom: \(zoom)", "Note: \(note)"])
    }

    /// The short line beside the bolt. The first beat says Clip.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Clip" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Clip"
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

    private static func make(lines: [String]) -> RecordlyClipDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Clip"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return RecordlyClipDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
