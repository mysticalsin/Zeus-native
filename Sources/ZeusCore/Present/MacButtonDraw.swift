import Foundation

/// A spoken check of the local model buttons, and the cards drawn while Zeus answers it.
///
/// Ollama and LM Studio each say Install or Start, or the row is working, or the button is hidden
/// while that server is already running. Check again sits beside each one. Nothing is installed or started.
public enum MacButtonAsk {
    public static let unread = "I can't read the local model button."
    public static let faces = ["Away", "Install", "Start", "Live", "Busy"]

    /// True for a direct ask about those buttons. ChatGPT, Grok, and Claude stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "local", "model", "button", "say"],
             ["does", "the", "ollama", "button", "say", "start"],
             ["local", "model", "button", "settings"],
             ["how", "is", "the", "local", "model", "button", "set"],
             ["does", "the", "lm", "studio", "button", "say", "install"],
             ["is", "the", "local", "model", "button", "working"]:
            return true
        default:
            return false
        }
    }

    /// A pair the card can show uses that sentence. Anything else is unread.
    public static func line(ollama: String, studio: String) -> String {
        guard known(ollama: ollama, studio: studio) else { return unread }
        if ollama == "Away" { return "The local model buttons are hidden." }
        let first = clause("Ollama", ollama)
        let head = first.prefix(1).uppercased() + first.dropFirst()
        return "\(head), and \(clause("LM Studio", studio)). Check again is beside each."
    }

    public static func known(ollama: String, studio: String) -> Bool {
        if ollama == "Away" || studio == "Away" { return ollama == "Away" && studio == "Away" }
        return faces.contains(ollama) && faces.contains(studio)
    }

    private static func clause(_ name: String, _ face: String) -> String {
        switch face {
        case "Busy": "the \(name) button is working"
        case "Install": "the \(name) button says Install"
        case "Start": "the \(name) button says Start"
        default: "the \(name) button is hidden"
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

public struct MacButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Mac, then the two facts.
    public static func plan(ollama: String, studio: String) -> MacButtonDraw {
        guard MacButtonAsk.known(ollama: ollama, studio: studio) else { return make(lines: ["Can't"]) }
        return make(lines: ["Ollama: \(ollama)", "Studio: \(studio)"])
    }

    /// The short line beside the bolt. The first beat says Mac.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Mac" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Mac"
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

    private static func make(lines: [String]) -> MacButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Mac"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return MacButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
