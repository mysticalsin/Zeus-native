import Foundation

/// The keyboard shortcut that opens the chat window from anywhere. A short list of safe
/// combinations: none of them is a dictation or push-to-talk key, and none is taken by macOS.
public enum ChatHotkey: String, CaseIterable, Codable, Identifiable, Sendable {
    case off
    case controlOptionSpace
    case optionSpace
    case optionShiftSpace
    case commandShiftSpace
    case controlOptionC

    public static let standard = ChatHotkey.controlOptionC

    public var id: String { rawValue }

    /// The title the Shortcuts menu shows.
    public var menuTitle: String {
        switch self {
        case .off: "Off"
        case .controlOptionSpace: "Control-Option-Space"
        case .optionSpace: "Option-Space"
        case .optionShiftSpace: "Option-Shift-Space"
        case .commandShiftSpace: "Command-Shift-Space"
        case .controlOptionC: "Control-Option-C"
        }
    }

    /// Carbon virtual key code (kVK_Space = 49, kVK_ANSI_C = 8).
    public var keyCode: UInt32? {
        switch self {
        case .off: nil
        case .controlOptionC: 8
        default: 49
        }
    }

    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        // Carbon modifier bits (cmdKey, shiftKey, optionKey, controlKey).
        public static let command = Modifiers(rawValue: 1 << 8)
        public static let shift = Modifiers(rawValue: 1 << 9)
        public static let option = Modifiers(rawValue: 1 << 11)
        public static let control = Modifiers(rawValue: 1 << 12)
    }

    public var modifiers: Modifiers {
        switch self {
        case .off: []
        case .controlOptionSpace, .controlOptionC: [.control, .option]
        case .optionSpace: [.option]
        case .optionShiftSpace: [.option, .shift]
        case .commandShiftSpace: [.command, .shift]
        }
    }

    /// The shortcut as the key machines know it, for a clash check. Nil when Chat is off.
    public var shortcut: Shortcut? {
        guard let keyCode else { return nil }
        var mods: ShortcutModifiers = []
        if modifiers.contains(.control) { mods.insert(.control) }
        if modifiers.contains(.option) { mods.insert(.option) }
        if modifiers.contains(.shift) { mods.insert(.shift) }
        if modifiers.contains(.command) { mods.insert(.command) }
        return Shortcut(keyCode: UInt16(keyCode), modifiers: mods)
    }

    /// "⌃⌥Space", in the order macOS menus use (⌃ ⌥ ⇧ ⌘).
    public var symbols: String {
        guard let keyCode else { return "Off" }
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + (keyCode == 49 ? "Space" : "C")
    }

    /// Spoken form for VoiceOver.
    public var spoken: String {
        guard keyCode != nil else { return "Off" }
        var words: [String] = []
        if modifiers.contains(.control) { words.append("Control") }
        if modifiers.contains(.option) { words.append("Option") }
        if modifiers.contains(.shift) { words.append("Shift") }
        if modifiers.contains(.command) { words.append("Command") }
        return (words + [keyCode == 49 ? "Space" : "C"]).joined(separator: " ")
    }

    public static func stored(_ raw: String?) -> ChatHotkey {
        raw.flatMap(ChatHotkey.init(rawValue:)) ?? standard
    }

    /// The Shortcuts menu line. The note is trimmed by `ChatHotkeyReadout`.
    public func menuReadout(note: String = "") -> String {
        ChatHotkeyReadout.title(choice: self, note: note)
    }
}

/// Words for the chat shortcut the Shortcuts menu is showing.
///
/// Off stays Off. A chosen chord uses its menu title. A note is trimmed to space,
/// tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
/// A key code is not an argument.
public enum ChatHotkeyReadout {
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

    /// The menu title, then the trimmed note when it is not empty.
    public static func title(choice: ChatHotkey, note: String) -> String {
        let head = choice.menuTitle
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}

/// Which Carbon hot key fired. Every registration owns one signature, and a handler answers
/// only its own, so one Zeus hot key can never open another one's action.
public enum CarbonHotkeySignature: UInt32, CaseIterable, Sendable {
    case chat = 0x5A434854 // "ZCHT"
    case talkChord = 0x5A544C4B // "ZTLK"
    case center = 0x5A455553 // "ZEUS"
    case desktopReview = 0x5A525657 // "ZRVW"

    public static func owner(signature: UInt32) -> CarbonHotkeySignature? {
        CarbonHotkeySignature(rawValue: signature)
    }
}
