import Foundation

/// A spoken check of the voice design buttons, and the cards drawn while Zeus answers it.
///
/// With no ElevenLabs key, the buttons are hidden. Otherwise the button says Create Zeus voice,
/// Design, or Again, or it is working. Play or Stop appears only while a preview is on the page.
/// The key and the voice stay unspoken. Nothing is designed or played.
public enum VoiceDesignAsk {
    public static let unread = "I can't read the voice design button."
    public static let faces = ["Away", "Busy", "Create", "Design", "Again"]
    public static let hears = ["Hidden", "Play", "Stop"]

    /// True for a direct ask about those buttons. The saved keys and the speaking voice stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "voice", "design", "button", "say"], ["does", "the", "voice", "design", "button", "say", "again"],
             ["voice", "design", "button", "settings"], ["how", "is", "the", "voice", "design", "button", "set"],
             ["is", "play", "on", "a", "voice", "preview"], ["is", "the", "voice", "design", "button", "working"]:
            return true
        default:
            return false
        }
    }

    /// A button pair the voice page can show uses that sentence. Anything else is unread.
    public static func line(face: String, hear: String) -> String {
        guard known(face: face, hear: hear) else { return unread }
        switch (face, hear) {
        case ("Away", _):
            return "The voice design button is hidden."
        case ("Create", _):
            return "The voice design button says Create Zeus voice."
        case ("Design", _):
            return "The voice design button says Design."
        case ("Again", "Stop"):
            return "The voice design button says Again, and Stop is on a preview."
        case ("Again", _):
            return "The voice design button says Again, and Play is on a preview."
        case ("Busy", "Stop"):
            return "The voice design button is working, and Stop is on a preview."
        case ("Busy", "Play"):
            return "The voice design button is working, and Play is on a preview."
        default:
            return "The voice design button is working, and Play is hidden."
        }
    }

    public static func known(face: String, hear: String) -> Bool {
        guard faces.contains(face), hears.contains(hear) else { return false }
        switch face {
        case "Away", "Create", "Design": return hear == "Hidden"
        case "Again": return hear == "Play" || hear == "Stop"
        default: return true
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

public struct VoiceDesignDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Play before a preview draws Can't. Otherwise Design, then the two facts.
    public static func plan(face: String, hear: String) -> VoiceDesignDraw {
        guard VoiceDesignAsk.known(face: face, hear: hear) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Hear: \(hear)"])
    }

    /// The short line beside the bolt. The first beat says Design.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Design" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Design"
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

    private static func make(lines: [String]) -> VoiceDesignDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Design"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return VoiceDesignDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
