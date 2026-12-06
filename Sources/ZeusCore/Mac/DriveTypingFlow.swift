import Foundation

/// The same delayed keyboard sequence used by Drive's targeted typing and AXValue fallback.
/// Every irreversible emission rechecks ownership and focus, including the Select All that precedes
/// replacement. The injected steps let interruption be tested without native input or Accessibility.
@MainActor
public enum DriveTypingFlow {
    public enum Outcome: Equatable, Sendable {
        case typed
        case interrupted(piecesTyped: Int)
    }

    public static func run(
        chunks: [String],
        replacing: Bool,
        mayEmit: () -> Bool,
        sleep: (Int) async -> Void,
        selectAll: () -> Void,
        delete: () -> Void,
        type: (String) -> Void
    ) async -> Outcome {
        await sleep(150)
        guard mayEmit() else { return .interrupted(piecesTyped: 0) }
        if replacing {
            selectAll()
            if chunks.isEmpty {
                guard mayEmit() else { return .interrupted(piecesTyped: 0) }
                delete()
            }
        }
        var typed = 0
        for chunk in chunks {
            guard mayEmit(), TypePieceSafety.admits(chunk) else { return .interrupted(piecesTyped: typed) }
            type(chunk)
            typed += 1
            await sleep(12)
        }
        return .typed
    }

    /// Words for a run that already finished. The field text is not an argument.
    /// A run that never started stays quiet.
    public nonisolated static func typingReadout(started: Bool, outcome: Outcome, note: String = "") -> String {
        DriveTypingReadout.title(started: started, outcome: outcome, note: note)
    }
}

/// One keyboard piece. macOS drops a chunk past 20 UTF-16 units. A null or a line break is not a piece:
/// line breaks are their own Return press, and a null must not be typed into the field.
public enum TypePieceSafety {
    public static let maxUnits = 20

    public static func admits(_ text: String) -> Bool {
        guard !text.isEmpty, text.utf16.count <= maxUnits else { return false }
        for scalar in text.unicodeScalars {
            if scalar == "\u{0000}" || scalar == "\n" || scalar == "\r" { return false }
        }
        return true
    }
}

/// Tags only Zeus's own CGEvents; an untagged event gives control back to the person.
public enum DriveInputAttribution {
    public static let eventTag: Int64 = 0x5A45555344525645
    public static func isOwnEvent(userData: Int64?) -> Bool { userData == eventTag }
}

/// Words for a Drive typing run that already finished.
///
/// A run that never started stays quiet. A stop before any piece speaks first, then a stop
/// after pieces, then a run that finished. The field text is not an argument. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum DriveTypingReadout {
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

    /// Empty when the run never started. Otherwise the ending, then the trimmed note when it is not empty.
    public static func title(started: Bool, outcome: DriveTypingFlow.Outcome, note: String) -> String {
        guard started else { return "" }
        let head: String
        switch outcome {
        case .typed:
            head = "Typed"
        case .interrupted(let pieces) where pieces > 0:
            head = "Interrupted"
        case .interrupted:
            head = "Stopped"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
