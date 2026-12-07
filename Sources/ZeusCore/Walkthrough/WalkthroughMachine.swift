import Foundation

/// Verified screenshot walkthrough. A ring, frame, or spoken line is guidance.
/// The in-app click tour stays in `Walkthrough` / `WalkthroughSession`. This machine
/// advances a step only after a verified action, or after the person confirms when
/// observation is unavailable. A step that names a display stays there until the
/// verified action is on that display. It never invents a click receipt and never sends a message.
/// A portable display check is not a measured multi-display end-to-end pass.
public enum WalkthroughMachine {
    public static let maxSteps = 15

    public enum UserAction: String, Equatable, Sendable {
        case click, scroll, type, hover, confirm
    }

    public enum Observation: String, Equatable, Sendable {
        case accessibilityEvent, resultingState, unavailable, pointerGuess
    }

    /// What counts as done. A pointer position is never a success condition.
    public enum SuccessCondition: String, Equatable, Sendable {
        case verifiedObservation, userConfirmation
    }

    /// App scripting is preferred. Accessibility runs only when the step needs it and the person scoped it.
    public enum AutomationPath: String, Equatable, Sendable {
        case appAPI, accessibility
    }

    public enum Recovery: String, Equatable, Sendable {
        case reground, askToConfirm, skip, stop
    }

    public enum BlockReason: Equatable, Sendable {
        case wrongAction
        case scrolledAway
        case windowChanged
        case ambiguous
        case permissionDenied
        case timedOut
        case targetGone
        case staleCapture
    }

    public struct Target: Equatable, Sendable {
        public var id: String
        public var captureRevision: Int
        public var windowID: String
        /// 1-based display. Nil does not constrain which display can complete the step.
        public var displayID: Int?

        public init(id: String, captureRevision: Int, windowID: String, displayID: Int? = nil) {
            self.id = id
            self.captureRevision = captureRevision
            self.windowID = windowID
            self.displayID = displayID
        }
    }

    public struct Step: Equatable, Sendable {
        public var id: String
        public var instruction: String
        public var target: Target?
        public var expected: UserAction
        public var observation: Observation
        public var timeoutMs: Int
        public var recovery: Recovery
        public var success: SuccessCondition
        /// Accessibility automation is allowed only when the app API cannot do this step.
        public var needsAccessibility: Bool
        /// Spoken and VoiceOver path when the mark cannot be seen.
        public var textAlternative: String

        public init(id: String, instruction: String, target: Target? = nil, expected: UserAction,
                    observation: Observation, timeoutMs: Int = 30_000, recovery: Recovery = .reground,
                    success: SuccessCondition = .verifiedObservation, needsAccessibility: Bool = false,
                    textAlternative: String) {
            self.id = id
            self.instruction = instruction
            self.target = target
            self.expected = expected
            self.observation = observation
            self.timeoutMs = timeoutMs
            self.recovery = recovery
            self.success = success
            self.needsAccessibility = needsAccessibility
            self.textAlternative = textAlternative
        }
    }

    public struct Guide: Equatable, Sendable {
        public var id: String
        public var steps: [Step]
        public var reduceMotion: Bool

        public init(id: String, steps: [Step], reduceMotion: Bool = false) {
            self.id = id
            self.steps = steps
            self.reduceMotion = reduceMotion
        }
    }

    public struct Receipt: Equatable, Sendable {
        public var stepID: String
        public var clickVerified: Bool
        public var confirmedByUser: Bool
        public var skipped: Bool

        public init(stepID: String, clickVerified: Bool, confirmedByUser: Bool, skipped: Bool) {
            self.stepID = stepID
            self.clickVerified = clickVerified
            self.confirmedByUser = confirmedByUser
            self.skipped = skipped
        }
    }

    public enum Phase: Equatable, Sendable {
        case idle
        case guiding
        case awaitingConfirmation
        case paused(Resume)
        case recovering(BlockReason)
        case finished
        case cancelled
    }

    public enum Resume: Equatable, Sendable {
        case guiding, awaitingConfirmation, recovering(BlockReason)
    }

    public struct State: Equatable, Sendable {
        public var guide: Guide
        public var phase: Phase
        public var revision: Int
        public var index: Int
        public var automationArmed: Bool
        public var automationPath: AutomationPath
        public var automationScoped: Bool
        public var receipts: [Receipt]

