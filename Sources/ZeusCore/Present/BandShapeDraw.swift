import Foundation

/// A spoken check of the saved equaliser shapes, and the cards drawn while Zeus answers it.
///
/// An empty or unreadable book hides the shape. Otherwise every saved app shares one preset,
/// a custom shape, or the shapes are mixed, and the volumes are full, turned down, or split.
/// App names stay unspoken. Nothing is tapped or changed.
public enum BandShapeAsk {
    public static let unread = "I can't read the saved equaliser shapes."
    public static let books = ["Empty", "Unread", "Ready"]
    public static let faces = ["Hidden", "Flat", "Bass", "LessBass", "Treble", "LessTreble", "Voice", "Fuller", "Small", "Custom", "Mixed"]
    public static let louds = ["Hidden", "Full", "Cut", "Split"]

    /// True for a direct ask about the saved shapes. The live equaliser and the switch are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["which", "equaliser", "preset", "is", "saved"], ["are", "the", "saved", "equaliser", "volumes", "full"],
             ["equaliser", "shape", "settings"], ["how", "is", "the", "saved", "equaliser", "shape", "set"],
             ["are", "the", "saved", "equaliser", "shapes", "mixed"], ["is", "the", "saved", "equaliser", "flat"]:
            return true
        default:
            return false
        }
    }

    /// A book the card can show uses that sentence. Anything else is unread.
    public static func line(book: String, face: String, loud: String) -> String {
        guard known(book: book, face: face, loud: loud) else { return unread }
        switch book {
        case "Unread":
            return "The saved equaliser shapes could not be read."
        case "Empty":
            return "No apps are saved, so there is no equaliser shape."
        default:
            return "\(faceLine(face)), and \(loudLine(loud))."
        }
    }

    public static func known(book: String, face: String, loud: String) -> Bool {
        guard books.contains(book), faces.contains(face), louds.contains(loud) else { return false }
        if book == "Empty" || book == "Unread" { return face == "Hidden" && loud == "Hidden" }
        return face != "Hidden" && loud != "Hidden"
    }

    private static func faceLine(_ face: String) -> String {
        switch face {
        case "Flat": "Every saved app is flat"
        case "Bass": "Every saved app is more bass"
        case "LessBass": "Every saved app is less bass"
        case "Treble": "Every saved app is more treble"
        case "LessTreble": "Every saved app is less treble"
        case "Voice": "Every saved app is a clear voice"
        case "Fuller": "Every saved app is a fuller sound"
        case "Small": "Every saved app is small speakers"
        case "Custom": "Every saved app has a custom shape"
        default: "The saved equaliser shapes are mixed"
        }
    }

    private static func loudLine(_ loud: String) -> String {
        switch loud {
        case "Full": "the volume is full"
        case "Cut": "the volume is turned down"
        default: "the volumes are split"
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

public struct BandShapeDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A preset on an empty book draws Can't. Otherwise Shape, then the three facts.
    public static func plan(book: String, face: String, loud: String) -> BandShapeDraw {
        guard BandShapeAsk.known(book: book, face: face, loud: loud) else { return make(lines: ["Can't"]) }
        return make(lines: ["Book: \(book)", "Face: \(face)", "Loud: \(loud)"])
    }

    /// The short line beside the bolt. The first beat says Shape.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Shape" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Shape"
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

    private static func make(lines: [String]) -> BandShapeDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Shape"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BandShapeDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
