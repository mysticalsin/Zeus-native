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
    static let shared: DesktopStopController = {
        let controller = DesktopStopController(
            executor: .shared,
            stopRun: { DesktopCopilotBarController.shared.stopAll() },
            cancelReview: { DesktopActionReviewController.shared.cancelActive() },
            isReviewOpen: { DesktopActionReviewController.shared.isReviewing }
        )
        // The Escape tap reads "a review card is open" from its own thread, so the card tells the controller.
        DesktopActionReviewController.shared.onReviewingChanged = { [weak controller] open in
            controller?.reviewOpenChanged(open)
        }
        return controller
    }()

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
    /// The two reasons a run is active: the agent has one in flight, or the executor is executing (a live tool
    /// call executes with no agent run around it).
    @ObservationIgnored private var agentRunActive = false
    @ObservationIgnored private var executorActive = false
    @ObservationIgnored private var interceptor: (any DesktopEscapeInterceptor)?
    /// What the Escape tap reads from its own thread.
    @ObservationIgnored private let escapeState = DesktopEscapeState()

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
        executor.onExecutingChanged = { [weak self] executing in
            self?.executorActive = executing
            self?.applyRunActive()
        }
    }

    func stop(source: DesktopStopSource) {
        // One `requestStop`, with the real run flag: the kill flag is the acknowledgement, and a stop with no
        // desktop run behind it (a voice turn) writes no desktop marks. `stopRun` tears the run down; the agent
        // asks `requestStop` again from there, and a second request while stopped does nothing.
        executor.requestStop(source: source, desktopRunActive: isRunActive || executor.isExecuting)
        stopRun()
    }

    @discardableResult
    func resume() -> Bool { executor.resumeAfterTakeover() }

    /// The agent calls this when a run starts and ends. The Escape tap exists only in between: an active tap
    /// sits in the path of every key press, so it is never installed while nothing runs.
    func runActiveChanged(_ active: Bool) {
        agentRunActive = active
        applyRunActive()
    }

    private func applyRunActive() {
        let active = agentRunActive || executorActive
        guard active != isRunActive else { return }
        isRunActive = active
        tracker.reset()
        escapeState.runActive = active
        if active {
            escapeState.reviewOpen = isReviewOpen()
            interceptor?.stop()
            interceptor = nil
            let escape = executor.host.makeEscapeInterceptor()
            let started = escape.start(
                state: escapeState,
                killFlag: executor.host.inputPoster.gate.killFlag
            ) { [weak self] report in self?.handleEscapeReport(report) }
            if started { interceptor = escape }
        } else if escapeState.isHolding(atMs: executor.host.nowMs()), let held = interceptor {
            // A stop just ended the run. The tap stays for the double-press window, so a repeat or an extra
            // press of the stopping Escape never reaches the front app.
            Task { @MainActor [weak self] in
                guard let self else { return }
                await executor.host.sleep(milliseconds: Int(DesktopEscapeTracker.doublePressWindowMs))
                guard !isRunActive, interceptor === held else { return }
                held.stop()
                interceptor = nil
            }
        } else {
            interceptor?.stop()
            interceptor = nil
        }
    }

    func reviewOpenChanged(_ open: Bool) {
        escapeState.reviewOpen = open
    }

    /// What the tap's thread reported, on the main actor. The tap already decided to consume the key and, for
    /// a stop, already set the kill flag; this applies the rest and tells the bar.
    private func handleEscapeReport(_ report: DesktopEscapeReport) {
        switch report.outcome {
        case .stop:
            executor.requestStop(
                source: .escape,
                detectedAtMs: report.eventMs,
                acknowledgedAtMs: report.acknowledgedAtMs,
                desktopRunActive: true
            )
            stopRun()
        case .cancelReview: cancelReview()
        case .passThrough, .armStop, .showHideHint, .hideBar, .swallow: break
        }
        if report.outcome.consumed { onEscapeOutcome?(report.outcome) }
    }

    /// One Escape press that reached the Copilot bar's local monitor, which is where Escape arrives when the
    /// global tap is not running (no Accessibility, or only live voice is active). With the tap, a busy run
    /// needs two presses. Without it a single press stops a busy run, as it did before the tap existed: there
    /// is no tap to hold the first press for the second. Applies the stop and the review cancel itself; the
    /// caller applies what only it can (hiding the bar, a hint). `runActive` lets the bar pass in "live voice
    /// is running" too.
    @discardableResult
    func handleEscape(atMs timestampMs: Double, runActive: Bool? = nil, barIsKey: Bool = false) -> DesktopEscapeTracker.Outcome {
        let busy = runActive ?? isRunActive
        let outcome: DesktopEscapeTracker.Outcome
        if busy, interceptor == nil, !isReviewOpen() {
            tracker.reset()
            outcome = .stop
        } else {
            outcome = tracker.press(atMs: timestampMs, runActive: busy, reviewOpen: isReviewOpen(), barIsKey: barIsKey)
        }
        switch outcome {
        case .stop: stop(source: .escape)
        case .cancelReview: cancelReview()
        case .passThrough, .armStop, .showHideHint, .hideBar, .swallow: break
        }
        if outcome.consumed { onEscapeOutcome?(outcome) }
        return outcome
    }
}
