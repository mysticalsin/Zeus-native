import Foundation

/// Permission and hotkey policy. A grant does not start continuous capture.
/// Screen assistance never turns the camera on. System audio stays off until a separate opt-in.
public enum AssistantPermissionGuide {
    public enum Kind: String, Equatable, Sendable, CaseIterable {
        case microphone, speechRecognition, screenCapture, camera, systemAudio
        case accessibility, inputMonitoring, appleEvents
    }

    public enum Status: String, Equatable, Sendable {
        case notDetermined, requesting, granted, denied, restricted, revoked
    }

    public struct Row: Equatable, Sendable {
        public var kind: Kind
        public var status: Status
        public var why: String
        public var recovery: String

        public init(kind: Kind, status: Status, why: String, recovery: String) {
            self.kind = kind
            self.status = status
            self.why = why
            self.recovery = recovery
        }
    }

    public static let screenUsesCamera = false

    public static func systemAudioEnabled(optIn: Bool) -> Bool { optIn }

    /// Asking the system does not open the microphone.
    public static func requestStartsCapture(_ status: Status) -> Bool { false }

    public static func rows(statuses: [Kind: Status] = [:]) -> [Row] {
        Kind.allCases.map { kind in
            let status = statuses[kind] ?? .notDetermined
            return Row(kind: kind, status: status, why: why(kind), recovery: recovery(kind, status))
        }
    }

    public static func why(_ kind: Kind) -> String {
        switch kind {
        case .microphone: return "Talk and dictation use the microphone only while you hold or start them."
        case .speechRecognition: return "On-device recognition turns that audio into text you can correct."
        case .screenCapture: return "Screen context captures the display you pick, once, for a request you made."
        case .camera: return "Screen assistance does not use the camera."
        case .systemAudio: return "System audio is a separate opt-in. It stays off until you turn that feature on."
        case .accessibility: return "Accessibility is used only for a field you asked Zeus to read or write."
        case .inputMonitoring: return "A global hotkey may need Input Monitoring. An in-app shortcut does not."
        case .appleEvents: return "Controlling another app needs that app's own Automation consent."
        }
    }

    public static func recovery(_ kind: Kind, _ status: Status) -> String {
        switch status {
        case .granted:
            return "Granted. You can turn the feature off without revoking this in System Settings."
        case .requesting:
            return "macOS is asking. Zeus does not start capture while the prompt is open."
        case .denied:
            return "Denied. Open System Settings → Privacy & Security → \(pane(kind)), turn Zeus on, then come back. Typing still works."
        case .restricted:
            return "Restricted by device management. Typing still works. An administrator has to allow \(pane(kind))."
        case .revoked:
            return "Revoked. Zeus stopped using it. Allow it again in \(pane(kind)) if you want the feature. A later grant does not start capture by itself."
        case .notDetermined:
            return "Not requested. Zeus asks only when you start the feature that needs \(pane(kind))."
        }
    }

    public static func pane(_ kind: Kind) -> String {
        switch kind {
        case .microphone: return "Microphone"
        case .speechRecognition: return "Speech Recognition"
        case .screenCapture: return "Screen Recording"
        case .camera: return "Camera"
        case .systemAudio: return "System Audio Recording"
        case .accessibility: return "Accessibility"
        case .inputMonitoring: return "Input Monitoring"
        case .appleEvents: return "Automation"
        }
    }
}

/// One shortcut. It fires once per press. A conflict or a missing permission has a recovery, and does not activate.
public struct AssistantHotkey: Equatable, Sendable {
    public enum Scope: String, Equatable, Sendable { case appLocal, global }
    public enum Result: Equatable, Sendable { case once, released, blocked(String) }

    public var chord: String
    public var scope: Scope
    public var available: Bool
    public var conflict: String?
    public var latched: Bool

    public init(chord: String, scope: Scope, available: Bool = true, conflict: String? = nil, latched: Bool = false) {
        self.chord = chord
        self.scope = scope
        self.available = available
        self.conflict = conflict
        self.latched = latched
    }

    public var needsInputMonitoring: Bool { scope == .global }

    public func press(down: Bool) -> (AssistantHotkey, Result) {
        if !available {
            return (self, .blocked("\(chord) is unavailable. Choose another shortcut in Settings."))
        }
        if let conflict, !conflict.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (self, .blocked("\(chord) conflicts with \(conflict). Choose another shortcut."))
        }
        var copy = self
        if !down {
            copy.latched = false
            return (copy, .released)
        }
        if latched {
            return (self, .blocked("This shortcut already activated. Release it before pressing again."))
        }
        copy.latched = true
        return (copy, .once)
    }
}
