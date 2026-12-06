import Foundation

/// Dictation hold and talk push-to-talk share one path.
///
/// Hold-to-speak and talk use the Murmur Command-hold classic files.
/// Press-to-toggle keeps the page cue. A published hold does not open the volume HUD.
/// The push-to-talk mark is decided in the same step as the cue. Nothing waits for a later tick.
/// Reduce Motion is accepted and ignored: these cues are sound, not animation.
public struct DictationPushToTalk: Equatable, Sendable {
    public enum Lane: Equatable, Sendable {
        /// The dictation key. Hold-to-speak is the Murmur Command hold.
        case dictation(DictationBehavior)
        /// Talk push-to-talk. The same classic cue as a Murmur Command hold.
        case talk
    }

    public enum Step: Equatable, Sendable {
        case press
        case release
        case cancel
        /// The owner refused the begin. The microphone did not start.
        case beginRefused
    }

    public enum Classic: Equatable, Sendable { case start, end }
    public enum Page: Equatable, Sendable { case start, stop, cancel }

    public enum Cue: Equatable, Sendable {
        case classic(Classic)
        case page(Page)
    }

    public enum Listen: Equatable, Sendable {
        case begin
        case finish
        case cancel
    }

    public enum Phase: Equatable, Sendable {
        case idle
        case holding
        case toggling
    }

    public struct State: Equatable, Sendable {
        public var phase: Phase

        public init(phase: Phase = .idle) { self.phase = phase }
    }

    public struct Outcome: Equatable, Sendable {
        public var cues: [Cue]
        public var listen: Listen?
        /// `nil` leaves the published hold flag alone. A value is written in this same step.
        public var publishHold: Bool?
        /// Whether the notch volume HUD may open after this step.
        public var volumeHUD: Bool

        public init(cues: [Cue] = [], listen: Listen? = nil, publishHold: Bool? = nil, volumeHUD: Bool = true) {
            self.cues = cues
            self.listen = listen
            self.publishHold = publishHold
            self.volumeHUD = volumeHUD
        }
    }

    /// The closed-notch push-to-talk mark. A dictation hold wins over the talk flag.
    public struct Marks: Equatable, Sendable {
        public var held: Bool
        public var listening: Bool
        public var level: Double

        public init(held: Bool, listening: Bool, level: Double) {
            self.held = held
            self.listening = listening
            self.level = level
        }
    }

    public static func usesClassicFiles(_ lane: Lane) -> Bool {
        switch lane {
        case .talk:
            true
        case .dictation(let behavior):
            MurmurHoldCue.playsClassicFiles(behavior)
        }
    }

    public static func reduce(
        _ state: State,
        _ step: Step,
        lane: Lane,
        flowListening: Bool,
        reduceMotion: Bool = false
    ) -> (State, Outcome) {
        _ = reduceMotion
        switch step {
        case .press:
            return press(state, lane: lane, flowListening: flowListening)
        case .release:
            return release(state, lane: lane)
        case .cancel:
            return cancel(state)
        case .beginRefused:
            return beginRefused(state)
        }
    }

    /// Talk flags, unless a dictation hold is published. The level is clamped. A non-finite level is 0.
    public static func notchMarks(
        talkHeld: Bool,
        talkListening: Bool,
        talkLevel: Double,
        dictationHold: Bool,
        dictationListening: Bool,
        dictationLevel: Double
    ) -> Marks {
        if dictationHold {
            let listening = dictationListening
            return Marks(held: true, listening: listening, level: listening ? clamped(dictationLevel) : 0)
        }
        let listening = talkHeld && talkListening
        return Marks(held: talkHeld, listening: listening, level: listening ? clamped(talkLevel) : 0)
    }

    /// A published Murmur hold keeps the notch volume HUD closed. Music pause stays elsewhere.
    public static func allowsVolumeHUD(holdPublished: Bool) -> Bool {
        if holdPublished && !MurmurHoldCue.opensVolumeHUD { return false }
        return true
    }

    private static func press(_ state: State, lane: Lane, flowListening: Bool) -> (State, Outcome) {
        if usesClassicFiles(lane) {
            guard state.phase == .idle, !flowListening else { return (state, quiet(state)) }
            var next = state
            next.phase = .holding
            return (next, Outcome(cues: [.classic(.start)], listen: .begin, publishHold: true, volumeHUD: false))
        }
        if state.phase == .toggling || flowListening {
            var next = state
            next.phase = .idle
            return (next, Outcome(cues: [.page(.stop)], listen: .finish, publishHold: nil, volumeHUD: true))
        }
        guard state.phase == .idle else { return (state, quiet(state)) }
        var next = state
        next.phase = .toggling
        return (next, Outcome(cues: [.page(.start)], listen: .begin, publishHold: nil, volumeHUD: true))
    }

    private static func release(_ state: State, lane: Lane) -> (State, Outcome) {
        guard usesClassicFiles(lane), state.phase == .holding else { return (state, quiet(state)) }
        var next = state
        next.phase = .idle
        return (next, Outcome(cues: [.classic(.end)], listen: .finish, publishHold: false, volumeHUD: true))
    }

    private static func cancel(_ state: State) -> (State, Outcome) {
        switch state.phase {
        case .holding:
            var next = state
            next.phase = .idle
            return (next, Outcome(cues: [.classic(.end)], listen: .cancel, publishHold: false, volumeHUD: true))
        case .toggling:
            var next = state
            next.phase = .idle
            return (next, Outcome(cues: [.page(.cancel)], listen: .cancel, publishHold: nil, volumeHUD: true))
        case .idle:
            return (state, quiet(state))
        }
    }

    private static func beginRefused(_ state: State) -> (State, Outcome) {
        switch state.phase {
        case .holding:
            var next = state
            next.phase = .idle
            return (next, Outcome(cues: [.classic(.end)], listen: nil, publishHold: false, volumeHUD: true))
        case .toggling:
            var next = state
            next.phase = .idle
            return (next, Outcome(cues: [.page(.cancel)], listen: nil, publishHold: nil, volumeHUD: true))
        case .idle:
            return (state, quiet(state))
        }
    }

    private static func quiet(_ state: State) -> Outcome {
        Outcome(volumeHUD: allowsVolumeHUD(holdPublished: state.phase == .holding))
    }

    private static func clamped(_ level: Double) -> Double {
        guard level.isFinite else { return 0 }
        return min(1, max(0, level))
    }
}
