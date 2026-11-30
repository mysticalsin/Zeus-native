import Foundation

/// Who is using the microphone input while Zeus records, as a pure state machine.
///
/// Rules:
/// - Zeus holds the input only between `.zeusStarted` and `.zeusStopped`; `.zeusStopped` always releases it.
/// - Another app using the microphone never takes it away from Zeus: macOS shares the input between apps.
/// - Nothing latches. `.otherApp(active: false)` clears the shared state at once, and a new recording starts
///   from what the latest reading says, never from what an earlier recording saw.
/// - A default input device change rebuilds Zeus's input only while Zeus holds it.
public struct MicInputOwnership: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case released
        case listening
    }

    public enum Event: Equatable, Sendable {
        case zeusStarted
        case zeusStopped
        /// The latest reading of whether any other app is capturing the microphone.
        case otherApp(active: Bool)
        /// The default input device (or its format) changed.
        case defaultInputChanged
    }

    public enum Effect: Equatable, Sendable {
        case openInput
        case closeInput
        case reopenInput
        /// Whether the microphone is now shared with another app (reported on change only).
        case sharedChanged(Bool)
    }

    public private(set) var phase: Phase = .released
    public private(set) var otherAppActive = false

    public init() {}

    /// Zeus records the person's microphone whenever it is listening, whoever else uses the input.
    public var recordsMicrophone: Bool { phase == .listening }

    /// Zeus is listening and another app is using the microphone at the same time.
    public var shared: Bool { phase == .listening && otherAppActive }

    /// Words for who holds the microphone. An app name is not an argument.
    /// A released input stays quiet, the same rule `recordsMicrophone` uses.
    public func ownershipReadout(note: String = "") -> String {
        MicInputOwnershipReadout.title(listening: recordsMicrophone, shared: shared, note: note)
    }

    public mutating func apply(_ event: Event) -> [Effect] {
        let wasShared = shared
        var effects: [Effect] = []
        switch event {
        case .zeusStarted:
            if phase == .released {
                phase = .listening
                effects.append(.openInput)
            }
        case .zeusStopped:
            if phase == .listening {
                phase = .released
                effects.append(.closeInput)
            }
        case .otherApp(let active):
            otherAppActive = active
        case .defaultInputChanged:
            if phase == .listening { effects.append(.reopenInput) }
        }
        if shared != wasShared { effects.append(.sharedChanged(shared)) }
        return effects
    }
}

/// Words for who holds the microphone while Zeus records.
///
/// A released input stays quiet. Listening speaks first. A shared input speaks next.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum MicInputOwnershipReadout {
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

    /// Empty when Zeus is not listening. Otherwise Listening or Shared, then the trimmed note when it is not empty.
    public static func title(listening: Bool, shared: Bool, note: String) -> String {
        guard listening else { return "" }
        let head = shared ? "Shared" : "Listening"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
