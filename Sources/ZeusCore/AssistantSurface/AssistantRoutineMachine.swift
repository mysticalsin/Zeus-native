import Foundation

/// A schedule the person asked for. Scheduling is not "run now".
/// Each slot id runs at most once. A missed slot is skipped or caught up once, never both.
public enum AssistantRoutineMachine {
    public enum Phase: String, Equatable, Sendable {
        case inactive, scheduled, running, paused, failed, stopped
    }

    public enum MissedPolicy: String, Equatable, Sendable {
        case skip, catchUpOnce
    }

    public struct State: Equatable, Sendable {
        public var phase: Phase
        public var timeZoneID: String
        public var frequency: String
        public var nextSlot: String?
        public var missedPolicy: MissedPolicy
        public var ranSlots: [String]
        public var missedSlots: [String]
        public var reason: String?

        public init(phase: Phase = .inactive, timeZoneID: String = "", frequency: String = "",
                    nextSlot: String? = nil, missedPolicy: MissedPolicy = .skip,
                    ranSlots: [String] = [], missedSlots: [String] = [], reason: String? = nil) {
            self.phase = phase
            self.timeZoneID = timeZoneID
            self.frequency = frequency
            self.nextSlot = nextSlot
            self.missedPolicy = missedPolicy
            self.ranSlots = ranSlots
            self.missedSlots = missedSlots
            self.reason = reason
        }

        public var summary: String {
            let when = nextSlot ?? "unscheduled"
            let zone = timeZoneID.isEmpty ? "no timezone" : timeZoneID
            return "\(frequency.isEmpty ? "Unscheduled" : frequency) · \(zone) · next \(when)"
        }
    }

    public enum Event: Equatable, Sendable {
        case schedule(slot: String, timeZoneID: String, frequency: String, missed: MissedPolicy)
        case change(slot: String, frequency: String)
        case run(slot: String, userAskedNow: Bool)
        case finish(nextSlot: String?)
        case missed(slot: String)
        case pause
        case resume
        case stop
        case fail(String)
    }

    public enum Effect: Equatable, Sendable {
        case execute(String)
        case blocked(String)
    }

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        let effects = apply(&state, event)
        return (state, effects)
    }

    private static func apply(_ state: inout State, _ event: Event) -> [Effect] {
        switch event {
        case .schedule(let slot, let timeZoneID, let frequency, let missed):
            guard state.phase == .inactive || state.phase == .stopped else {
                return [.blocked("Pause, change, or stop the routine before replacing its schedule.")]
            }
            guard let slot = clean(slot), let zone = clean(timeZoneID), let frequency = clean(frequency) else {
                return [.blocked("A schedule needs a slot, a timezone, and a frequency.")]
            }
            state.phase = .scheduled
            state.nextSlot = slot
            state.timeZoneID = zone
            state.frequency = frequency
            state.missedPolicy = missed
            state.reason = nil
            return []
        case .change(let slot, let frequency):
            guard state.phase == .scheduled || state.phase == .paused else {
                return [.blocked("The routine is not scheduled.")]
            }
            guard let slot = clean(slot), let frequency = clean(frequency) else {
                return [.blocked("A change needs the next slot and the frequency.")]
            }
            state.nextSlot = slot
            state.frequency = frequency
            if state.phase == .paused { state.phase = .scheduled }
            state.reason = nil
            return []
        case .run(let slot, let userAskedNow):
            guard let slot = clean(slot) else { return [.blocked("A run needs a slot id.")] }
            if state.ranSlots.contains(slot) { return [.blocked("That slot already ran.")] }
            if userAskedNow {
                guard state.phase == .scheduled || state.phase == .paused || state.phase == .inactive else {
                    return [.blocked("The routine is already \(state.phase.rawValue).")]
                }
                state.phase = .running
                state.nextSlot = slot
                return [.execute(slot)]
            }
            guard state.phase == .scheduled, state.nextSlot == slot else {
                return [.blocked("Scheduling a future slot does not run it now.")]
            }
            state.phase = .running
            return [.execute(slot)]
        case .finish(let nextSlot):
            guard state.phase == .running, let current = state.nextSlot else {
                return [.blocked("The routine is not running.")]
            }
            if !state.ranSlots.contains(current) { state.ranSlots.append(current) }
            state.nextSlot = nextSlot.flatMap(clean)
            state.phase = .scheduled
            state.reason = nil
            return []
        case .missed(let slot):
            guard let slot = clean(slot) else { return [.blocked("A missed run needs a slot id.")] }
            guard state.phase == .scheduled else { return [.blocked("Only a scheduled routine can miss a slot.")] }
            if state.missedSlots.contains(slot) || state.ranSlots.contains(slot) {
                return [.blocked("That missed slot was already handled.")]
            }
            state.missedSlots.append(slot)
            switch state.missedPolicy {
            case .skip:
                state.reason = "Missed \(slot). It will not catch up."
                return []
            case .catchUpOnce:
                state.phase = .running
                state.nextSlot = slot
                state.reason = "Catching up \(slot) once."
                return [.execute(slot)]
            }
        case .pause:
            guard state.phase == .scheduled else { return [.blocked("The routine is not scheduled.")] }
            state.phase = .paused
            return []
        case .resume:
            guard state.phase == .paused else { return [.blocked("The routine is not paused.")] }
            state.phase = .scheduled
            return []
        case .stop:
            guard state.phase != .inactive && state.phase != .stopped else {
                return [.blocked("The routine is already stopped.")]
            }
            state.phase = .stopped
            state.nextSlot = nil
            state.reason = "Stopped."
            return []
        case .fail(let reason):
            guard state.phase == .running || state.phase == .scheduled else {
                return [.blocked("The routine is not running.")]
            }
            state.phase = .failed
            state.reason = reason.isEmpty ? "The routine failed." : reason
            return []
        }
    }

    private static func clean(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

/// The routine runner asks this before a scheduled slot. A slot that already ran is refused.
/// Scheduling the slot is not itself a run.
public enum AssistantRoutineAdmission {
    public static func allows(slotID: String, timeZoneID: String, alreadyRan: Bool) -> Bool {
        let scheduled = AssistantRoutineMachine.reduce(
            .init(),
            .schedule(slot: slotID, timeZoneID: timeZoneID, frequency: "scheduled", missed: .catchUpOnce)).0
        guard scheduled.phase == .scheduled else { return false }
        var state = scheduled
        if alreadyRan {
            let started = AssistantRoutineMachine.reduce(state, .run(slot: slotID, userAskedNow: false)).0
            state = AssistantRoutineMachine.reduce(started, .finish(nextSlot: nil)).0
        }
        let effects = AssistantRoutineMachine.reduce(state, .run(slot: slotID, userAskedNow: false)).1
        return effects.contains(.execute(slotID))
    }
}
