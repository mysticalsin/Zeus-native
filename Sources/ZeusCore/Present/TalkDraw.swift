import Foundation
#if canImport(CoreFoundation)
import CoreFoundation
#endif

/// What a talk reply asks the screen to show: marks in screenshot pixels (top-left origin, as
/// `[POINT]`), each tied to the spoken sentence it appears with. Wire form, leading in the reply:
/// `[DRAW:{"s":1,"m":[{"k":"ring","x":412,"y":88,"r":24,"at":0}]}]`.
public struct TalkDraw: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    public enum Shape: Equatable, Sendable {
        case ring(center: Point, radius: Double)
        case arrow(from: Point, to: Point)
        case ink([Point])
        case card(origin: Point, text: String)
    }

    public struct Mark: Equatable, Sendable {
        public var shape: Shape
        /// 0-based index of the spoken sentence this mark appears with.
        public var at: Int
        public init(shape: Shape, at: Int) { self.shape = shape; self.at = at }
    }

    public static let maxMarks = 6
    public static let maxInkPoints = 24
    public static let maxTextCharacters = 60
    public static let maxSentenceIndex = 7
    public static let maxRingRadius = 200.0
    public static let minRingRadius = 4.0

    /// 1-based screen number, as the screenshot labels.
    public var screen: Int
    public var marks: [Mark]

    public init(screen: Int, marks: [Mark]) {
        self.screen = screen
        self.marks = marks
    }

    /// The tag body as a model would write it, keys sorted; `TalkDrawParser.parse` reads it back.
    public var json: String {
        func pair(_ p: Point) -> [Double] { [p.x, p.y] }
        let marks: [[String: Any]] = self.marks.map { mark in
            var object: [String: Any] = ["at": mark.at]
            switch mark.shape {
            case .ring(let center, let radius):
                object["k"] = "ring"; object["x"] = center.x; object["y"] = center.y; object["r"] = radius
            case .arrow(let from, let to):
                object["k"] = "arrow"; object["from"] = pair(from); object["to"] = pair(to)
            case .ink(let points):
                object["k"] = "ink"; object["pts"] = points.map(pair)
            case .card(let origin, let text):
                object["k"] = "card"; object["x"] = origin.x; object["y"] = origin.y; object["t"] = text
            }
            return object
        }
        let body: [String: Any] = ["s": screen, "m": marks]
        let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

public enum TalkDrawParser {
    /// Nil when the JSON is not an object, has no `m` array, or none of its marks is usable. Marks
    /// that are unknown or incomplete are dropped; the limits in `TalkDraw` are enforced here.
    public static func parse(_ json: String) -> TalkDraw? {
        guard let data = json.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rawMarks = root["m"] as? [Any] else { return nil }
        let screen = max(1, number(root["s"]).map { Int($0) } ?? 1)
        var marks: [TalkDraw.Mark] = []
        for raw in rawMarks {
            guard marks.count < TalkDraw.maxMarks else { break }
            if let object = raw as? [String: Any], let mark = mark(from: object) { marks.append(mark) }
        }
        return marks.isEmpty ? nil : TalkDraw(screen: screen, marks: marks)
    }

    private static func mark(from object: [String: Any]) -> TalkDraw.Mark? {
        let at = min(TalkDraw.maxSentenceIndex, max(0, number(object["at"]).map { Int($0) } ?? 0))
        switch object["k"] as? String {
        case "ring":
            guard let x = number(object["x"]), let y = number(object["y"]),
                  let r = number(object["r"]), r > 0 else { return nil }
            return .init(shape: .ring(center: .init(x: x, y: y), radius: min(TalkDraw.maxRingRadius, max(TalkDraw.minRingRadius, r))), at: at)
        case "arrow":
            guard let from = point(object["from"]), let to = point(object["to"]) else { return nil }
            return .init(shape: .arrow(from: from, to: to), at: at)
        case "ink":
            guard let raw = object["pts"] as? [Any] else { return nil }
            let points = raw.prefix(TalkDraw.maxInkPoints).compactMap(point)
            guard points.count >= 2 else { return nil }
            return .init(shape: .ink(points), at: at)
        case "card":
            guard let x = number(object["x"]), let y = number(object["y"]),
                  let raw = object["t"] as? String else { return nil }
            let text = String(TalkDrawCardTextBox.trimmedText(raw).prefix(TalkDraw.maxTextCharacters))
            guard !text.isEmpty else { return nil }
            return .init(shape: .card(origin: .init(x: x, y: y), text: text), at: at)
        default:
            return nil
        }
    }

    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        // A JSON boolean must not become a coordinate. On Darwin that boolean is a CFBoolean.
        // The same type-id test on Linux also rejects the number 1, and 1 is a real sentence
        // index, so the boolean test stays on Darwin and 1 survives everywhere else.
        #if canImport(Darwin)
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
        #else
        // JSON true/false use objCType "c". The integer 1 uses "i", so sentence index 1 stays.
        let code = String(cString: number.objCType)
        if code == "c" || code == "B" { return nil }
        #endif
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    private static func point(_ value: Any?) -> TalkDraw.Point? {
        guard let pair = value as? [Any], pair.count == 2, let x = number(pair[0]), let y = number(pair[1]) else { return nil }
        return .init(x: x, y: y)
    }
}

/// When a streamed talk drawing shows each sentence's marks.
///
/// Speech reveals a sentence when that sentence starts to play. With speech off, the same
/// sentence still appears as soon as the drawing exists. Sentences that were already handed
/// out when the drawing arrives are caught up, because their start will not come again.
public enum TalkDrawReveal {
    /// Without speech, the marks for a ready sentence appear once the drawing exists.
    /// Speech reveals from the speaker, so this stays nil.
    public static func sentenceReady(index: Int, speak: Bool, drawingReady: Bool) -> Int? {
        guard !speak, drawingReady, index >= 0 else { return nil }
        return index
    }

    /// Sentence indexes already handed out when the drawing starts.
    public static func catchUp(spokenSentences: Int) -> [Int] {
        guard spokenSentences > 0 else { return [] }
        return Array(0..<spokenSentences)
    }
}

/// The blank check for card text inside a talk-draw mark.
/// This type does not read a screen, a pointer, or a clock.
public enum TalkDrawCardTextBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespaces` and `CharacterSet.whitespacesAndNewlines` treat U+200B as blank, so card text is not asked of those sets.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedText(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }
}

/// The plate a talk-draw caption uses. The origin is the top-left of the plate, in screenshot pixels.
/// This type does not read a screen. `TalkDrawScene` turns the plate into a card, not a label.
public struct TalkDrawCardPlate: Equatable, Sendable {
    public var text: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    /// Always `card`. A caption is not laid out as a label beside an anchor.
    public var kind: String

    public init(text: String, x: Double, y: Double, width: Double, height: Double, kind: String = "card") {
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.kind = kind
    }
}

public enum TalkDrawCardPlateBuilder {
    /// Heading on the first line, the words being spoken on the next, inside the card text limit.
    /// A heading that already is the caption is not repeated.
    public static func text(heading: String, caption: String) -> String {
        let spoken = String(caption.prefix(TalkDraw.maxTextCharacters))
        let head = heading.split(whereSeparator: \.isNewline).first.map {
            String($0).trimmingCharacters(in: .whitespaces)
        } ?? ""
        if head.isEmpty || head == spoken || spoken.hasPrefix(head) { return spoken }
        let joined = head + "\n" + spoken
        if joined.count <= TalkDraw.maxTextCharacters { return joined }
        return spoken
    }

    /// One line is a short plate. Two lines leave room for the heading and the spoken caption.
    public static func size(text: String) -> (width: Double, height: Double) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let longest = lines.map(\.count).max() ?? 0
        let width = min(280, max(96, Double(longest) * 7.2 + 28))
        let height = lines.count > 1 ? 58.0 : 36.0
        return (width, height)
    }

    /// Clamps the plate so the whole card stays inside the image. A non-finite edge becomes zero.
    public static func plate(origin: TalkDraw.Point, text: String, imageWidth: Double, imageHeight: Double) -> TalkDrawCardPlate {
        let size = size(text: text)
        let width = imageWidth.isFinite ? max(0, imageWidth) : 0
        let height = imageHeight.isFinite ? max(0, imageHeight) : 0
        let rawX = origin.x.isFinite ? origin.x : 0
        let rawY = origin.y.isFinite ? origin.y : 0
        let maxX = max(0, width - size.width)
        let maxY = max(0, height - size.height)
        return TalkDrawCardPlate(
            text: text,
            x: min(max(0, rawX), maxX),
            y: min(max(0, rawY), maxY),
            width: min(size.width, max(width, 1)),
            height: min(size.height, max(height, 1))
        )
    }
}

/// Which titles stay on the Zeus command bar for a query the caller already typed.
///
/// The bar already has its titles. This type does not run a command, open a screen, or read a clock.
public enum CommandBarFilter {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a title is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Trimmed titles that contain the trimmed query, in the caller's order.
    /// An empty query keeps every title that still has text. A title that is empty after the trim is left off.
    public static func shown(titles: [String], query: String) -> [String] {
        let needle = folded(trimmedText(query))
        return titles.compactMap { title in
            let trimmed = trimmedText(title)
            guard !trimmed.isEmpty else { return nil }
            guard needle.isEmpty || folded(trimmed).contains(needle) else { return nil }
            return trimmed
        }
    }

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedText(_ text: String) -> String {
        let scalars = text.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// ASCII A-Z only. Every other scalar, including U+200B, U+000B, and U+3000, stays as it is.
    private static func folded(_ text: String) -> String {
        let scalars = text.unicodeScalars.map { scalar -> Unicode.Scalar in
            guard scalar.value >= 65, scalar.value <= 90 else { return scalar }
            return Unicode.Scalar(scalar.value + 32)!
        }
        return String(String.UnicodeScalarView(scalars))
    }
}

/// The blank check for `ScreenAwareness.isScreenQuestion`.
/// This type does not read a clock, a socket, a microphone, or a stored setting.
public enum ScreenAwarenessQuestionBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a question is not asked of that set.
    /// A punctuation mark is still dropped. U+200B, U+000B, and U+3000 are not punctuation.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Lowercased, then leading and trailing blanks and punctuation.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    public static func trimmedQuestion(_ raw: String) -> String {
        let scalars = raw.lowercased().unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, drops(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if drops(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    private static func drops(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == "\u{200B}" || scalar == "\u{000B}" || scalar == "\u{3000}" {
            return false
        }
        return blankScalars.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar)
    }
}
