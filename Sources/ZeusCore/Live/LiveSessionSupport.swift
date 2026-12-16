import Foundation

// Small pure pieces the Zeus Live controller leans on: the shortcut choice, spoken commands, status reading
// and the step chip.

/// A Carbon-style global shortcut: Control and Option plus one key.
public struct LiveShortcutChoice: Equatable, Sendable {
    public var keyCode: UInt16
    public var control = true
    public var option = true
    public var title: String
}

public enum LiveShortcut {
    /// Control-Option-Space first, as designed. Chat and the talk chord also like it, so the later entries are the
    /// free defaults when it is taken. Every one is Control-Option plus a letter.
    public static let candidates: [LiveShortcutChoice] = [
        LiveShortcutChoice(keyCode: 49, title: "Control-Option-Space"),
        LiveShortcutChoice(keyCode: 37, title: "Control-Option-L"),
        LiveShortcutChoice(keyCode: 38, title: "Control-Option-J"),
        LiveShortcutChoice(keyCode: 40, title: "Control-Option-K"),
        LiveShortcutChoice(keyCode: 16, title: "Control-Option-Y"),
    ]

    /// The first candidate no other shortcut holds.
    public static func pick(taken: [Shortcut]) -> LiveShortcutChoice {
        let controlOption: ShortcutModifiers = [.control, .option]
        for candidate in candidates where !taken.contains(where: { $0.keyCode == candidate.keyCode && $0.modifiers == controlOption }) {
            return candidate
        }
        return candidates[candidates.count - 1]
    }
}

public enum LiveVoiceCommand: Equatable, Sendable {
    case stop, resume, undo
}

/// Whole-utterance spoken commands. A phrase inside a longer sentence is just speech.
public enum LiveVoicePhrases {
    public static func command(for utterance: String) -> LiveVoiceCommand? {
        let words = utterance.lowercased()
            .unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        let normalized = String(words).split(separator: " ").joined(separator: " ")
        switch normalized {
        case "stop", "stop listening": return .stop
        case "continue", "go on": return .resume
        case "undo that": return .undo
        default: return nil
        }
    }
}

/// Today's engine reports progress as status text. This reads it into reducer events and a step chip title.
/// Text is matched against the executor's own fixed strings, never against anything from the screen.
public enum LiveStatusInterpreter {
    public struct Reading: Equatable, Sendable {
        public var event: LiveEvent?
        public var chipTitle: String?
    }

    public static func read(_ status: String) -> Reading {
        let text = status.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("Paused · You took control") { return Reading(event: .takeover, chipTitle: nil) }
        if text.hasPrefix("Paused") { return Reading(event: .runFailed, chipTitle: nil) }
        switch text {
        case "Looking...", "Thinking...": return Reading(event: .stablePartial, chipTitle: nil)
        case "Done", "Marked on screen.": return Reading(event: .postconditionsPassed, chipTitle: nil)
        case "Stopped.", "Cancelled.", "Ready": return Reading(event: nil, chipTitle: nil)
        default: break
        }
        if DesktopActionKind.allCases.contains(where: { $0.statusVerb == text }) {
            return Reading(event: .commit, chipTitle: text.replacingOccurrences(of: "...", with: ""))
        }
        return Reading(event: nil, chipTitle: nil)
    }
}

public struct LiveStepChip: Equatable, Sendable {
    public var index: Int
    /// Nil when the engine does not say how many steps there are.
    public var total: Int?
    public var title: String

    public init(index: Int, total: Int?, title: String) {
        self.index = index
        self.total = total
        self.title = title
    }

    public var text: String {
        if let total { return "\(index) of \(total) \(title)" }
        return "Step \(index) \(title)"
    }
}
