import Foundation
import Testing
@testable import ZeusCore

/// A Reminders store that records what it is asked and never touches EventKit.
final class FakeReminderStore: ReminderStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var _accessCalls = 0
    private var _added: [TimedReminder] = []
    private let decision: ReminderAccess
    private let alreadyAllowed: Bool
    private let failure: ReminderStoreError?

    init(decision: ReminderAccess = .granted, alreadyAllowed: Bool = false, failure: ReminderStoreError? = nil) {
        self.decision = decision
        self.alreadyAllowed = alreadyAllowed
        self.failure = failure
    }

    var accessCalls: Int { lock.withLock { _accessCalls } }
    var added: [TimedReminder] { lock.withLock { _added } }
    var hasAccess: Bool { alreadyAllowed || (accessCalls > 0 && decision == .granted) }

    func requestAccess() async -> ReminderAccess {
        lock.withLock { _accessCalls += 1 }
        return decision
    }

    func add(_ reminder: TimedReminder) async throws {
        if let failure { throw failure }
        lock.withLock { _added.append(reminder) }
    }
}

final class FakeTimerNotifier: TimerNotifying, @unchecked Sendable {
    struct Scheduled: Equatable { let id: String; let title: String; let body: String; let seconds: TimeInterval }

    private let lock = NSLock()
    private var _authCalls = 0
    private var _scheduled: [Scheduled] = []
    private var _cancelled: [String] = []
    private let allowed: Bool
    private let throwing: Bool

    init(allowed: Bool = true, throwing: Bool = false) {
        self.allowed = allowed
        self.throwing = throwing
    }

    var authCalls: Int { lock.withLock { _authCalls } }
    var scheduled: [Scheduled] { lock.withLock { _scheduled } }
    var cancelled: [String] { lock.withLock { _cancelled } }

    func requestAuthorization() async -> Bool {
        lock.withLock { _authCalls += 1 }
        return allowed
    }

    func schedule(id: String, title: String, body: String, after seconds: TimeInterval) async throws {
        if throwing { throw ReminderStoreError.saveFailed("notifier") }
        lock.withLock { _scheduled.append(Scheduled(id: id, title: title, body: body, seconds: seconds)) }
    }

    func cancel(id: String) { lock.withLock { _cancelled.append(id) } }
}

struct ReminderRunnerTests {
    private let zone = ReminderClock.zone("America/Toronto")
    private var now: Date { ReminderClock.date("2026-12-16 10:00", zone) }

    private func plan(_ text: String) throws -> ReminderPlan {
        try #require(ReminderPlan.make(text, now: now, locale: Locale(identifier: "en_US"), timeZone: zone))
    }

    @Test func aTimedReminderIsSavedWithItsTitleDueDateAndAnAlarmAtTheDueTime() async throws {
        let store = FakeReminderStore()
        let timers = FakeTimerNotifier()
        let problem = await ReminderRunner.perform(try plan("remind me to call Mom at 7"), store: store, timers: timers)
        #expect(problem == nil)
        #expect(store.accessCalls == 1)
        #expect(store.added.count == 1)
        #expect(store.added.first?.title == "call Mom")
        #expect(store.added.first?.due == ReminderClock.date("2026-12-16 19:00", zone))
        #expect(store.added.first?.alarmAt == ReminderClock.date("2026-12-16 19:00", zone))
        #expect(timers.scheduled.isEmpty)
        #expect(timers.authCalls == 0)
    }

    @Test func accessIsAskedOnlyWhenARealReminderIsAboutToBeSaved() async throws {
        let store = FakeReminderStore()
        let timers = FakeTimerNotifier()
        #expect(store.accessCalls == 0)
        _ = await ReminderRunner.perform(try plan("set a timer for 10 minutes"), store: store, timers: timers)
        _ = await ReminderRunner.perform(try plan("remind me to call Mom"), store: store, timers: timers)
        _ = await ReminderRunner.perform(try plan("remind me to call Mom on Friday"), store: store, timers: timers)
        #expect(store.accessCalls == 0)
        #expect(store.added.isEmpty)
    }

