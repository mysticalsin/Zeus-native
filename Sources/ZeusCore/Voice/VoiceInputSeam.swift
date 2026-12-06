import Foundation

/// Talk, type, and dictate.
///
/// Talk is a conversation hold. Dictate is a dictation hold. Type writes the
/// words that hold already produced. The three lanes ask one seam.
public enum VoiceInputLane: String, Equatable, Sendable {
    case talk
    case type
    case dictate

    public var title: String {
        switch self {
        case .talk: "Talk"
        case .type: "Type"
        case .dictate: "Dictate"
        }
    }
}

/// The grants one press can see. No clock, no prompt, and no keyboard.
public struct VoiceInputPicture: Equatable, Sendable {
    public var microphone: CommandHotkeyAccess.Voice
    public var speech: CommandHotkeyAccess.Voice
    /// A ready local engine lets dictate ignore speech recognition. Talk never does.
    public var localSpeech: Bool
    /// Accessibility or Input Monitoring. Global hotkeys stay dark without it.
    public var keysGranted: Bool
    /// Accessibility. Type cannot write into another app without it.
    public var canType: Bool
    public var keyStillDown: Bool
    public var turnCurrent: Bool
    public var fieldWritable: Bool

    public init(
        microphone: CommandHotkeyAccess.Voice = .ready,
        speech: CommandHotkeyAccess.Voice = .ready,
        localSpeech: Bool = false,
        keysGranted: Bool = false,
        canType: Bool = false,
        keyStillDown: Bool = false,
        turnCurrent: Bool = false,
        fieldWritable: Bool = false
    ) {
        self.microphone = microphone
        self.speech = speech
        self.localSpeech = localSpeech
        self.keysGranted = keysGranted
        self.canType = canType
        self.keyStillDown = keyStillDown
        self.turnCurrent = turnCurrent
        self.fieldWritable = fieldWritable
    }
}

/// The shared permission and hotkey decision for talk, type, and dictate.
///
/// A missing keyboard grant announces once and does not arm the global monitors.
/// A later grant arms them once and clears a press that got stuck. Talk and
/// dictate then share the voice rule: ready starts, undecided asks, denied
/// does not start and does not ask again. A prompt that becomes ready starts
/// the turn only while the key is still down. Dictate on a ready local engine
/// follows the microphone alone. Type does not open a microphone. It writes
/// the focused field only when Accessibility is on, the turn is still current,
/// and the field can take the words. Otherwise the words stay on the clipboard,
/// which is not an insertion.
public enum VoiceInputSeam {
    public enum Press: Equatable, Sendable {
        case start
        case ask
        case degradeVoice
        case wait
        case announceKeys
        /// Type only. The words stay on the clipboard. Not an insertion.
        case clipboard
    }

    /// Microphone and speech as one voice grant. A denial of either is a denial.
    /// Both ready is ready. Anything still unasked is a prompt.
    public static func combinedVoice(_ picture: VoiceInputPicture) -> CommandHotkeyAccess.Voice {
        if picture.microphone == .denied || picture.speech == .denied { return .denied }
        if picture.microphone == .ready && picture.speech == .ready { return .ready }
        return .needsPrompt
    }

    /// What this press should do before a microphone opens or a field is written.
    ///
    /// A talk or dictate press that already arrived does not ask the hotkey grant
    /// again. The local monitor can see keys inside Zeus before Accessibility or
    /// Input Monitoring is on. Arming the global monitors is `hotkey`.
    public static func press(_ lane: VoiceInputLane, _ picture: VoiceInputPicture) -> Press {
        switch lane {
        case .talk:
            return voice(CommandHotkeyAccess.press(voice: combinedVoice(picture)))
        case .dictate:
            let voice = picture.localSpeech ? picture.microphone : combinedVoice(picture)
            return self.voice(CommandHotkeyAccess.press(voice: voice))
        case .type:
            return write(picture)
        }
    }

    /// After the prompt. A key that came up waits, except type: the words already
    /// exist, so a field that can take them is still written.
    public static func recover(_ lane: VoiceInputLane, _ picture: VoiceInputPicture) -> Press {
        switch lane {
        case .talk:
            return voice(CommandHotkeyAccess.recover(voice: combinedVoice(picture), keyStillDown: picture.keyStillDown))
        case .dictate:
            let grant = picture.localSpeech ? picture.microphone : combinedVoice(picture)
            return voice(CommandHotkeyAccess.recover(voice: grant, keyStillDown: picture.keyStillDown))
        case .type:
            return write(picture)
        }
    }

    /// Global hotkey monitors. Talk, type, and dictate return the same effects.
    /// Missing access announces once. A grant at open arms. A later grant arms
    /// and clears a stuck press. A second grant does not arm again.
    public static func hotkey(
        _ lane: VoiceInputLane,
        opening: Bool,
        announcedMissing: Bool,
        armed: Bool,
        keysGranted: Bool
    ) -> [KeyListenRecovery.Effect] {
        _ = lane
        if opening {
            if keysGranted { return arm(armed: armed, clearStuck: false) }
            return announcedMissing ? [] : [.announceMissing]
        }
        guard keysGranted else { return [] }
        return arm(armed: armed, clearStuck: true)
    }

    /// Words for the press. A wait stays quiet. A note is trimmed the same way
    /// `CommandPressReadout` trims one.
    public static func pressReadout(_ lane: VoiceInputLane, _ picture: VoiceInputPicture, note: String = "") -> String {
        titled(press(lane, picture), lane: lane, note: note)
    }

    /// Words after the prompt. A key that came up stays quiet for talk and dictate.
    public static func recoverReadout(_ lane: VoiceInputLane, _ picture: VoiceInputPicture, note: String = "") -> String {
        titled(recover(lane, picture), lane: lane, note: note)
    }

    /// The notch line when Zeus cannot see keys outside its own windows.
    /// Granted is quiet. The pane is Accessibility.
    public static func keysCue(granted: Bool) -> (text: String, pane: String)? {
        granted ? nil : ("Talk, type, and dictate need Accessibility or Input Monitoring.", "Privacy_Accessibility")
    }

    private static func voice(_ step: CommandHotkeyAccess.Step) -> Press {
        switch step {
        case .start: .start
        case .ask: .ask
        case .degradeVoice: .degradeVoice
        case .wait: .wait
        }
    }

    private static func write(_ picture: VoiceInputPicture) -> Press {
        guard picture.canType else { return .announceKeys }
        let choice = FocusedFieldWrite.choose(turnCurrent: picture.turnCurrent, fieldWritable: picture.fieldWritable)
        return choice == .writeField ? .start : .clipboard
    }

    private static func arm(armed: Bool, clearStuck: Bool) -> [KeyListenRecovery.Effect] {
        guard !armed else { return [] }
        return clearStuck ? [.armMonitors, .clearStuckPress] : [.armMonitors]
    }

    private static func titled(_ step: Press, lane: VoiceInputLane, note: String) -> String {
        let head: String
        switch step {
        case .wait:
            return ""
        case .start:
            head = lane == .type ? "Field" : "Listening"
        case .ask:
            head = "Ask"
        case .degradeVoice:
            head = "Voice off"
        case .announceKeys:
            head = "Keys"
        case .clipboard:
            head = "Clipboard"
        }
        let extra = CommandPressReadout.trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
