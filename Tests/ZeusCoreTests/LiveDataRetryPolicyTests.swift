import Foundation
import Testing
@testable import ZeusCore

@Suite("Live data retry schedule and expiring failure cache")
struct LiveDataRetryPolicyTests {

    @Test func retryScheduleBacksOffBoundedlyAndResetsOnSuccess() {
        var schedule = LiveDataRetrySchedule(delays: [2, 5, 12, 30, 60])
        let t0 = Date(timeIntervalSinceReferenceDate: 10_000)

        // Never populated yet: immediately eligible
        #expect(schedule.shouldRefresh(hasData: false, refreshInterval: 600, now: t0))

        // Failures follow bounded ladder and clamp at tail (60 s)
        #expect(schedule.recordFailure() == 2)
        #expect(schedule.recordFailure() == 5)
        #expect(schedule.recordFailure() == 12)
        #expect(schedule.recordFailure() == 30)
        #expect(schedule.recordFailure() == 60)
        #expect(schedule.recordFailure() == 60)
        #expect(schedule.consecutiveFailures == 6)

        // Success clears consecutive failures and enforces freshness interval
        let tSuccess = t0.addingTimeInterval(200)
        schedule.recordSuccess(at: tSuccess)
        #expect(schedule.consecutiveFailures == 0)
        #expect(!schedule.shouldRefresh(hasData: true, refreshInterval: 600, now: tSuccess.addingTimeInterval(120)))
        #expect(schedule.shouldRefresh(hasData: true, refreshInterval: 600, now: tSuccess.addingTimeInterval(601)))
        #expect(schedule.shouldRefresh(hasData: true, refreshInterval: 600, now: tSuccess.addingTimeInterval(10), force: true))

        // Connectivity recovery resets backoff immediately while preserving lastSuccessAt
        _ = schedule.recordFailure()
        schedule.resetBackoff()
        #expect(schedule.consecutiveFailures == 0)
        #expect(schedule.lastSuccessAt == tSuccess)
        #expect(schedule.shouldRefresh(hasData: false, refreshInterval: 600, now: tSuccess.addingTimeInterval(10)))
    }

    @Test func expiringFailureCacheExpiresEntriesAfterTTLAndClearsOnRecovery() {
        var cache = ExpiringFailureCache(ttl: 30)
        let t0 = Date(timeIntervalSinceReferenceDate: 20_000)

        let before = cache.isSuppressed("https://example.com/art.jpg", at: t0)
        #expect(!before)
        cache.recordFailure(for: "https://example.com/art.jpg", at: t0)
        let at10 = cache.isSuppressed("https://example.com/art.jpg", at: t0.addingTimeInterval(10))
        let at29 = cache.isSuppressed("https://example.com/art.jpg", at: t0.addingTimeInterval(29.9))
        let at30 = cache.isSuppressed("https://example.com/art.jpg", at: t0.addingTimeInterval(30.1))
        #expect(at10)
        #expect(at29)
        #expect(!at30)

        cache.recordFailure(for: "https://example.com/art2.jpg", at: t0)
        cache.clearAll()
        let afterClear = cache.isSuppressed("https://example.com/art2.jpg", at: t0.addingTimeInterval(1))
        #expect(!afterClear)
    }
}