        public init(guide: Guide) {
            self.guide = guide
            self.phase = .idle
            self.revision = 0
            self.index = 0
            self.automationArmed = false
            self.automationPath = .appAPI
            self.automationScoped = false
            self.receipts = []
        }

        public var current: Step? {
            guide.steps.indices.contains(index) ? guide.steps[index] : nil
        }
    }

    public enum Event: Equatable, Sendable {
        case start
        case verified(action: UserAction, targetID: String, captureRevision: Int, method: Observation, revision: Int, displayID: Int? = nil)
        case wrongAction(UserAction, revision: Int)
        case scrolled(revision: Int)
        case windowChanged(windowID: String, revision: Int)
        case ambiguous(revision: Int)
        case permissionDenied(revision: Int)
        case timeout(revision: Int)
        case targetDisappeared(revision: Int)
        case userConfirmed(revision: Int)
        case userDeclined(revision: Int)
        case pause
        case resume
        case skip
        case back
        case cancel
        case regrounded(targetID: String, captureRevision: Int, windowID: String, revision: Int)
        case pointerGuess(revision: Int)
        case authorizeAutomation
        case authorizeScoped(AutomationPath, scoped: Bool)
        case revalidateAutomation(targetID: String, captureRevision: Int, revision: Int)
    }

    public enum Effect: Equatable, Sendable {
        case showGuidance(stepID: String, instruction: String, accessibilityLabel: String, immediate: Bool, displayID: Int? = nil)
        case askConfirmation(stepID: String, instruction: String, accessibilityLabel: String)
        case speak(String)
        case reground(String)
        case clearGuidance
        case performAutomation(stepID: String, targetID: String, captureRevision: Int)
        case refuseAutomation(String)
        case blocked(String)
    }

    /// Screenshot text, a transcript, or a model line cannot arm automation.
    public static func automationFromUntrusted(_ text: String) -> Event? {
        _ = text
        return nil
    }

    public static func reduce(_ state: State, _ event: Event) -> (state: State, effects: [Effect]) {
        var state = state
        let effects = apply(&state, event)
        return (state, effects)
    }

