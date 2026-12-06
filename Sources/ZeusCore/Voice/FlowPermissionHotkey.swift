import Foundation

/// What talk, type, and dictate may do with the permissions and the hotkey they were given.
///
/// The caller reads the grants and the key once and passes them in. This type does not
/// prompt, arm a monitor, open the microphone, or post a key. A press that should stay
/// quiet returns `.wait`. A denial does not ask again. The key name, the transcript,
/// and the field text are not arguments.
public enum FlowPermissionHotkey {
    public enum Flow: Equatable, Sendable {
        case talk
        case type
        case dictate
    }

    /// One privacy answer, folded so a test can pass it without a framework type.
    public enum Grant: Equatable, Sendable {
        case ready
        case needsPrompt
        case denied

        /// `denied` wins when both flags are set. Neither flag is still undecided.
        public init(authorized: Bool, denied: Bool) {
            if denied { self = .denied }
            else if authorized { self = .ready }
            else { self = .needsPrompt }
        }
    }

    /// The voice answer `VoiceAccess` already decided, without that type's payload shape.
    public enum VoicePicture: Equatable, Sendable {
        case ready
        case needsPrompt
        case denied(microphone: Bool, speech: Bool)
    }

    public struct Grants: Equatable, Sendable {
        /// Accessibility or Input Monitoring: a global hotkey can be seen.
        public var keys: Bool
        /// Accessibility: another app's field can be typed into. Input Monitoring is not enough.
        public var typing: Bool
        public var microphone: Grant
        public var speech: Grant
        /// A local dictation engine listens with the microphone alone.
        public var localEngine: Bool

        public init(keys: Bool, typing: Bool, microphone: Grant, speech: Grant, localEngine: Bool = false) {
            self.keys = keys
            self.typing = typing
            self.microphone = microphone
            self.speech = speech
            self.localEngine = localEngine
        }

        /// Talk always needs the microphone and speech recognition. A local engine does not relax that.
        public static func talk(picture: VoicePicture, keys: Bool, typing: Bool) -> Grants {
            let microphone: Grant
            let speech: Grant
            switch picture {
            case .ready:
                microphone = .ready
                speech = .ready
            case .needsPrompt:
                microphone = .needsPrompt
                speech = .needsPrompt
            case .denied(let microphoneDenied, let speechDenied):
                // A denial with neither flag set is still a denial. It does not become ready.
                if !microphoneDenied, !speechDenied {
                    microphone = .denied
                    speech = .denied
                } else {
                    microphone = Grant(authorized: !microphoneDenied, denied: microphoneDenied)
                    speech = Grant(authorized: !speechDenied, denied: speechDenied)
                }
            }
            return Grants(keys: keys, typing: typing, microphone: microphone, speech: speech, localEngine: false)
        }
    }

    public struct Hotkey: Equatable, Sendable {
        /// This event is this flow's own shortcut.
        public var own: Bool
        /// A key outside that shortcut is down.
        public var foreign: Bool
        /// The own shortcut is still held. Talk and dictate read this on recover. Type reads it on every ask.
        public var stillDown: Bool
        /// The event came from outside Zeus's windows. A global event needs `Grants.keys`.
        public var global: Bool

        public init(own: Bool, foreign: Bool, stillDown: Bool, global: Bool) {
            self.own = own
            self.foreign = foreign
            self.stillDown = stillDown
            self.global = global
        }

        /// A press the monitor already admitted inside this process. The key is down.
        public static let admittedPress = Hotkey(own: true, foreign: false, stillDown: true, global: false)

        /// A release the monitor already admitted. Type emits on this, not while the key is held.
        public static let admittedRelease = Hotkey(own: true, foreign: false, stillDown: false, global: false)
    }

    public enum Reason: Equatable, Sendable {
        /// Not this flow's key, or a larger chord.
        case hotkey
        /// A global key arrived without Accessibility or Input Monitoring.
        case keys
        /// Type was asked for without Accessibility.
        case typing
    }

    public enum Step: Equatable, Sendable {
        case start
        case ask
        case wait
        case refuse(Reason)
        case degrade
    }

