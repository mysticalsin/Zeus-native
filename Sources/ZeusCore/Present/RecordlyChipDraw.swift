import Foundation

/// A spoken check of the Recordly source chips, and the cards drawn while Zeus answers it.
///
/// System audio is off, on, or locked until Screen Recording is allowed. Cursor zoom is off or on.
/// The capture source and the export size stay their own asks. Nothing is toggled or started.
public enum RecordlyChipAsk {
    public static let unread = "I can't read the Recordly chips."
    public static let sounds = ["Off", "On", "Locked"]
    public static let zooms = ["Off", "On"]

    /// True for a direct ask about the chips. The capture source and the export are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "system", "audio", "chip", "say"], ["does", "the", "system", "audio", "chip", "need", "permission"],
             ["recordly", "chip", "settings"], ["how", "is", "the", "recordly", "chip", "row", "set"],
             ["is", "the", "cursor", "zoom", "chip", "on"], ["is", "system", "audio", "locked", "on", "the", "recordly", "chips"]:
            return true
        default:
            return false
        }
    }

    /// A known sound chip and a known zoom chip use that sentence. Anything else is unread.
    public static func line(sound: String, zoom: String) -> String {
        guard known(sound: sound, zoom: zoom) else { return unread }
        return "\(soundLine(sound)), and \(zoomLine(zoom))."
    }

    public static func known(sound: String, zoom: String) -> Bool {
        sounds.contains(sound) && zooms.contains(zoom)
    }

    private static func soundLine(_ sound: String) -> String {
        switch sound {
        case "On": "The system audio chip is on"
        case "Locked": "The system audio chip needs permission"
        default: "The system audio chip is off"
        }
    }

    private static func zoomLine(_ zoom: String) -> String {
        zoom == "On" ? "cursor zoom is on" : "cursor zoom is off"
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

public struct RecordlyChipDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown chip draws Can't. Otherwise Chips, then system audio and cursor zoom.
    public static func plan(sound: String, zoom: String) -> RecordlyChipDraw {
        guard RecordlyChipAsk.known(sound: sound, zoom: zoom) else { return make(lines: ["Can't"]) }
        return make(lines: ["Sound: \(sound)", "Zoom: \(zoom)"])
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

    private static func make(lines: [String]) -> RecordlyChipDraw {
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
        return RecordlyChipDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