    @Test func accessAlreadyGrantedIsNotAskedAgain() async throws {
        let store = FakeReminderStore(alreadyAllowed: true)
        let problem = await ReminderRunner.perform(try plan("remind me in 20 minutes to check the oven"), store: store, timers: FakeTimerNotifier())
        #expect(problem == nil)
        #expect(store.accessCalls == 0)
        #expect(store.added.map(\.title) == ["check the oven"])
    }

    @Test func aDeniedAnswerSavesNothingAndExplainsHowToTurnItOn() async throws {
        let store = FakeReminderStore(decision: .denied)
        let problem = await ReminderRunner.perform(try plan("remind me to call Mom at 7"), store: store, timers: FakeTimerNotifier())
        #expect(store.accessCalls == 1)
        #expect(store.added.isEmpty)
        let said = try #require(problem)
        #expect(said.contains("Reminders"))
        #expect(said.contains("System Settings"))
    }

    @Test func aRestrictedMacSaysSoInsteadOfAskingForSettings() async throws {
        let store = FakeReminderStore(decision: .restricted)
        let problem = await ReminderRunner.perform(try plan("remind me to call Mom at 7"), store: store, timers: FakeTimerNotifier())
        #expect(store.added.isEmpty)
        let said = try #require(problem)
        #expect(said.contains("restricted"))
        #expect(!said.contains("System Settings"))
    }

    @Test func theDenialIsSaidInFrenchForAFrenchRequest() async throws {
        let store = FakeReminderStore(decision: .denied)
        let problem = await ReminderRunner.perform(try plan("rappelle-moi d'appeler maman à 19h"), store: store, timers: FakeTimerNotifier())
        let said = try #require(problem)
        #expect(said.contains("Rappels"))
        #expect(store.added.isEmpty)
    }

    @Test func aSaveThatFailsIsReportedNotClaimed() async throws {
        let noList = FakeReminderStore(failure: .noDefaultList)
        let said = await ReminderRunner.perform(try plan("remind me to call Mom at 7"), store: noList, timers: FakeTimerNotifier())
        #expect(try #require(said).contains("list"))
        let broken = FakeReminderStore(failure: .saveFailed("disk"))
        let other = await ReminderRunner.perform(try plan("remind me to call Mom at 7"), store: broken, timers: FakeTimerNotifier())
        #expect(try #require(other).contains("couldn't save"))
    }

    @Test func aTimerSchedulesOneLocalNotificationAfterTheLength() async throws {
        let store = FakeReminderStore()
        let timers = FakeTimerNotifier()
        let problem = await ReminderRunner.perform(try plan("set a timer for 10 minutes"), store: store, timers: timers)
        #expect(problem == nil)
        #expect(timers.authCalls == 1)
        let one = try #require(timers.scheduled.first)
        #expect(timers.scheduled.count == 1)
        #expect(one.id == ReminderRunner.timerNotificationID)
        #expect(one.seconds == 600)
        #expect(one.body.contains("10 minutes"))
        #expect(store.accessCalls == 0)
    }

    @Test func aTimerWithNotificationsOffSaysSoAndSchedulesNothing() async throws {
        let timers = FakeTimerNotifier(allowed: false)
        let problem = await ReminderRunner.perform(try plan("set a timer for 5 minutes"), store: FakeReminderStore(), timers: timers)
        #expect(timers.scheduled.isEmpty)
        #expect(try #require(problem).contains("Notifications"))
    }

    @Test func cancellingTheTimerRemovesItsNotification() {
        let timers = FakeTimerNotifier()
        ReminderRunner.cancelTimer(timers)
        #expect(timers.cancelled == [ReminderRunner.timerNotificationID])
    }

    @Test func theUntimedPathTouchesNeitherStoreNorNotifier() async throws {
        let store = FakeReminderStore()
        let timers = FakeTimerNotifier()
        let problem = await ReminderRunner.perform(try plan("remind me to call Mom"), store: store, timers: timers)
        #expect(problem == nil)
        #expect(store.accessCalls == 0 && store.added.isEmpty)
        #expect(timers.authCalls == 0 && timers.scheduled.isEmpty)
    }
}
