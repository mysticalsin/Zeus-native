import Foundation

/// What the spark and the voice do for one browser-agent step.
///
/// The notch card already names the step. A real step is also spoken, and the spark keeps a
/// short line while that step runs. Looking at the page is shown, not spoken. Waiting for
/// approval is shown as "Needs you" and is not spoken again, because the approval card already speaks.
public struct BrowserAgentStepBeat: Equatable, Sendable {
    public static let boltLimit = 40

    public var spoken: String?
    public var bolt: String

    public init(spoken: String?, bolt: String) {
        self.spoken = spoken
        self.bolt = bolt
    }

    public enum Kind: Equatable, Sendable {
        case look
        case waiting
        case step
    }

    public static func kind(of action: String) -> Kind {
        let text = BrowserAgentStepKindBox.trimmedAction(action)
        if text.isEmpty || text == "Looking at the page" { return .look }
        if text.hasPrefix("Waiting for your OK") { return .waiting }
        return .step
    }

    public static func make(step: Int, maxSteps: Int, action: String) -> BrowserAgentStepBeat {
        switch kind(of: action) {
        case .look:
            let text = BrowserAgentStepLookBox.trimmedLook(action)
            return BrowserAgentStepBeat(spoken: nil, bolt: text.isEmpty ? "Here" : "Looking")
        case .waiting:
            return BrowserAgentStepBeat(spoken: nil, bolt: "Needs you")
        case .step:
            let number = max(step, 1)
            let total = max(maxSteps, number)
            return BrowserAgentStepBeat(spoken: "Step \(number) of \(total). \(sentence(action))", bolt: boltLine(action))
        }
    }

    /// Words for a step `kind` already classified. Looking stays quiet, the same gate `make` uses
    /// when it does not speak. Waiting speaks Needs you. A real step speaks Step.
    /// The action text is not spoken.
    public static func beatReadout(action: String, note: String = "") -> String {
        BrowserStepReadout.title(action: action, note: note)
    }

    private static func sentence(_ action: String) -> String {
        let trimmed = BrowserAgentStepSentenceBox.trimmedSentence(action)
        guard let last = trimmed.last else { return trimmed }
        if last == "." || last == "?" || last == "!" { return trimmed }
        return trimmed + "."
    }

    /// One spark line, at most 40 characters, cut on a word when the action is longer.
    private static func boltLine(_ raw: String) -> String {
        var current = ""
        for word in raw.split(whereSeparator: \.isWhitespace) {
            let piece = String(word)
            let next = current.isEmpty ? piece : current + " " + piece
            if next.count > boltLimit { break }
            current = next
        }
        let line = BrowserAgentStepBoltLineBox.trimmedLine(current)
        if !line.isEmpty { return line }
        let trimmed = BrowserAgentStepBoltRawBox.trimmedRaw(raw)
        if trimmed.isEmpty { return "Here" }
        return String(trimmed.prefix(boltLimit))
    }
}

/// The blank check for a browser-agent step kind.
/// This type does not open a page, a socket, or a file.
public enum BrowserAgentStepKindBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a step action is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedAction(_ raw: String) -> String {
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

/// The blank check for a browser-agent step that is only a look.
/// This type does not open a page, a socket, or a file.
public enum BrowserAgentStepLookBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a look action is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedLook(_ raw: String) -> String {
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

/// The blank check for the spoken sentence of one browser-agent step.
/// This type does not speak, open a page, or read a file.
public enum BrowserAgentStepSentenceBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a step sentence is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedSentence(_ raw: String) -> String {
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

/// The blank check for the assembled spark line inside `BrowserAgentStepBeat.boltLine`.
/// This type does not speak, open a page, or read a file.
public enum BrowserAgentStepBoltLineBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a spark line is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedLine(_ raw: String) -> String {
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

/// The blank check for the fallback trim of `raw` inside `BrowserAgentStepBeat.boltLine`.
/// This type does not speak, open a page, or read a file.
public enum BrowserAgentStepBoltRawBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a fallback line is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedRaw(_ raw: String) -> String {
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

/// Words for a browser step the beat already classified.
///
/// Looking stays quiet. Waiting speaks first. A real step speaks Step.
/// The action text is not spoken. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum BrowserStepReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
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

    /// Empty when the step is only a look. Otherwise the short word, then the trimmed note when it is not empty.
    public static func title(action: String, note: String) -> String {
        let head: String
        switch BrowserAgentStepBeat.kind(of: action) {
        case .look:
            return ""
        case .waiting:
            head = "Needs you"
        case .step:
            head = "Step"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
