import Foundation

/// A spoken check of the shelf send controls, and the cards drawn while Zeus answers it.
///
/// An empty shelf hides them. A shelf of only stacks keeps them off the file row. A loose file
/// has AirDrop, or Fling to with AirDrop inside it, and Transcribe when that file is media.
/// Names stay unspoken. Nothing is sent or transcribed.
public enum ShelfSendAsk {
    public static let unread = "I can't read the shelf send buttons."
    public static let faces = ["Empty", "Stacks", "Files"]
    public static let sends = ["Hidden", "Air", "Fling"]
    public static let hears = ["Hidden", "Off", "On"]

    /// True for a direct ask about those buttons. Media counts and the drop well are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "airdrop", "on", "the", "shelf"], ["is", "fling", "to", "on", "the", "shelf"],
             ["shelf", "send", "button", "settings"], ["how", "is", "the", "shelf", "send", "button", "set"],
             ["is", "the", "shelf", "empty", "for", "sending"], ["is", "transcribe", "on", "a", "shelf", "file"]:
            return true
        default:
            return false
        }
    }

    /// A send row the shelf can draw uses that sentence. Anything else is unread.
    public static func line(face: String, send: String, hear: String) -> String {
        guard known(face: face, send: send, hear: hear) else { return unread }
        if face == "Empty" { return "The shelf is empty, so send and transcribe are hidden." }
        if face == "Stacks" { return "The shelf is only stacks, so send and transcribe are not on a file." }
        let hand = send == "Fling" ? "Each file has Fling to, with AirDrop inside it" : "Each file has AirDrop"
        let ear = hear == "On" ? "Transcribe is on a media file" : "Transcribe is hidden"
        return "\(hand), and \(ear)."
    }

    public static func known(face: String, send: String, hear: String) -> Bool {
        guard faces.contains(face), sends.contains(send), hears.contains(hear) else { return false }
        if face == "Empty" || face == "Stacks" { return send == "Hidden" && hear == "Hidden" }
        return (send == "Air" || send == "Fling") && (hear == "Off" || hear == "On")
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

public struct ShelfSendDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Send on an empty shelf with a filled button draws Can't. Otherwise Send, then the three facts.
    public static func plan(face: String, send: String, hear: String) -> ShelfSendDraw {
        guard ShelfSendAsk.known(face: face, send: send, hear: hear) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Send: \(send)", "Hear: \(hear)"])
    }

    /// The short line beside the bolt. The first beat says Send.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Send" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Send"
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

    private static func make(lines: [String]) -> ShelfSendDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Send"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ShelfSendDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