    private static func apply(_ state: inout State, _ event: Event) -> [Effect] {
        switch event {
        case .start:
            return start(&state)
        case .verified(let action, let targetID, let captureRevision, let method, let revision, let displayID):
            return verified(&state, action: action, targetID: targetID, captureRevision: captureRevision,
                            method: method, revision: revision, displayID: displayID)
        case .wrongAction(_, let revision):
            return trouble(&state, .wrongAction, revision: revision)
        case .scrolled(let revision):
            return trouble(&state, .scrolledAway, revision: revision)
        case .windowChanged(let windowID, let revision):
            guard live(state, revision: revision) else { return [.blocked("That step already moved on.")] }
            if state.current?.target?.windowID == windowID { return [] }
            return trouble(&state, .windowChanged, revision: revision, alreadyLive: true)
        case .ambiguous(let revision):
            return trouble(&state, .ambiguous, revision: revision)
        case .permissionDenied(let revision):
            return trouble(&state, .permissionDenied, revision: revision)
        case .timeout(let revision):
            return timedOut(&state, revision: revision)
        case .targetDisappeared(let revision):
            return trouble(&state, .targetGone, revision: revision)
        case .userConfirmed(let revision):
            guard live(state, revision: revision) else { return [.blocked("That step already moved on.")] }
            guard state.phase == .awaitingConfirmation else {
                return [.blocked("There is nothing to confirm.")]
            }
            return advance(&state, clickVerified: false, confirmedByUser: true, skipped: false)
        case .userDeclined(let revision):
            guard live(state, revision: revision), state.phase == .awaitingConfirmation else {
                return [.blocked("There is nothing to confirm.")]
            }
            state.phase = .recovering(.ambiguous)
            return [.speak(state.current?.textAlternative ?? "Still on this step."), .blocked("Still waiting for that step.")]
        case .pause:
            switch state.phase {
            case .guiding:
                state.phase = .paused(.guiding)
            case .awaitingConfirmation:
                state.phase = .paused(.awaitingConfirmation)
            case .recovering(let reason):
                state.phase = .paused(.recovering(reason))
            default:
                return [.blocked("Nothing is playing to pause.")]
            }
            return [.speak("Paused.")]
        case .resume:
            guard case .paused(let resume) = state.phase else { return [.blocked("The walkthrough is not paused.")] }
            switch resume {
            case .guiding: state.phase = .guiding
            case .awaitingConfirmation: state.phase = .awaitingConfirmation
            case .recovering(let reason): state.phase = .recovering(reason)
            }
            return present(&state, keepPhase: true)
        case .skip:
            guard canMove(state) else { return [.blocked("This walkthrough cannot skip right now.")] }
            return advance(&state, clickVerified: false, confirmedByUser: false, skipped: true)
        case .back:
            guard canMove(state), state.index > 0 else { return [.blocked("There is no earlier step.")] }
            state.index -= 1
            state.revision += 1
            state.automationArmed = false
            return present(&state, keepPhase: false)
        case .cancel:
            guard state.phase != .idle, state.phase != .cancelled else { return [.blocked("Nothing is running.")] }
            state.phase = .cancelled
            state.automationArmed = false
            state.revision += 1
            return [.clearGuidance, .speak("Walkthrough cancelled.")]
        case .regrounded(let targetID, let captureRevision, let windowID, let revision):
            guard live(state, revision: revision) else { return [.blocked("That step already moved on.")] }
            guard case .recovering(let reason) = state.phase else { return [.blocked("Nothing is waiting to be found again.")] }
            guard let target = state.current?.target, target.id == targetID else {
                return [.blocked("That is not the step's control.")]
            }
            let window = windowID.trimmingCharacters(in: .whitespacesAndNewlines)
            let printable = !window.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
            let needsFreshCapture = !acceptsVerifiedRecovery(.recovering(reason))
            let revisionOK = needsFreshCapture ? captureRevision > target.captureRevision : captureRevision >= target.captureRevision
            guard printable, !window.isEmpty, revisionOK else {
                return [.blocked("The control was not found again.")]
            }
            state.guide.steps[state.index].target?.captureRevision = captureRevision
            state.guide.steps[state.index].target?.windowID = window
            state.revision += 1
            return present(&state, keepPhase: false)
        case .pointerGuess(let revision):
            guard live(state, revision: revision) else { return [.blocked("That step already moved on.")] }
            return [.blocked("A pointer position is not a completed step.")]
        case .authorizeAutomation:
            return arm(&state, path: .appAPI, scoped: true)
        case .authorizeScoped(let path, let scoped):
            return arm(&state, path: path, scoped: scoped)
        case .revalidateAutomation(let targetID, let captureRevision, let revision):
            return revalidate(&state, targetID: targetID, captureRevision: captureRevision, revision: revision)
        }
    }

    private static func start(_ state: inout State) -> [Effect] {
        switch state.phase {
        case .idle, .finished, .cancelled:
            break
        default:
            return [.blocked("A walkthrough is already running.")]
        }
        guard !state.guide.steps.isEmpty else {
            state.phase = .finished
            return [.clearGuidance]
        }
        guard state.guide.steps.count <= maxSteps else {
            return [.blocked("A walkthrough stops at \(maxSteps) steps.")]
        }
        guard state.guide.steps.allSatisfy({ !$0.id.isEmpty && !$0.textAlternative.isEmpty && $0.timeoutMs > 0 }) else {
            return [.blocked("Each step needs an id, a text alternative, and a timeout.")]
        }
        let ids = state.guide.steps.map(\.id)
        guard Set(ids).count == ids.count else { return [.blocked("Each step needs its own id.")] }
        state.index = 0
        state.revision = 1
        state.receipts = []
        state.automationArmed = false
        state.automationScoped = false
        state.automationPath = .appAPI
        return present(&state, keepPhase: false)
    }

