import Foundation
import Observation
import ZeusCore

/// What the Zeus Live shell (lane UX1) calls and watches to stop a desktop run, show "You have control" and
/// resume. Stop is final until the next run; takeover pauses and a person resumes it. Never an auto-resume.
@MainActor
protocol DesktopStopControl: AnyObject {
    /// Whether a desktop run is in flight (a run, or the wait for a model reply).
    var isRunActive: Bool { get }
    var takeoverState: DesktopTakeoverState { get }
    /// Called on the main actor each time `takeoverState` changes.
    var onTakeoverStateChange: ((DesktopTakeoverState) -> Void)? { get set }
    /// Sets the kill flag, releases anything held and cancels the run. Safe to call at any time.
    func stop(source: DesktopStopSource)
    /// Clears a takeover so the next step may post. Returns false when there is nothing to resume (nothing was
    /// taken over, or the run was stopped: a stop is never resumed).
    @discardableResult func resume() -> Bool
}

/// The Desktop Copilot's stop control. Owns the global Escape (an active tap that exists only while a run is
/// active) and the two-presses-to-stop rule, and mirrors the executor's takeover state for the shell.
@MainActor
@Observable
final class DesktopStopController: DesktopStopControl {
    static let shared = DesktopStopController(
        executor: .shared,
        stopRun: { DesktopCopilotBarController.shared.stopAll() },
        cancelReview: { DesktopActionReviewController.shared.cancelActive() },
        isReviewOpen: { DesktopActionReviewController.shared.isReviewing }
    )

    private(set) var isRunActive = false
    private(set) var takeoverState: DesktopTakeoverState = .none
    @ObservationIgnored var onTakeoverStateChange: ((DesktopTakeoverState) -> Void)?
    /// Told about every Escape press this controller handled (the bar shows "Press Esc again to stop" from it).
    @ObservationIgnored var onEscapeOutcome: ((DesktopEscapeTracker.Outcome) -> Void)?

    @ObservationIgnored private let executor: DesktopCopilotExecutor
    @ObservationIgnored private let stopRun: @MainActor () -> Void
    @ObservationIgnored private let cancelReview: @MainActor () -> Void
    @ObservationIgnored private let isReviewOpen: @MainActor () -> Bool
    @ObservationIgnored private var tracker = DesktopEscapeTracker()
    @ObservationIgnored private var interceptor: (any DesktopEscapeInterceptor)?

    init(
        executor: DesktopCopilotExecutor,
        stopRun: @escaping @MainActor () -> Void,
        cancelReview: @escaping @MainActor () -> Void,
        isReviewOpen: @escaping @MainActor () -> Bool
    ) {
        self.executor = executor
        self.stopRun = stopRun
        self.cancelReview = cancelReview
        self.isReviewOpen = isReviewOpen
        takeoverState = executor.takeoverState
        executor.onTakeoverStateChange = { [weak self] state in
            guard let self else { return }
            takeoverState = state
            onTakeoverStateChange?(state)
        }
    }

    func stop(source: DesktopStopSource) {
        // The executor sets the kill flag first (that is the acknowledgement), then the agent tears the run down.
        executor.requestStop(source: source)
        stopRun()
    }

    @discardableResult
    func resume() -> Bool { executor.resumeAfterTakeover() }

    /// The agent calls this when a run starts and ends. The Escape tap exists only in between: an active tap
    /// sits in the path of every key press, so it is never installed while nothing runs.
    func runActiveChanged(_ active: Bool) {
        guard active != isRunActive else { return }
        isRunActive = active
        tracker.reset()
        if active {
            let escape = executor.host.makeEscapeInterceptor()
            if escape.start({ [weak self] timestampMs in
                self?.handleEscape(atMs: timestampMs).consumed ?? false
            }) {
                interceptor = escape
            }
        } else {
            interceptor?.stop()
            interceptor = nil
        }
    }

    /// One Escape press. Applies the stop and the review cancel itself; the caller applies what only it can
    /// (hiding the bar, a hint). `runActive` lets the bar pass in "live voice is running" too.
    @discardableResult
    func handleEscape(atMs timestampMs: Double, runActive: Bool? = nil, barIsKey: Bool = false) -> DesktopEscapeTracker.Outcome {
        let outcome = tracker.press(
            atMs: timestampMs,
            runActive: runActive ?? isRunActive,
            reviewOpen: isReviewOpen(),
            barIsKey: barIsKey
        )
        switch outcome {
        case .stop: stop(source: .escape)
        case .cancelReview: cancelReview()
        case .passThrough, .armStop, .showHideHint, .hideBar: break
        }
        if outcome.consumed { onEscapeOutcome?(outcome) }
        return outcome
    }
}
