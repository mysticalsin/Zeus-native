import Foundation

/// Projects an existing `Routine` into `AssistantRoutineGate`. The next run and the missed
/// slot are `RoutineSchedule.next` and `RoutineSchedule.missed`. This bridge does not
/// invent a second calendar.
public enum RoutineControlBridge {
    public static func record(routine: Routine, status: AssistantRoutineGate.Status, timeZone: TimeZone, now: Date,
                              ranSlotIDs: [String], calendar: Calendar = .current) -> AssistantRoutineGate.Record {
        var calendar = calendar
        calendar.timeZone = timeZone
        let active = routine.enabled && status != .stopped && status != .inactive
        let missed = active && status == .scheduled
            ? routine.schedule.missed(lastRun: routine.lastRun, created: routine.created, now: now, calendar: calendar)
            : nil
        let next = active ? routine.schedule.next(after: now, calendar: calendar) : nil
        let resolved: AssistantRoutineGate.Status = routine.enabled ? status : .inactive
        return AssistantRoutineGate.Record(id: routine.id, status: resolved, timeZoneID: timeZone.identifier,
                                            nextRun: next, missedSlot: missed, ranSlotIDs: ranSlotIDs,
                                            frequencySummary: routine.schedule.summary)
    }

    public static func decide(_ command: AssistantRoutineGate.Command, userAsked: Bool, routine: Routine,
                              status: AssistantRoutineGate.Status, timeZone: TimeZone, now: Date,
                              ranSlotIDs: [String], calendar: Calendar = .current) -> AssistantRoutineGate.Decision {
        let projected = record(routine: routine, status: status, timeZone: timeZone, now: now,
                               ranSlotIDs: ranSlotIDs, calendar: calendar)
        return AssistantRoutineGate.apply(command, userAsked: userAsked, to: projected)
    }
}
