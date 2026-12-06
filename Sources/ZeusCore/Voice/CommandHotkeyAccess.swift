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
/// arm again. Clearing that stuck press is not a release of a voice hold the prompt
/// just opened: `HotkeyPermissionPass.releasesRecoveredHold` is what the monitor applies.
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

    public mutating func send(_ event: Event) -> [Effect] {
        switch event {
        case .start(let granted):
            if granted { return arm() }
            guard !announcedMissing else { return [] }
            announcedMissing = true
            return [.announceMissing]
        case .granted:
            return arm(clearingStuckPress: true)
        }
    }

    private mutating func arm(clearingStuckPress: Bool = false) -> [Effect] {
        guard !armed else { return [] }
        armed = true
        var effects: [Effect] = [.armMonitors]
        if clearingStuckPress { effects.append(.clearStuckPress) }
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

/// Second pass for a talk press that has to ask for the microphone.
///
/// Pass 1 answers one press. This pass keeps one prompt for every press that arrives
/// while that prompt is up, and only the latest of those presses may start when the
/// answer arrives. A second call with the same answer does not start again. A press
/// that already found the microphone ready owns the turn, and the older answer stays quiet.
///
/// A key-listen grant still clears a press the machine got stuck on. It does not release
/// a hold this answer opened. Sleep and wake do.
public struct HotkeyPermissionPass: Equatable, Sendable {
    public enum Effect: Equatable, Sendable {
        /// Raise the microphone prompt. A later press while it is up does not ask again.
        case ask
        /// A prompt is already up. This press is the one the answer belongs to.
        case joined
        /// Start listening. `recovered` is a hold the key machine does not own.
        case start(recovered: Bool)
        /// Voice was refused. Do not start and do not ask.
        case degrade
        /// Nothing starts. `hint` is the line that says to hold the key again.
        case wait(hint: Bool)
        /// This answer is not the current press. Leave that press alone.
        case superseded
    }

    public enum HoldRelease: Equatable, Sendable {
        /// Accessibility or Input Monitoring just armed the global monitors.
        case keyGrant
        /// Sleep or wake. An open hold ends.
        case sleepOrWake
    }

    private var generation: UInt64 = 0
    /// The press the in-flight prompt belongs to. Nil when nothing is asking.
    private var asking: UInt64?
    /// The token `recover` may redeem once. A newer ready press clears it.
    private var answerToken: UInt64?
    /// The generation whose release the monitor still owes. Nil when it does not.
    private var recovered: UInt64?

    public init() {}

    public var isAsking: Bool { asking != nil }
    public var hasRecoveredHold: Bool { recovered != nil }

    public mutating func press(voice: CommandHotkeyAccess.Voice) -> Effect {
        generation &+= 1
        let mine = generation
        switch CommandHotkeyAccess.press(voice: voice) {
        case .start:
            asking = nil
            answerToken = nil
            recovered = nil
            return .start(recovered: false)
        case .ask:
            let already = asking != nil
            asking = mine
            answerToken = mine
            recovered = nil
            return already ? .joined : .ask
        case .degradeVoice:
            return .degrade
        case .wait:
            return .wait(hint: false)
        }
    }

    /// The prompt returned. The first call redeems the latest press. A second call,
    /// or an answer whose press was replaced by a ready one, does nothing.
    public mutating func recover(voice: CommandHotkeyAccess.Voice, keyStillDown: Bool) -> Effect {
        guard let token = answerToken else { return .superseded }
        answerToken = nil
        guard token == generation else {
            asking = nil
            return .superseded
        }
        asking = nil
        switch CommandHotkeyAccess.recover(voice: voice, keyStillDown: keyStillDown) {
        case .start:
            recovered = token
            return .start(recovered: true)
        case .degradeVoice:
            return .degrade
        case .wait, .ask:
            return .wait(hint: voice == .ready)
        }
    }

    /// The microphone did not start. A later release is not owed.
    public mutating func cancelRecovered() {
        recovered = nil
    }

    /// A key-listen grant clears a stuck machine press and leaves a recovered voice hold up.
    /// Sleep and wake release that hold.
    public static func releasesRecoveredHold(_ reason: HoldRelease) -> Bool {
        switch reason {
        case .keyGrant: false
        case .sleepOrWake: true
        }
    }
}
