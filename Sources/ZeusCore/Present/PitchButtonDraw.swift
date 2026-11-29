import Foundation

/// A spoken check of the system audio button, and the cards drawn while Zeus answers it.
///
/// The button says Allow until system audio has been asked.
/// After a refusal it says Open System Settings. Once allowed, the button is hidden.
/// The waves style sits beside it. Nothing is asked, and the spectrum is not started.
public enum PitchButtonAsk {
    public static let unread = "I can't read the system audio button."
    public static let faces = ["Away", "Allow", "Settings", "Hidden"]
    public static let styles = ["Away"] + WavesSetupAsk.styles

    /// Pairs the appearance page can actually draw. A closed page hides the button.
    private static let pairs: Set<String> = {
        var pairs: Set<String> = ["Away|Away"]
        for style in WavesSetupAsk.styles {
            pairs.insert("Allow|\(style)")
            pairs.insert("Settings|\(style)")
            pairs.insert("Hidden|\(style)")
        }
        return pairs
    }()

    /// True for a direct ask about that button. The waves setup and the music lights stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "system", "audio", "button", "say"],
             ["does", "the", "system", "audio", "button", "say", "allow"],
             ["system", "audio", "button", "settings"],
             ["how", "is", "the", "system", "audio", "button", "set"],
             ["does", "the", "system", "audio", "button", "say", "open", "system", "settings"],
             ["is", "the", "system", "audio", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the page can show uses that sentence. Anything else is unread.
    public static func line(face: String, style: String) -> String {
        guard known(face: face, style: style) else { return unread }
        if face == "Away" { return "The system audio button is not on this page." }
        let button: String
        switch face {
        case "Allow": button = "The button says Allow"
        case "Settings": button = "The button says Open System Settings"
        default: button = "System audio is allowed, so the button is hidden"
        }
        return "\(button). The waves are \(style)."
    }

    public static func known(face: String, style: String) -> Bool {
        pairs.contains("\(face)|\(style)")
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

public struct PitchButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Pitch, then the two facts.
    public static func plan(face: String, style: String) -> PitchButtonDraw {
        guard PitchButtonAsk.known(face: face, style: style) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Style: \(style)"])
    }

    /// The short line beside the bolt. The first beat says Pitch.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Pitch" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Pitch"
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

    private static func make(lines: [String]) -> PitchButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Pitch"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PitchButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