    private static func verified(_ state: inout State, action: UserAction, targetID: String, captureRevision: Int,
                                 method: Observation, revision: Int, displayID: Int?) -> [Effect] {
        guard live(state, revision: revision) else { return [.blocked("That step already moved on.")] }
        // A wrong click, scroll, or ambiguous match stays on the step. A later verified
        // observation can still complete it. Permission, timeout, disappearance, a window
        // change, and a stale capture cannot: those wait until the control is grounded again.
        guard state.phase == .guiding || acceptsVerifiedRecovery(state.phase) else {
            return [.blocked(state.phase == .awaitingConfirmation
                             ? "This step needs you to confirm it. A click was not observed."
                             : "This step is not waiting for an action.")]
        }
        guard method != .unavailable, method != .pointerGuess else {
            return [.blocked("No click was observed, so the step stays here.")]
        }
        guard let step = state.current else { return [.blocked("This walkthrough has no current step.")] }
        guard step.success == .verifiedObservation else {
            return [.blocked("This step is confirmed by you, not by a click.")]
        }
        guard action == step.expected else { return trouble(&state, .wrongAction, revision: revision, alreadyLive: true) }
        if let target = step.target {
            guard target.id == targetID, target.captureRevision == captureRevision else {
                return trouble(&state, .staleCapture, revision: revision, alreadyLive: true)
            }
            if let required = target.displayID, displayID != required {
                return [.blocked("That click was on another display. The step stays here.")]
            }
        }
        return advance(&state, clickVerified: true, confirmedByUser: false, skipped: false)
    }

    private static func trouble(_ state: inout State, _ reason: BlockReason, revision: Int, alreadyLive: Bool = false) -> [Effect] {
        if !alreadyLive {
            guard live(state, revision: revision) else { return [.blocked("That step already moved on.")] }
        }
        guard state.phase == .guiding || state.phase == .awaitingConfirmation || state.phase == .recovering(reason) else {
            if case .recovering = state.phase {
                state.phase = .recovering(reason)
                return [.speak(reasonText(reason)), .blocked(reasonText(reason))]
            }
            return [.blocked("This step is not waiting for an action.")]
        }
        state.phase = .recovering(reason)
        state.automationArmed = false
        var effects: [Effect] = [.speak(state.current?.textAlternative ?? reasonText(reason)), .blocked(reasonText(reason))]
        if reason == .targetGone || reason == .staleCapture || reason == .windowChanged {
            effects.append(.reground(state.current?.id ?? ""))
        }
        return effects
    }

    private static func timedOut(_ state: inout State, revision: Int) -> [Effect] {
        guard live(state, revision: revision) else { return [.blocked("That step already moved on.")] }
        guard state.phase == .guiding || state.phase == .awaitingConfirmation else {
            return [.blocked("This step is not waiting.")]
        }
        switch state.current?.recovery ?? .stop {
        case .reground:
            state.phase = .recovering(.timedOut)
            state.automationArmed = false
            return [.reground(state.current?.id ?? ""), .blocked("That step timed out.")]
        case .askToConfirm:
            state.phase = .awaitingConfirmation
            state.revision += 1
            guard let step = state.current else { return [.blocked("This walkthrough has no current step.")] }
            return [.askConfirmation(stepID: step.id, instruction: step.instruction, accessibilityLabel: label(for: step, guide: state.guide))]
        case .skip:
            return advance(&state, clickVerified: false, confirmedByUser: false, skipped: true)
        case .stop:
            state.phase = .cancelled
            state.automationArmed = false
            state.revision += 1
            return [.clearGuidance, .speak("Walkthrough cancelled.")]
        }
    }

    private static func revalidate(_ state: inout State, targetID: String, captureRevision: Int, revision: Int) -> [Effect] {
        guard state.automationArmed, state.automationScoped else {
            return [.refuseAutomation("Automation was not authorized for this step."), .blocked("Automation was not authorized.")]
        }
        if state.automationPath == .accessibility, state.current?.needsAccessibility != true {
            state.automationArmed = false
            return [.refuseAutomation("Use the app's own control for this step."), .blocked("Accessibility was not needed.")]
        }
        guard live(state, revision: revision), let step = state.current, let target = step.target else {
            state.automationArmed = false
            return [.refuseAutomation("The step changed before automation ran."), .blocked("The step changed.")]
        }
        guard target.id == targetID, target.captureRevision == captureRevision else {
            state.automationArmed = false
            state.phase = .recovering(.staleCapture)
            return [.refuseAutomation("The control moved. Automation did not run."), .reground(step.id), .blocked("The control moved.")]
        }
        state.automationArmed = false
        return [.performAutomation(stepID: step.id, targetID: target.id, captureRevision: target.captureRevision)]
    }

