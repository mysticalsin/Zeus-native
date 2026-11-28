import Foundation

/// A spoken check of the notch shape, and the cards drawn while Zeus answers it.
///
/// The notch is closed, peeked, or open to a page. A peek can show one card.
/// Which page is open, and where the notch sits, stay their own asks. Nothing is opened or closed.
public enum NotchShapeAsk {
    public static let unread = "I can't read the notch."
    public static let shapes = ["Closed", "Peek", "Panel"]
    public static let faces = ["None", "Alert", "Ask", "Done", "Trouble", "Edit", "Work", "Recap", "Page"]

    /// True for a direct ask about the shape. Which tab is open is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "the", "notch", "open"], ["is", "the", "notch", "closed"],
             ["notch", "shape", "settings"], ["is", "the", "notch", "peeked"],
             ["how", "is", "the", "notch", "shape", "set"], ["is", "a", "notch", "card", "open"]:
            return true
        default:
            return false
        }
    }

    /// A closed notch has no card or an alert. A peek has one card or none. A panel is the page.
    public static func line(shape: String, face: String) -> String {
        guard known(shape: shape, face: face) else { return unread }
        switch (shape, face) {
        case ("Closed", "None"):
            return "The notch is closed."
        case ("Closed", "Alert"):
            return "The notch is closed, and an alert is waiting under it."
        case ("Peek", "None"):
            return "The notch is peeked, and no card is open."
        case ("Peek", "Ask"):
            return "The notch is peeked, and it is asking you."
        case ("Peek", "Done"):
            return "The notch is peeked, and an agent just finished."
        case ("Peek", "Trouble"):
            return "The notch is peeked, and an agent needs help."
        case ("Peek", "Edit"):
            return "The notch is peeked, and a change is waiting."
        case ("Peek", "Work"):
            return "The notch is peeked, and work is showing behind."
        case ("Peek", "Recap"):
            return "The notch is peeked, and a welcome back is showing."
        case ("Panel", "Page"):
            return "The notch is open to a page."
        default:
            return unread
        }
    }

    public static func known(shape: String, face: String) -> Bool {
        switch shape {
        case "Closed": return face == "None" || face == "Alert"
        case "Peek": return face != "Alert" && face != "Page" && faces.contains(face)
        case "Panel": return face == "Page"
        default: return false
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

public struct NotchShapeDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A face that does not belong on that shape draws Can't.
    public static func plan(shape: String, face: String) -> NotchShapeDraw {
        guard NotchShapeAsk.known(shape: shape, face: face) else { return make(lines: ["Can't"]) }
        return make(lines: ["Shape: \(shape)", "Face: \(face)"])
    }

    /// The short line beside the bolt. The first beat says Notch.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Notch" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Notch"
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

    private static func make(lines: [String]) -> NotchShapeDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Notch"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return NotchShapeDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
