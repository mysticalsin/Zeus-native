import Foundation

/// One drawing at a time. A beat from an older task cannot put "Playing"
/// (or any other task word) back beside Zeus after that task has finished or been replaced.
public struct TaskChromeGate: Equatable, Sendable {
    public private(set) var generation = 0
    private var open = false

    public init() {}

    public mutating func begin() -> Int {
        generation += 1
        open = true
        return generation
    }

    public func accepts(_ generation: Int) -> Bool {
        open && generation > 0 && generation == self.generation
    }

    /// Closes `generation` when it is the open task. A late or replaced task returns false.
    @discardableResult
    public mutating func finish(_ generation: Int) -> Bool {
        guard accepts(generation) else { return false }
        open = false
        return true
    }

    @discardableResult
    public mutating func cancel(_ generation: Int) -> Bool {
        finish(generation)
    }
}

/// Whether the guide is still moving. A flight stays in the air. A landed label can leave.
public enum TaskGuideMotion: Equatable, Sendable {
    case settled
    case inFlight
}

/// What finishes with a task: the Playing label, the post-task message, and Zeus and chat.
///
/// The message leaves three seconds after the task is finished. Always On keeps the bolt
/// in the notch. It does not keep the message, and a hands-free gap does not keep a landed
/// Playing label. An open listen drops that label and does not dismiss the notch out from
/// under itself. Dismissing Zeus does not add the buddy's ordinary two-second fade on top
/// of the three-second clock.
public enum TaskChromeClear {
    public static let messageSeconds: TimeInterval = ChatDismiss.seconds

    public struct Decision: Equatable, Sendable {
        public var clearPlayingChrome: Bool
        public var keepFlight: Bool
        public var scheduleMessageClear: Bool
        public var clearMessageAfter: TimeInterval
        public var dismissZeusAndChat: Bool
        public var captionLinger: TimeInterval

        public init(clearPlayingChrome: Bool, keepFlight: Bool, scheduleMessageClear: Bool,
                    clearMessageAfter: TimeInterval, dismissZeusAndChat: Bool, captionLinger: TimeInterval) {
            self.clearPlayingChrome = clearPlayingChrome
            self.keepFlight = keepFlight
            self.scheduleMessageClear = scheduleMessageClear
            self.clearMessageAfter = clearMessageAfter
            self.dismissZeusAndChat = dismissZeusAndChat
            self.captionLinger = captionLinger
        }
    }

    /// `boltInNotch` is Always On. `listening` is a listen that is still open.
    /// A hands-free gap is not an argument: it does not keep Playing chrome.
    public static func afterFinish(guide: TaskGuideMotion, boltInNotch: Bool, listening: Bool) -> Decision {
        let dismiss = !listening && TaskSurfaceDismiss.shouldAutoDismiss(boltInNotch: boltInNotch)
        return Decision(
            clearPlayingChrome: true,
            keepFlight: guide == .inFlight,
            scheduleMessageClear: !listening,
            clearMessageAfter: messageSeconds,
            dismissZeusAndChat: dismiss,
            captionLinger: dismiss ? 0 : BuddyVisibility.linger)
    }
}
