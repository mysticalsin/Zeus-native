import Foundation

/// Background work. Waiting on the person is not completion.
/// Progress and the resume condition survive a restart. An irreversible effect runs once per key.
public enum AssistantJobMachine {
    public enum Phase: String, Equatable, Sendable {
        case draft, queued, running, waitingForUser, completed, failed, canceled, interrupted
    }

    public struct State: Equatable, Sendable {
        public var phase: Phase
        public var progress: Double
        public var resumeCondition: String?
        public var issued: [String]
        public var reason: String?

        public init(phase: Phase = .draft, progress: Double = 0, resumeCondition: String? = nil,
                    issued: [String] = [], reason: String? = nil) {
            self.phase = phase
            self.progress = progress
            self.resumeCondition = resumeCondition
            self.issued = issued
            self.reason = reason
        }

        public var isWaiting: Bool { phase == .waitingForUser }
    }

    public enum Event: Equatable, Sendable {
        case queue
        case start
        case progress(Double)
        case wait(String)
        case resume(String)
        case complete
        case fail(String)
        case cancel
        case interrupt
        case restart
        case irreversible(String)
    }

    public enum Effect: Equatable, Sendable {
        case run
        case issueOnce(String)
        case blocked(String)
    }

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        let effects = apply(&state, event)
        return (state, effects)
    }

    private static func apply(_ state: inout State, _ event: Event) -> [Effect] {
        switch event {
        case .queue:
            guard state.phase == .draft else { return [.blocked("Only a draft can be queued.")] }
            state.phase = .queued
            state.reason = nil
            return []
        case .start:
            guard state.phase == .queued else { return [.blocked("The job is not queued.")] }
            state.phase = .running
            return [.run]
        case .progress(let value):
            guard state.phase == .running || state.phase == .waitingForUser else {
                return [.blocked("Progress belongs to a live job.")]
            }
            guard value.isFinite, value >= 0, value <= 1, value + 0.000_001 >= state.progress else {
                return [.blocked("Progress must move forward between 0 and 1.")]
            }
            state.progress = value
            return []
        case .wait(let condition):
            guard state.phase == .running else { return [.blocked("The job is not running.")] }
            let text = condition.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return [.blocked("Waiting needs a resume condition.")] }
            state.phase = .waitingForUser
            state.resumeCondition = text
            state.reason = text
            return []
        case .resume(let condition):
            guard state.phase == .waitingForUser else { return [.blocked("The job is not waiting.")] }
            guard condition == state.resumeCondition else {
                return [.blocked("That is not the condition this job is waiting on.")]
            }
            state.phase = .running
            state.reason = nil
            return [.run]
        case .complete:
            guard state.phase == .running else {
                return [.blocked(state.phase == .waitingForUser
                    ? "A job waiting on you is not finished."
                    : "The job is not running.")]
            }
            state.phase = .completed
            state.progress = 1
            state.reason = nil
            return []
        case .fail(let reason):
            guard state.phase == .queued || state.phase == .running || state.phase == .waitingForUser else {
                return [.blocked("The job is not running.")]
            }
            state.phase = .failed
            state.reason = reason.isEmpty ? "The job failed." : reason
            return []
        case .cancel:
            guard state.phase == .queued || state.phase == .running || state.phase == .waitingForUser else {
                return [.blocked("The job is not running.")]
            }
            state.phase = .canceled
            state.reason = "Canceled."
            return []
        case .interrupt:
            guard state.phase == .running || state.phase == .waitingForUser else {
                return [.blocked("The job is not running.")]
            }
            state.phase = .interrupted
            state.reason = "Interrupted. Progress was kept."
            return []
        case .restart:
            guard state.phase == .running || state.phase == .waitingForUser || state.phase == .queued else {
                return state.phase == .interrupted ? [.blocked("That already happened.")] : []
            }
            let waiting = state.resumeCondition
            state.phase = .interrupted
            state.reason = waiting.map { "Interrupted. Resume when \($0)." } ?? "Interrupted. Progress was kept."
            return []
        case .irreversible(let key):
            let text = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return [.blocked("An irreversible effect needs a key.")] }
            guard state.phase == .running else { return [.blocked("Effects run only while the job is running.")] }
            if state.issued.contains(text) { return [.blocked("This effect already ran.")] }
            state.issued.append(text)
            return [.issueOnce(text)]
        }
    }
}