    private static func arm(_ state: inout State, path: AutomationPath, scoped: Bool) -> [Effect] {
        guard state.phase == .guiding || state.phase == .awaitingConfirmation else {
            return [.refuseAutomation("Automation is only armed on the current step."), .blocked("Automation is not available.")]
        }
        state.automationArmed = true
        state.automationPath = path
        state.automationScoped = scoped
        return []
    }

    private static func advance(_ state: inout State, clickVerified: Bool, confirmedByUser: Bool, skipped: Bool) -> [Effect] {
        guard let step = state.current else {
            state.phase = .finished
            return [.clearGuidance]
        }
        state.receipts.append(Receipt(stepID: step.id, clickVerified: clickVerified, confirmedByUser: confirmedByUser, skipped: skipped))
        state.automationArmed = false
        let next = state.index + 1
        state.revision += 1
        guard state.guide.steps.indices.contains(next) else {
            state.phase = .finished
            return [.clearGuidance, .speak("Walkthrough finished.")]
        }
        state.index = next
        return present(&state, keepPhase: false)
    }

    private static func present(_ state: inout State, keepPhase: Bool) -> [Effect] {
        guard let step = state.current else {
            state.phase = .finished
            return [.clearGuidance]
        }
        if !keepPhase {
            if step.expected == .click && step.target == nil && step.observation != .unavailable && step.success != .userConfirmation {
                state.phase = .recovering(.ambiguous)
                return [.speak(step.textAlternative), .blocked("That control is ambiguous.")]
            }
            if step.observation == .unavailable || step.success == .userConfirmation {
                state.phase = .awaitingConfirmation
            } else {
                state.phase = .guiding
            }
        }
        switch state.phase {
        case .awaitingConfirmation, .paused(.awaitingConfirmation):
            return [.askConfirmation(stepID: step.id, instruction: step.instruction, accessibilityLabel: label(for: step, guide: state.guide))]
        case .recovering(let reason):
            return [.speak(step.textAlternative), .blocked(reasonText(reason))]
        case .paused(.recovering(let reason)):
            return [.speak(step.textAlternative), .blocked(reasonText(reason))]
        default:
            return [.showGuidance(stepID: step.id, instruction: step.instruction,
                                  accessibilityLabel: label(for: step, guide: state.guide),
                                  immediate: state.guide.reduceMotion, displayID: step.target?.displayID)]
        }
    }

    private static func label(for step: Step, guide: Guide) -> String {
        let motion = guide.reduceMotion ? "Shown at once." : "Guidance only."
        return "\(step.textAlternative) \(motion) Pause, skip, back, or cancel from the keyboard."
    }

    private static func acceptsVerifiedRecovery(_ phase: Phase) -> Bool {
        switch phase {
        case .recovering(.wrongAction), .recovering(.scrolledAway), .recovering(.ambiguous):
            return true
        case .idle, .guiding, .awaitingConfirmation, .paused, .recovering, .finished, .cancelled:
            return false
        }
    }

    private static func live(_ state: State, revision: Int) -> Bool {
        guard state.revision == revision else { return false }
        switch state.phase {
        case .idle, .finished, .cancelled, .paused:
            return false
        case .guiding, .awaitingConfirmation, .recovering:
            return true
        }
    }

    private static func canMove(_ state: State) -> Bool {
        switch state.phase {
        case .guiding, .awaitingConfirmation, .recovering, .paused:
            return state.current != nil
        case .idle, .finished, .cancelled:
            return false
        }
    }

    private static func reasonText(_ reason: BlockReason) -> String {
        switch reason {
        case .wrongAction: "That was not the action this step is waiting for."
        case .scrolledAway: "The screen scrolled. The step stays here until the control is found again."
        case .windowChanged: "The window changed. The step stays here."
        case .ambiguous: "More than one control matches. The step stays here."
        case .permissionDenied: "Observation permission is off. The step stays here."
        case .timedOut: "That step timed out."
        case .targetGone: "The control disappeared. The step stays here."
        case .staleCapture: "The capture is stale. The step stays here."
        }
    }
}
