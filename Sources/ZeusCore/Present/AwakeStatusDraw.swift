import Foundation

/// A spoken check of the keep-awake status rows, and the cards drawn while Zeus answers it.
///
/// Power is the mains, a charging battery, the battery, or plugged in. A session may still be
/// running, or the last one may have ended on time, heat, or a low battery.
/// The lid and the heat stay their own asks. Nothing is started.
public enum AwakeStatusAsk {
    public static let unread = "I can't read the keep awake status."
    public static let powers = ["Mains", "Charging", "Battery", "Plugged"]
    public static let ends = ["None", "Running", "Time", "Hot", "Low"]

    /// True for a direct ask about these rows. The lid, the heat, and the length menu are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "mac", "on", "power", "for", "keep", "awake"], ["how", "did", "the", "last", "keep", "awake", "session", "end"],
             ["keep", "awake", "status", "settings"], ["how", "is", "the", "keep", "awake", "status", "set"],
             ["is", "the", "keep", "awake", "battery", "charging"], ["did", "keep", "awake", "end", "because", "the", "mac", "was", "too", "hot"]:
            return true
        default:
            return false
        }
    }

    /// A known power row and a known ending use that sentence. Anything else is unread.
    public static func line(power: String, level: String, end: String) -> String {
        guard known(power: power, level: level, end: end) else { return unread }
        return "\(powerLine(power, level: level)), and \(endLine(end))."
    }

    public static func known(power: String, level: String, end: String) -> Bool {
        guard powers.contains(power), ends.contains(end) else { return false }
        if power == "Mains" { return level == "None" }
        return number(level) != nil
    }

    private static func powerLine(_ power: String, level: String) -> String {
        switch power {
        case "Charging": "The battery is charging, at \(percent(level))"
        case "Battery": "The Mac is on battery, at \(percent(level))"
        case "Plugged": "The battery is plugged in, at \(percent(level))"
        default: "This Mac is on power"
        }
    }

    private static func percent(_ level: String) -> String {
        level == "1" ? "1 percent" : "\(level) percent"
    }

    private static func endLine(_ end: String) -> String {
        switch end {
        case "Running": "keep awake is still running"
        case "Time": "the last session ended when time was up"
        case "Hot": "the last session ended because the Mac was too hot"
        case "Low": "the last session ended on a low battery"
        default: "keep awake has not ended a session"
        }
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

public struct AwakeStatusDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A percent with no battery draws Can't. Otherwise Status, then the three facts.
    public static func plan(power: String, level: String, end: String) -> AwakeStatusDraw {
        guard AwakeStatusAsk.known(power: power, level: level, end: end) else { return make(lines: ["Can't"]) }
        return make(lines: ["Power: \(power)", "Level: \(level)", "End: \(end)"])
    }

    /// The short line beside the bolt. The first beat says Status.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Status" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Status"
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

    private static func make(lines: [String]) -> AwakeStatusDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Status"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AwakeStatusDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
