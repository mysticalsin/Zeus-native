import Foundation

/// What one Command or talk press should do with the voice permission it sees.
///
/// A press that already arrived can start, ask, or degrade. Asking is not a finished
/// turn: `recover` starts it only when the answer is ready and the key is still down.
/// A denial does not start a turn and does not ask again.
public enum CommandHotkeyAccess {
    public enum Voice: Equatable, Sendable {
        case ready
        case needsPrompt
        case denied
    }

    public enum Step: Equatable, Sendable {
        case start
        case ask
        case degradeVoice
        case wait
    }

    public static func press(voice: Voice) -> Step {
        switch voice {
        case .ready: .start
        case .needsPrompt: .ask
        case .denied: .degradeVoice
        }
    }

    /// After the prompt. A ready answer starts the turn only while the key is still held.
    /// Denied stays denied. A key that came up waits for the next press.
    public static func recover(voice: Voice, keyStillDown: Bool) -> Step {
        switch voice {
        case .ready: keyStillDown ? .start : .wait
        case .needsPrompt: .wait
        case .denied: .degradeVoice
        }
    }

    /// Words for a press the access check already decided. The key name is not an argument.
    /// A press that waits stays quiet, the same wait `recover` returns when the key came up.
    public static func pressReadout(voice: Voice, note: String = "") -> String {
        CommandPressReadout.title(step: press(voice: voice), note: note)
    }

    /// Words after the prompt. A key that came up stays quiet. A denial still speaks.
    public static func recoverReadout(voice: Voice, keyStillDown: Bool, note: String = "") -> String {
        CommandPressReadout.title(step: recover(voice: voice, keyStillDown: keyStillDown), note: note)
    }
}

/// Arms global key monitors once Accessibility or Input Monitoring is on.
///
/// Missing access announces once and does not arm. A later grant arms the monitors and
/// clears a press that got stuck while no events could arrive. A second grant does not
/// arm again.
public struct KeyListenRecovery: Equatable, Sendable {
    public private(set) var armed = false
    public private(set) var announcedMissing = false

    public init() {}

    public enum Event: Equatable, Sendable {
        case start(granted: Bool)
        case granted
    }

    public enum Effect: Equatable, Sendable {
        case armMonitors
        case announceMissing
        case clearStuckPress
    }

    /// Talk, type, and dictate share `VoiceInputSeam.hotkey`. This only remembers
    /// whether the announcement was made and whether the monitors are armed.
    public mutating func send(_ event: Event) -> [Effect] {
        let opening: Bool
        let granted: Bool
        switch event {
        case .start(let isGranted):
            opening = true
            granted = isGranted
        case .granted:
            opening = false
            granted = true
        }
        let effects = VoiceInputSeam.hotkey(
            .talk, opening: opening, announcedMissing: announcedMissing, armed: armed, keysGranted: granted)
        if effects.contains(.announceMissing) { announcedMissing = true }
        if effects.contains(.armMonitors) { armed = true }
        return effects
    }
}

/// The generation `injectDictationFile` must keep so the latency lines can flush.
/// Zero is unset. `noteDelivered` refuses it, so the lines never appear.
public enum DictateFileTrace {
    public static func keep(_ noted: Int) -> Int { noted > 0 ? noted : 0 }
}

/// Words for one Command or talk press.
///
/// A press that waits stays quiet. Asking speaks Ask. A ready press speaks Listening.
/// A denial speaks Voice off and does not ask again. The key name is not an argument.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum CommandPressReadout {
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

    /// Empty when the press waits. Otherwise the step, then the trimmed note when it is not empty.
    public static func title(step: CommandHotkeyAccess.Step, note: String) -> String {
        let head: String
        switch step {
        case .wait:
            return ""
        case .start:
            head = "Listening"
        case .ask:
            head = "Ask"
        case .degradeVoice:
            head = "Voice off"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
