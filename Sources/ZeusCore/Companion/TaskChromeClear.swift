import Foundation

/// One drawing at a time. A beat from an older task cannot put "Playing"
/// (or any other task label) back on the bolt after that task has finished or been cancelled.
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

public enum TaskChromeMode: Equatable, Sendable {
    case following, listening, thinking, flying, pointing, returning
}

/// What the companion, the notch, and the chat do when a task's drawing and speech are done.
///
/// Always On is the bolt staying in the notch. Off means the pointing chrome
/// ("Playing" and the rest of a task label) comes down now, the caption is held
/// only until the shared three-second dismiss, and that dismiss does not add
/// the buddy's ordinary two-second linger on top.
public enum TaskChromeClear {
    public static let seconds: TimeInterval = TaskSurfaceDismiss.seconds

    public struct Result: Equatable, Sendable {
        public var mode: TaskChromeMode
        public var clearPointing: Bool
        public var clearCaptionNow: Bool
        public var holdCaptionUntilDismiss: Bool
        public var dismissSurfaces: Bool
        public var seconds: TimeInterval
        public var captionLinger: TimeInterval

        public init(mode: TaskChromeMode, clearPointing: Bool, clearCaptionNow: Bool,
                    holdCaptionUntilDismiss: Bool, dismissSurfaces: Bool, seconds: TimeInterval,
                    captionLinger: TimeInterval) {
            self.mode = mode
            self.clearPointing = clearPointing
            self.clearCaptionNow = clearCaptionNow
            self.holdCaptionUntilDismiss = holdCaptionUntilDismiss
            self.dismissSurfaces = dismissSurfaces
            self.seconds = seconds
            self.captionLinger = captionLinger
        }
    }

    /// `alwaysOn` is the bolt in the notch. A hands-free gap (`conversationActive`)
    /// does not keep task pointing chrome when that bolt is off.
    public static func afterFinish(mode: TaskChromeMode, alwaysOn: Bool, listening: Bool,
                                   conversationActive: Bool) -> Result {
        if listening {
            return Result(mode: .listening, clearPointing: true, clearCaptionNow: !alwaysOn,
                          holdCaptionUntilDismiss: false, dismissSurfaces: !alwaysOn,
                          seconds: seconds, captionLinger: BuddyVisibility.linger)
        }
        if alwaysOn {
            let idle = PostTaskStatusClear.shouldReturnAvatarToIdle(
                conversationActive: conversationActive, listening: false)
            return Result(mode: idle ? .following : mode, clearPointing: idle, clearCaptionNow: false,
                          holdCaptionUntilDismiss: false, dismissSurfaces: false,
                          seconds: seconds, captionLinger: BuddyVisibility.linger)
        }
        return Result(mode: .following, clearPointing: true, clearCaptionNow: false,
                      holdCaptionUntilDismiss: true, dismissSurfaces: true,
                      seconds: seconds, captionLinger: 0)
    }

    /// The three-second dismiss itself. Clears the caption that was held, and does not arm another clock.
    public static func atDismiss(_ finished: Result, listening: Bool) -> Result {
        Result(mode: listening ? .listening : .following, clearPointing: true, clearCaptionNow: true,
               holdCaptionUntilDismiss: false, dismissSurfaces: false, seconds: finished.seconds,
               captionLinger: listening ? BuddyVisibility.linger : 0)
    }

    /// A replaced or cancelled drawing. Drops task chrome when Always On is off, and does not start the dismiss clock.
    public static func abandoned(alwaysOn: Bool, listening: Bool) -> Result {
        if alwaysOn {
            return Result(mode: listening ? .listening : .following, clearPointing: false,
                          clearCaptionNow: false, holdCaptionUntilDismiss: false, dismissSurfaces: false,
                          seconds: seconds, captionLinger: BuddyVisibility.linger)
        }
        return Result(mode: listening ? .listening : .following, clearPointing: true, clearCaptionNow: true,
                      holdCaptionUntilDismiss: false, dismissSurfaces: false,
                      seconds: seconds, captionLinger: BuddyVisibility.linger)
    }
}
