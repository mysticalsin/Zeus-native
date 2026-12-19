import Foundation
import ZeusCore

// The small seams the Zeus Live controller stands on. Production types fill them in; tests use fakes, so a test
// opens no socket, no microphone, no window and plays no sound.

/// A cancellable timer handle.
@MainActor
final class LiveTimer {
    private var cancelAction: (@MainActor () -> Void)?

    init(_ cancel: @escaping @MainActor () -> Void) { cancelAction = cancel }

    func cancel() {
        cancelAction?()
        cancelAction = nil
    }
}

@MainActor
protocol LiveClock: AnyObject {
    func nowMs() -> Double
    func schedule(afterMs delay: Double, _ work: @escaping @MainActor () -> Void) -> LiveTimer
}

@MainActor
final class SystemLiveClock: LiveClock {
    func nowMs() -> Double { ProcessInfo.processInfo.systemUptime * 1_000 }

    func schedule(afterMs delay: Double, _ work: @escaping @MainActor () -> Void) -> LiveTimer {
        let task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(delay)))
            guard !Task.isCancelled else { return }
            work()
        }
        return LiveTimer { task.cancel() }
    }
}

/// The network side of a session (Gemini Live or OpenAI Realtime). It only moves bytes; every decision is the
/// controller's.
@MainActor
protocol LiveTransport: AnyObject {
    var onInputTranscript: (@MainActor (String, Bool) -> Void)? { get set }
    var onTurnComplete: (@MainActor () -> Void)? { get set }
    var onClosed: (@MainActor () -> Void)? { get set }
    /// What Zeus said in the turn that just ended, as text.
    var onReplyText: (@MainActor (String) -> Void)? { get set }
    /// Opens the connection. False when it could not open.
    func open(startIn: LiveStartMode, withMicrophone: Bool, streamsScreen: LiveScreenAllowance) async -> Bool
    func close()
    /// Stops capturing the microphone; the connection stays for text.
    func closeMicrophone()
    func sendText(_ text: String)
    /// Ends the current audio turn now (push-to-talk key-up).
    func commitAudio()
    /// Cumulative bytes handed to the network by this transport.
    func reading() -> LiveTransportReading
}

/// What the controller needs of the desktop run: stop it, pause it, approve the one held step. Lane L3 plugs its
/// takeover and global Escape in through `onTakeover` and `onGlobalEscape`.
@MainActor
protocol LiveRunControl: AnyObject {
    var isTaskRunning: Bool { get }
    var onTakeover: (@MainActor () -> Void)? { get set }
    var onGlobalEscape: (@MainActor () -> Void)? { get set }
    /// After this no input event is posted, whatever the run does next.
    func setKillFlag()
    func cancelRun()
    func pauseRun()
    func releaseHeldButtons()
    func resumeRun(recheckRevision: Bool)
    /// Runs the reviewed step. False when the review refused the approval (nothing waiting, not painted yet, or the
    /// click was Zeus's own): the controller then stays in "Needs you".
    func performApprovedStep() -> Bool
    func cancelConfirmation()
    func undoLast()
    /// Called when a session starts: lifts the kill flag of the one before it.
    func prepareForSession()
}

extension LiveRunControl {
    func prepareForSession() {}
}

@MainActor
protocol LiveCursorControl: AnyObject {
    func fadeIn()
    func fadeOut()
    func freezeHollow()
}

@MainActor
protocol LiveEarconPlaying: AnyObject {
    func play(_ decision: LiveEarconDecision)
}

/// Where the Zeus cursor draws what the host tap saw. `perform` returns the plan so the tap can wait for Watch.
@MainActor
protocol LiveCursorSink: AnyObject {
    func perform(_ cue: LiveCursorCue, speed: LiveCursorSpeed, reduceMotion: Bool) -> LiveCursorPlan
    /// The edge rim shows while real pointer input is being posted (the HID state).
    func setHIDTierActive(_ active: Bool)
}
