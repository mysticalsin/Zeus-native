import Foundation

/// A spoken check of the notifications page buttons, and the cards drawn while Zeus answers it.
///
/// Off offers Show notifications. Full Disk Access offers to open it or try again.
/// An unreadable history and an all-clear page have no button. A list has Clear all.
/// App names and alert titles stay unspoken. Nothing is turned on, opened, or cleared.
public enum AlertButtonAsk {
    public static let unread = "I can't read the notifications buttons."
    public static let pages = ["Off", "Locked", "Unread", "Clear", "Listed"]
    public static let acts = ["Show", "Access", "None", "Rows"]
    public static let extras = ["Hidden", "Retry", "ClearAll"]

    /// True for a direct ask about the buttons. The alert groups are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "notifications", "button", "say"], ["is", "clear", "all", "on", "the", "alerts", "page"],
             ["notifications", "button", "settings"], ["how", "is", "the", "notifications", "button", "set"],
             ["can", "notifications", "try", "again"], ["does", "the", "alerts", "page", "say", "all", "clear"]:
            return true
        default:
            return false
        }
    }

    /// A button row the page can show uses that sentence. Anything else is unread.
    public static func line(page: String, act: String, extra: String) -> String {
        guard known(page: page, act: act, extra: extra) else { return unread }
        switch page {
        case "Off":
            return "Notifications are off, and the button says Show notifications."
        case "Locked":
            return "Full Disk Access is off, and the page can open it or try again."
        case "Unread":
            return "Notification Center could not be read, and there is no button."
        case "Clear":
            return "Alerts are all clear, and there is no button."
        default:
            return "Alerts are listed, and Clear all is on the page."
        }
    }

    public static func known(page: String, act: String, extra: String) -> Bool {
        guard pages.contains(page), acts.contains(act), extras.contains(extra) else { return false }
        switch (page, act, extra) {
        case ("Off", "Show", "Hidden"),
             ("Locked", "Access", "Retry"),
             ("Unread", "None", "Hidden"),
             ("Clear", "None", "Hidden"),
             ("Listed", "Rows", "ClearAll"):
            return true
        default:
            return false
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

public struct AlertButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Clear all on an empty page draws Can't. Otherwise Buttons, then the three facts.
    public static func plan(page: String, act: String, extra: String) -> AlertButtonDraw {
        guard AlertButtonAsk.known(page: page, act: act, extra: extra) else { return make(lines: ["Can't"]) }
        return make(lines: ["Page: \(page)", "Act: \(act)", "Extra: \(extra)"])
    }

    /// The short line beside the bolt. The first beat says Buttons.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Buttons" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Buttons"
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

    private static func make(lines: [String]) -> AlertButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Buttons"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AlertButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
