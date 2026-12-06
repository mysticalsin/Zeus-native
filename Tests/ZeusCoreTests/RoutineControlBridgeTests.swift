import Foundation
import Testing
@testable import ZeusCore

@Suite struct RoutineControlBridgeTests {
    @Test func routineBridgeUsesTheExistingSchedule() {
        var calendar = Calendar(identifier: .gregorian)
        let zone = TimeZone(identifier: "America/New_York")!
        calendar.timeZone = zone
        let created = calendar.date(from: DateComponents(year: 2026, month: 3, day: 6, hour: 8, minute: 0))!
        let routine = Routine(name: "Morning", prompt: "Summarize the calendar",
                              schedule: RoutineSchedule(days: .weekdays, hour: 9, minute: 0),
                              enabled: true, created: created, lastRun: nil)
        let friday = calendar.date(from: DateComponents(year: 2026, month: 3, day: 6, hour: 10, minute: 0))!
        let missed = RoutineControlBridge.record(routine: routine, status: .scheduled, timeZone: zone, now: friday,
                                                 ranSlotIDs: [], calendar: calendar)
        let nine = calendar.date(from: DateComponents(year: 2026, month: 3, day: 6, hour: 9, minute: 0))!
        #expect(missed.missedSlot == nine)
        #expect(missed.frequencySummary == "Weekdays at 09:00")
        // Monday 9 March 2026 is after the US spring-forward. The existing schedule still means 09:00 local.
        var ran = routine
        ran.lastRun = nine
        let monday = calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 8, minute: 0))!
        let afterChange = RoutineControlBridge.record(routine: ran, status: .scheduled, timeZone: zone, now: monday,
                                                      ranSlotIDs: [], calendar: calendar)
        let mondayNine = calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 9, minute: 0))!
        #expect(afterChange.missedSlot == nil)
        #expect(afterChange.nextRun == mondayNine)
        let decision = RoutineControlBridge.decide(.schedule(nextRun: afterChange.nextRun, frequencySummary: afterChange.frequencySummary),
                                                   userAsked: false, routine: routine, status: .inactive, timeZone: zone,
                                                   now: friday, ranSlotIDs: [], calendar: calendar)
        guard case .refused = decision else { Issue.record("a schedule still needs the person to ask"); return }
    }

    @Test func aDisabledRoutineDoesNotCatchUp() {
        let zone = TimeZone(identifier: "UTC")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let routine = Routine(name: "Off", prompt: "Stay quiet", schedule: RoutineSchedule(days: .daily, hour: 9, minute: 0),
                              enabled: false, created: created, lastRun: nil)
        let projected = RoutineControlBridge.record(routine: routine, status: .scheduled, timeZone: zone,
                                                    now: created.addingTimeInterval(86_400), ranSlotIDs: [], calendar: calendar)
        #expect(projected.status == .inactive)
        #expect(projected.missedSlot == nil)
        #expect(projected.nextRun == nil)
    }
}
