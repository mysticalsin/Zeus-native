import Foundation

/// A spoken check of the alert under the notch, and the cards drawn while Zeus answers it.
///
/// With no alert, the buttons are hidden. Until you point at the front card, Dismiss, Snooze, and
/// Accept are waiting. Pointing shows those buttons, and Reply when that card can take one. Accept
/// sits on its own row when Reply makes the action row too tight. More alerts may be waiting behind
/// it. Titles stay unspoken. Nothing is opened, replied to, or cleared.
public enum NotchAlertAsk {
    public static let unread = "I can't read the alert under the notch."
    public static let sees = ["Away", "Quiet", "Open", "Reply"]
    public static let mores = ["Hidden", "Waiting"]

    /// True for a direct ask about those buttons. The notifications page is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "alert", "under", "the", "notch", "say"], ["is", "reply", "on", "the", "front", "alert"],
             ["notch", "alert", "button", "settings"], ["how", "is", "the", "notch", "alert", "button", "set"],
             ["are", "more", "alerts", "waiting", "under", "the", "notch"], ["do", "the", "notch", "alert", "buttons", "appear", "when", "you", "point"]:
            return true
        default:
            return false
        }
    }

    /// An alert the notch can draw uses that sentence. Anything else is unread.
    public static func line(see: String, more: String) -> String {
        guard known(see: see, more: more) else { return unread }
        switch see {
        case "Away":
            return "There is no alert under the notch, so those buttons are hidden."
        case "Quiet":
            if more == "Waiting" {
                return "Alerts are under the notch, more are waiting, and Dismiss, Snooze, and Accept appear when you point at the front one."
            }
            return "An alert is under the notch, and Dismiss, Snooze, and Accept appear when you point at it."
        case "Reply":
            let place = acceptPlace(showsReply: true)
            if more == "Waiting" { return "The front alert says Reply, Dismiss, and Snooze, \(place), and more alerts are waiting." }
            return "The front alert says Reply, Dismiss, and Snooze, and \(place)."
        default:
            if more == "Waiting" { return "The front alert says Dismiss, Snooze, and Accept, and more alerts are waiting." }
            return "The front alert says Dismiss, Snooze, and Accept."
        }
    }

    /// Where Accept sits on the real capsule. Reply makes that row too tight, so Accept has its own row.
    private static func acceptPlace(showsReply: Bool) -> String {
        let plan = NotificationCardLayout.plan(body: "", showsReply: showsReply, showsSnooze: true, actionsVisible: true)
        return plan.acceptOnOwnRow ? "Accept is on its own row" : "Accept is beside Dismiss"
    }

    public static func known(see: String, more: String) -> Bool {
        guard sees.contains(see), mores.contains(more) else { return false }
        if see == "Away" { return more == "Hidden" }
        return true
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

public struct NotchAlertDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An empty notch with more alerts waiting draws Can't. Otherwise Alert, then the two facts.
    public static func plan(see: String, more: String) -> NotchAlertDraw {
        guard NotchAlertAsk.known(see: see, more: more) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "More: \(more)"])
    }

    /// The short line beside the bolt. The first beat says Alert.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Alert" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Alert"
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

    private static func make(lines: [String]) -> NotchAlertDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Alert"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return NotchAlertDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
