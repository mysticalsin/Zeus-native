import Foundation

/// A spoken check of the rolling prompter buttons, and the cards drawn while Zeus answers it.
///
/// On the setup page those buttons are hidden. While the prompter is up, the button says Pause or
/// Resume, Next cue and Stop are on the page, and voice follow is on or off.
/// The script stays unspoken. Nothing is paused, skipped, or stopped.
public enum PrompterMoveAsk {
    public static let unread = "I can't read the prompter buttons."
    public static let sees = ["Away", "Here"]
    public static let plays = ["Hidden", "Pause", "Resume"]
    public static let hears = ["Hidden", "On", "Off"]

    /// True for a direct ask about those buttons. The window play button and the script are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "prompter", "pause", "button", "say"], ["is", "voice", "follow", "on", "the", "rolling", "prompter"],
             ["prompter", "transport", "settings"], ["how", "is", "the", "prompter", "transport", "set"],
             ["does", "the", "rolling", "prompter", "say", "resume"], ["is", "next", "cue", "on", "the", "rolling", "prompter"]:
            return true
        default:
            return false
        }
    }

    /// A transport the rolling page can draw uses that sentence. Anything else is unread.
    public static func line(see: String, play: String, hear: String) -> String {
        guard known(see: see, play: play, hear: hear) else { return unread }
        if see == "Away" { return "The prompter is on its setup page, so those buttons are hidden." }
        let follow = hear == "On" ? "voice follow is on" : "voice follow is off"
        return "The button says \(play), Next cue and Stop are on the page, and \(follow)."
    }

    public static func known(see: String, play: String, hear: String) -> Bool {
        guard sees.contains(see), plays.contains(play), hears.contains(hear) else { return false }
        if see == "Away" { return play == "Hidden" && hear == "Hidden" }
        return (play == "Pause" || play == "Resume") && (hear == "On" || hear == "Off")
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

public struct PrompterMoveDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Move on the setup page with a button word draws Can't. Otherwise Move, then the three facts.
    public static func plan(see: String, play: String, hear: String) -> PrompterMoveDraw {
        guard PrompterMoveAsk.known(see: see, play: play, hear: hear) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Play: \(play)", "Hear: \(hear)"])
    }

    /// The short line beside the bolt. The first beat says Move.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Move" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Move"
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

    private static func make(lines: [String]) -> PrompterMoveDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Move"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PrompterMoveDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
