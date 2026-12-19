import CoreGraphics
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

    /// Control-Option-Space is also the system's "select next source in Input menu" key, and VoiceOver's own key pair
    /// is Control-Option. Both are reasons not to register Live on it.
    public static let inputSourceShortcut = Shortcut(keyCode: 49, modifiers: [.control, .option])

    /// The shortcut Live registers, or nil when it must stay off the keyboard: VoiceOver owns every Control-Option key
    /// while it runs. Control-Option-Space is skipped while the system input-source key is on.
    public static func choice(taken: [Shortcut], voiceOverOn: Bool, inputSourceKeyOn: Bool) -> LiveShortcutChoice? {
        guard !voiceOverOn else { return nil }
        let blocked = inputSourceKeyOn ? taken + [inputSourceShortcut] : taken
        let controlOption: ShortcutModifiers = [.control, .option]
        return candidates.first { candidate in
            !blocked.contains { $0.keyCode == candidate.keyCode && $0.modifiers == controlOption }
        }
    }

    /// Whether the system "Select next source in Input menu" shortcut (Control-Option-Space) is on, read from the
    /// `AppleSymbolicHotKeys` preference (entry 61). Absent counts as on: that is the macOS default.
    public static func inputSourceKeyIsOn(symbolicHotKeys: [String: Any]?) -> Bool {
        guard let entry = symbolicHotKeys?["61"] as? [String: Any] else { return true }
        if let enabled = entry["enabled"] as? Bool { return enabled }
        if let enabled = entry["enabled"] as? Int { return enabled != 0 }
        return true
    }

    /// The first candidate no other shortcut holds.
    public static func pick(taken: [Shortcut]) -> LiveShortcutChoice {
        let controlOption: ShortcutModifiers = [.control, .option]
        for candidate in candidates where !taken.contains(where: { $0.keyCode == candidate.keyCode && $0.modifiers == controlOption }) {
            return candidate
        }
        return candidates[candidates.count - 1]
    }
}

/// How the last desktop run of a Live tool call ended. The agent reports this typed value; nothing reads a status
/// sentence to learn it.
public enum LiveRunOutcome: Equatable, Sendable {
    /// The steps ran (or only marked the screen) and nothing refused them.
    case succeeded
    /// The post-action guard saw no visible change and refused to count the step as done.
    case guardRefused
    /// The run threw: a refused action, a missing permission, a bad argument.
    case failed
    /// The run was cancelled or stopped.
    case stopped
    /// The person touched the mouse or keyboard; the takeover path owns this one.
    case tookControl
}

/// A list of observers added and removed by token, so one owner cannot overwrite or restore another's callback.
public struct LiveObserverList<Value> {
    private var entries: [(token: Int, call: (Value) -> Void)] = []
    private var nextToken = 0

    public init() {}

    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }

    public mutating func add(_ call: @escaping (Value) -> Void) -> Int {
        nextToken += 1
        entries.append((nextToken, call))
        return nextToken
    }

    public mutating func remove(_ token: Int) { entries.removeAll { $0.token == token } }

    public func notify(_ value: Value) {
        for entry in entries { entry.call(value) }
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

/// Which surface carries a running session. The strip, its badge and its Stop button must always be on screen while the
/// microphone is open: the notch carries them while it is closed, and a small floating strip carries them otherwise.
public enum LiveSurfacePolicy {
    public static func needsFallbackStrip(stripVisible: Bool, notchAttached: Bool, notchClosed: Bool) -> Bool {
        stripVisible && !(notchAttached && notchClosed)
    }
}

/// Whether a tool result's screenshot may leave the Mac. With Live stream off nothing is uploaded: not the periodic
/// share and not the fresh screenshot a desktop tool call would otherwise carry back.
public enum LiveToolImagePolicy {
    public static func image(_ jpeg: Data?, streamsScreen: Bool) -> Data? {
        guard streamsScreen, let jpeg, !jpeg.isEmpty else { return nil }
        return jpeg
    }
}

/// Where the fallback strip sits: hanging from the top of the usable screen, below an open notch panel when there is one.
public enum LiveStripPlacement {
    public static func frame(visibleFrame: CGRect, width: CGFloat, height: CGFloat, topInset: CGFloat) -> CGRect {
        let room = max(0, visibleFrame.height - height - 16)
        let inset = min(max(0, topInset), room)
        return CGRect(x: visibleFrame.midX - width / 2, y: visibleFrame.maxY - height - 8 - inset, width: width, height: height)
    }
}

/// Which path took the talk key at the press, so the release goes to the same path even if the microphone changed
/// in between (a session that ended or opened while the key was down).
public struct LiveTalkKeyLatch: Equatable, Sendable {
    public private(set) var ownedByLive = false
    public init() {}

    /// True when Live takes this press (the microphone is open).
    public mutating func press(microphoneOpen: Bool) -> Bool {
        ownedByLive = microphoneOpen
        return ownedByLive
    }

    /// True when the release belongs to Live. Clears the latch.
    public mutating func release(microphoneOpen: Bool) -> Bool {
        defer { ownedByLive = false }
        return ownedByLive
    }
}

/// Whether this connection may send screen images, asked at each send rather than fixed at start, so switching Live stream
/// off mid-session stops the next frame. A boolean literal is a fixed answer (a plain voice session says `true`).
public struct LiveScreenAllowance: ExpressibleByBooleanLiteral, Sendable {
    private let read: @Sendable () -> Bool
    public init(booleanLiteral value: Bool) { read = { value } }
    public init(_ read: @escaping @Sendable () -> Bool) { self.read = read }
    public var isAllowed: Bool { read() }
}
