import Foundation

/// A spoken check of how far a track has gone, and the cards drawn while Zeus answers it.
///
/// Whether it is playing or paused, and the percent through when the length is known.
/// The title, the artist, and lyrics stay their own asks. Nothing is skipped or paused.
public enum TrackPlaceAsk {
    public static let unread = "I can't read how far the track has gone."
    public static let plays = ["None", "Playing", "Paused"]

    /// True for a direct ask about the place in the track. What is playing is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "far", "through", "the", "track"], ["is", "the", "track", "paused"],
             ["track", "progress", "settings"], ["how", "far", "is", "the", "song"],
             ["how", "is", "the", "track", "progress", "set"], ["is", "a", "track", "paused"]:
            return true
        default:
            return false
        }
    }

    /// Nothing playing hides the percent. A known length is 0 to 100. An unknown length stays hidden.
    public static func line(play: String, through: String) -> String {
        guard known(play: play, through: through) else { return unread }
        if play == "None" { return "Nothing is playing." }
        let motion = play == "Playing" ? "playing" : "paused"
        if through == "Hidden" { return "A track is \(motion), and its length is unknown." }
        guard let percent = Int(through) else { return unread }
        return "A track is \(motion), \(place(percent))."
    }

    public static func known(play: String, through: String) -> Bool {
        guard plays.contains(play) else { return false }
        if play == "None" { return through == "Hidden" }
        if through == "Hidden" { return true }
        guard let percent = Int(through), (0...100).contains(percent), String(percent) == through else { return false }
        return true
    }

    private static func place(_ percent: Int) -> String {
        switch percent {
        case 0: "at the start"
        case 100: "at the end"
        case 1: "1 percent through"
        default: "\(percent) percent through"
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

public struct TrackPlaceDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A percent outside 0 to 100, or a percent when nothing is playing, draws Can't.
    public static func plan(play: String, through: String) -> TrackPlaceDraw {
        guard TrackPlaceAsk.known(play: play, through: through) else { return make(lines: ["Can't"]) }
        return make(lines: ["Play: \(play)", "Through: \(through)"])
    }

    /// The short line beside the bolt. The first beat says Place.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Place" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Place"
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

    private static func make(lines: [String]) -> TrackPlaceDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Place"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TrackPlaceDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
