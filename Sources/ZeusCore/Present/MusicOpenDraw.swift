import Foundation

/// A spoken check of the music Open button, and the cards drawn while Zeus answers it.
///
/// Nothing playing still draws Open, and the lyrics button is on the page. While something plays,
/// Open names Music, Spotify, or Chrome, and the lyrics button is drawn only when that source has them.
/// The track, the site, and the play button stay unspoken. Nothing is opened or played.
public enum MusicOpenAsk {
    public static let unread = "I can't read the music open button."
    public static let sees = ["Idle", "Live"]
    public static let apps = ["Music", "Spotify", "Chrome"]
    public static let lyrics = ["Shown", "Hidden"]

    /// True for a direct ask about Open. The play button and whether lyrics are up are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "open", "music", "button", "say"], ["is", "the", "lyrics", "button", "drawn"],
             ["music", "open", "button", "settings"], ["how", "is", "the", "music", "open", "button", "set"],
             ["does", "the", "open", "button", "say", "open", "spotify"], ["is", "the", "lyrics", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// An Open button the music page can draw uses that sentence. Anything else is unread.
    public static func line(see: String, app: String, lyric: String) -> String {
        guard known(see: see, app: app, lyric: lyric) else { return unread }
        let place = see == "Idle" ? "Nothing is playing" : "Something is playing"
        let drawn = lyric == "Shown" ? "the lyrics button is on the page" : "the lyrics button is hidden"
        return "\(place). The button says Open \(app), and \(drawn)."
    }

    public static func known(see: String, app: String, lyric: String) -> Bool {
        guard sees.contains(see), apps.contains(app), lyrics.contains(lyric) else { return false }
        if see == "Idle" { return lyric == "Shown" }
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

public struct MusicOpenDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Open with a hidden lyrics button while nothing plays draws Can't. Otherwise Open, then the three facts.
    public static func plan(see: String, app: String, lyric: String) -> MusicOpenDraw {
        guard MusicOpenAsk.known(see: see, app: app, lyric: lyric) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "App: \(app)", "Lyric: \(lyric)"])
    }

    /// The short line beside the bolt. The first beat says Open.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Open" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Open"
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

    private static func make(lines: [String]) -> MusicOpenDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Open"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return MusicOpenDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
