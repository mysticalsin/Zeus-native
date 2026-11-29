import Foundation

/// A spoken check of what per-app sound is doing, and the cards drawn while Zeus answers it.
///
/// Off, waiting, checking, idle, shaping, paused, or stopped, and how many apps are being shaped.
/// The switch, the saved list, and app names stay their own asks. Nothing is tapped or started.
public enum BandLiveAsk {
    public static let unread = "I can't read what the equaliser is doing."
    public static let lives = ["Not checked", "Off", "Waiting", "Checking", "Idle", "Shaping", "Paused", "Stopped"]

    /// True for a direct ask about the live equaliser. The saved switch is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "is", "the", "equaliser", "doing"], ["is", "the", "equaliser", "running"],
             ["is", "per", "app", "sound", "paused"], ["is", "per", "app", "sound", "shaping"],
             ["equaliser", "live", "settings"], ["how", "is", "live", "shaping", "set"]:
            return true
        default:
            return false
        }
    }

    /// A known live state, and a count from 0 to 99 that is above zero only while shaping.
    public static func line(live: String, apps: String) -> String {
        guard known(live: live, apps: apps), let count = Int(apps) else { return unread }
        switch live {
        case "Not checked": return "Per-app sound has not been checked."
        case "Off": return "Per-app sound is off, and no app is tapped."
        case "Waiting": return "Per-app sound is on, and it is waiting for an app to play."
        case "Checking": return "Per-app sound is checking one app."
        case "Idle": return "Per-app sound is on, and nothing is being shaped."
        case "Paused": return "Per-app sound is paused."
        case "Stopped": return "Per-app sound has stopped."
        case "Shaping":
            return count == 1 ? "Per-app sound is shaping 1 app." : "Per-app sound is shaping \(count) apps."
        default: return unread
        }
    }

    public static func known(live: String, apps: String) -> Bool {
        guard lives.contains(live), let count = Int(apps), (0...99).contains(count), String(count) == apps else { return false }
        return live == "Shaping" ? count >= 1 : count == 0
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

public struct BandLiveDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown state, or a count that does not fit it, draws Can't.
    public static func plan(live: String, apps: String) -> BandLiveDraw {
        guard BandLiveAsk.known(live: live, apps: apps) else { return make(lines: ["Can't"]) }
        return make(lines: ["Live: \(live)", "Apps: \(apps)"])
    }

    /// The short line beside the bolt. The first beat says Live.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Live" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Live"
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

    private static func make(lines: [String]) -> BandLiveDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Live"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BandLiveDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
