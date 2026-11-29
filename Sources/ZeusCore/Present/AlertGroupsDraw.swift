import Foundation

/// A spoken check of alert groups, and the cards drawn while Zeus answers it.
///
/// How many alerts are waiting, and how many apps they come from.
/// App names, titles, and the notch mirror stay their own asks. Nothing is cleared or opened.
public enum AlertGroupsAsk {
    public static let unread = "I can't read the alert groups."
    public static let sees = ["Off", "Access", "Failed", "Clear", "Ready"]

    /// True for a direct ask about the groups. A waiting count by itself is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "apps", "have", "alerts"], ["how", "many", "alert", "groups"],
             ["alert", "group", "settings"], ["are", "alerts", "from", "more", "than", "one", "app"],
             ["how", "are", "the", "alert", "groups", "set"], ["how", "many", "apps", "sent", "alerts"]:
            return true
        default:
            return false
        }
    }

    /// Off, no access, a failed read, and an empty list hide the counts. A waiting list counts both.
    public static func line(see: String, alerts: String, apps: String) -> String {
        guard known(see: see, alerts: alerts, apps: apps) else { return unread }
        switch see {
        case "Off": return "Notifications are off, so the alert groups are hidden."
        case "Access": return "Full Disk Access is off, so the alert groups are hidden."
        case "Failed": return "The alert groups couldn't be read."
        case "Clear": return "Alerts are all clear."
        default:
            guard let waiting = Int(alerts), let sources = Int(apps) else { return unread }
            let notes = waiting == 1 ? "1 alert is waiting" : "\(waiting) alerts are waiting"
            let from = sources == 1 ? "1 app" : "\(sources) apps"
            return "\(notes) from \(from)."
        }
    }

    public static func known(see: String, alerts: String, apps: String) -> Bool {
        guard sees.contains(see) else { return false }
        if see != "Ready" { return alerts == "Hidden" && apps == "Hidden" }
        guard let waiting = number(alerts), let sources = number(apps), waiting >= 1, sources >= 1, sources <= waiting else { return false }
        return true
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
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

public struct AlertGroupsDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A hidden list that still counts, or more apps than alerts, draws Can't.
    public static func plan(see: String, alerts: String, apps: String) -> AlertGroupsDraw {
        guard AlertGroupsAsk.known(see: see, alerts: alerts, apps: apps) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Alerts: \(alerts)", "Apps: \(apps)"])
    }

    /// The short line beside the bolt. The first beat says Groups.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Groups" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Groups"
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

    private static func make(lines: [String]) -> AlertGroupsDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Groups"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AlertGroupsDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