    /// The key just went down for talk and dictate, or the type action was just asked.
    /// Talk and dictate ignore `stillDown` here. Type waits while the key is still held.
    public static func press(flow: Flow, grants: Grants, hotkey: Hotkey) -> Step {
        if let blocked = blocked(grants: grants, hotkey: hotkey) { return blocked }
        switch flow {
        case .talk:
            return voice(microphone: grants.microphone, speech: grants.speech, localEngine: false, held: true, again: true)
        case .dictate:
            return voice(microphone: grants.microphone, speech: grants.speech, localEngine: grants.localEngine, held: true, again: true)
        case .type:
            return type(grants: grants, hotkey: hotkey)
        }
    }

    /// After a prompt, or when type is asked again. A key that came up waits. A denial stays a denial.
    public static func recover(flow: Flow, grants: Grants, hotkey: Hotkey) -> Step {
        if let blocked = blocked(grants: grants, hotkey: hotkey) { return blocked }
        switch flow {
        case .talk:
            return voice(microphone: grants.microphone, speech: grants.speech, localEngine: false, held: hotkey.stillDown, again: false)
        case .dictate:
            return voice(microphone: grants.microphone, speech: grants.speech, localEngine: grants.localEngine, held: hotkey.stillDown, again: false)
        case .type:
            return type(grants: grants, hotkey: hotkey)
        }
    }

    /// Words for a press this seam already decided. A wait stays quiet, and so does a hotkey that is not ours.
    public static func pressReadout(flow: Flow, grants: Grants, hotkey: Hotkey, note: String = "") -> String {
        FlowPermissionReadout.title(flow: flow, step: press(flow: flow, grants: grants, hotkey: hotkey), note: note)
    }

    /// Words after the prompt. A key that came up stays quiet. A denial still speaks.
    public static func recoverReadout(flow: Flow, grants: Grants, hotkey: Hotkey, note: String = "") -> String {
        FlowPermissionReadout.title(flow: flow, step: recover(flow: flow, grants: grants, hotkey: hotkey), note: note)
    }

    private static func blocked(grants: Grants, hotkey: Hotkey) -> Step? {
        if !hotkey.own || hotkey.foreign { return .refuse(.hotkey) }
        if hotkey.global && !grants.keys { return .refuse(.keys) }
        return nil
    }

    private static func voice(microphone: Grant, speech: Grant, localEngine: Bool, held: Bool, again: Bool) -> Step {
        let speechNeeded = !localEngine
        let denied = microphone == .denied || (speechNeeded && speech == .denied)
        let ready = microphone == .ready && (!speechNeeded || speech == .ready)
        if denied { return .degrade }
        if !ready { return again ? .ask : .wait }
        return held ? .start : .wait
    }

    private static func type(grants: Grants, hotkey: Hotkey) -> Step {
        if !grants.typing { return .refuse(.typing) }
        if hotkey.stillDown { return .wait }
        return .start
    }
}

/// Words for one talk, type, or dictate decision.
///
/// A wait stays quiet. A hotkey that belongs to another flow stays quiet. Asking speaks Ask.
/// A ready listen speaks Listening. A ready type speaks Typing. A missing key grant speaks
/// Keys off. Typing without Accessibility speaks Can't type. A denial speaks Voice off and
/// does not ask again. The key name, the transcript, and the field text are not arguments.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum FlowPermissionReadout {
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

    /// Empty when the decision waits, or when the hotkey is not this flow's. Otherwise the step,
    /// then the trimmed note when it is not empty.
    public static func title(flow: FlowPermissionHotkey.Flow, step: FlowPermissionHotkey.Step, note: String) -> String {
        let head: String
        switch step {
        case .wait, .refuse(.hotkey):
            return ""
        case .ask:
            head = "Ask"
        case .degrade:
            head = "Voice off"
        case .refuse(.keys):
            head = "Keys off"
        case .refuse(.typing):
            head = "Can't type"
        case .start:
            head = flow == .type ? "Typing" : "Listening"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
