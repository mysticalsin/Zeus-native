import Foundation

/// What the home, notch, and explanation surfaces are allowed to say.
/// Listening is shown only when capture is actually on. A Mac without a notch, and an external display, use the pill.
public enum AssistantPresence {
    public enum Layout: String, Equatable, Sendable { case notch, pill }

    public struct Readout: Equatable, Sendable {
        public var layout: Layout
        public var title: String
        public var showsListening: Bool
        public var accessibilityLabel: String

        public init(layout: Layout, title: String, showsListening: Bool, accessibilityLabel: String) {
            self.layout = layout
            self.title = title
            self.showsListening = showsListening
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public static func make(turn: AssistantTurnMachine.State, input: AssistantInputMachine.State,
                            hasHardwareNotch: Bool, onExternalDisplay: Bool) -> Readout {
        let layout: Layout = hasHardwareNotch && !onExternalDisplay ? .notch : .pill
        let listening = input.showsListening
        let title = title(turn: turn, input: input, listening: listening)
        let place = layout == .notch ? "Notch" : "Pill"
        return Readout(layout: layout, title: title, showsListening: listening,
                       accessibilityLabel: "\(place). \(title)")
    }

    private static func title(turn: AssistantTurnMachine.State, input: AssistantInputMachine.State, listening: Bool) -> String {
        if listening { return "Listening · release to send" }
        switch input.phase {
        case .requestingPermission: return "Waiting for your macOS permission"
        case .denied, .revoked: return input.reason ?? "Microphone access is off. You can type instead."
        case .deviceUnavailable: return input.reason ?? "The selected input device is unavailable."
        case .finalizing: return "Transcribing on this Mac"
        case .off, .ready, .capturing, .stopped: break
        }
        if turn.phase == .listening { return "Activation requested · microphone off" }
        switch turn.phase {
        case .idle: return "Ready · microphone off"
        case .activating: return "Activation requested · microphone off"
        case .composing: return "Typing"
        case .transcribing: return "Transcribing on this Mac"
        case .planning: return "Thinking"
        case .buffering: return "Preparing speech"
        case .presenting: return turn.speechEnabled ? "Speaking" : "Showing the explanation"
        case .paused: return "Paused"
        case .completed: return "Complete"
        case .interrupted: return "Interrupted"
        case .canceled: return "Canceled"
        case .failed: return turn.reason ?? "Something went wrong"
        case .listening: return "Activation requested · microphone off"
        }
    }
}

/// Onboarding coverage the existing guide can recover later. Optional permission steps can be skipped.
/// A denied microphone does not block typing.
public enum AssistantOnboardingGuide {
    public enum Step: String, Equatable, Sendable, CaseIterable {
        case welcome, capabilities, privacy, account, hotkey, permissions, completion
    }

    public struct Progress: Equatable, Sendable {
        public var step: Step
        public var skippedPermissions: Bool
        public var typingAvailable: Bool

        public init(step: Step = .welcome, skippedPermissions: Bool = false, typingAvailable: Bool = true) {
            self.step = step
            self.skippedPermissions = skippedPermissions
            self.typingAvailable = typingAvailable
        }
    }

    public enum Event: Equatable, Sendable {
        case advance
        case skipPermissions
        case denyPermission
        case finish
        case recover
    }

    public static func reduce(_ progress: Progress, _ event: Event) -> Progress {
        var progress = progress
        switch event {
        case .advance:
            let order = Step.allCases
            guard let index = order.firstIndex(of: progress.step), index + 1 < order.count else { return progress }
            progress.step = order[index + 1]
        case .skipPermissions:
            progress.skippedPermissions = true
            progress.typingAvailable = true
            progress.step = .completion
        case .denyPermission:
            progress.typingAvailable = true
            progress.skippedPermissions = true
        case .finish:
            progress.step = .completion
            progress.typingAvailable = true
        case .recover:
            progress.step = .welcome
            progress.typingAvailable = true
        }
        return progress
    }
}
