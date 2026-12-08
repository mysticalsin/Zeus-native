import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Own-process native app guards for Browser Agent v2: Settings catalog defaults, import
/// protection on opt-in page watches, zero background work while watches are disabled,
/// synthetic watch evaluation & 0600 persistence, and safe voice-continue guarding.
/// Uses disposable temp directories and synthetic fetchers — zero network, prompts, or real tabs.
@Suite("BrowserAgentV2GuardsTests")
struct BrowserAgentV2GuardsTests {
    @Test @MainActor func featureSettingsDefaultsMatchCatalogAndImportProtectsWatches() throws {
        let suite = NSTemporaryDirectory() + "zeus.browserAgentV2.\(UUID().uuidString)"
        let empty = try #require(UserDefaults(suiteName: suite))
        defer { empty.removePersistentDomain(forName: suite) }

        #expect(SettingsCatalog.option("browserAgent.mode")?.defaultValue == FeatureSettings.browserAgentMode(defaults: empty).rawValue)
        #expect(FeatureSettings.browserModeChoices == ["Auto", "Ask (read-only)", "Act", "Dev"])
        #expect(SettingsCatalog.option("browserAgent.mode")?.choices == FeatureSettings.browserModeChoices)
        #expect(SettingsCatalog.option("browserAgent.planBeforeAct")?.defaultValue == String(FeatureSettings.browserAgentPlanBeforeAct(defaults: empty)))
        #expect(SettingsCatalog.option("browserAgent.watchesEnabled")?.defaultValue == String(FeatureSettings.browserAgentWatchesEnabled(defaults: empty)))
        #expect(FeatureSettings.browserAgentMode(defaults: empty) == .auto)
        #expect(FeatureSettings.browserAgentPlanBeforeAct(defaults: empty) == false)
        #expect(FeatureSettings.browserAgentWatchesEnabled(defaults: empty) == false)
        #expect(SettingsStore.neverEnabledByImport.contains("browserAgent.watchesEnabled"))
    }

    @Test @MainActor func pageWatchControllerStaysIdleWhenOptInIsOff() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-watch-off-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BrowserPageWatchStore(fileURL: dir.appendingPathComponent("watches.json"))
        let watch = try #require(BrowserPageWatch.make(name: "Release", url: "https://releases.example.com", matchMode: .contains, needle: "2.0", enabled: true))
        try store.upsert(watch)

        let suite = NSTemporaryDirectory() + "zeus.watchOff.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        actor Counter {
            var count = 0
            func bump() { count += 1 }
        }
        let counter = Counter()
        let controller = BrowserPageWatchController(store: store, defaults: defaults) { _ in
            await counter.bump()
            return "Release 2.0 is live"
        }
        controller.syncFromSettings()
        #expect(!controller.isActive)
        let evals = await controller.checkDueWatches(now: Date())
        #expect(evals.isEmpty)
        #expect(await counter.count == 0)
        controller.stop()
    }

    @Test @MainActor func pageWatchControllerEvaluatesDueWatchWhenOptInEnabledAndPersists0600() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-watch-on-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("watches.json")
        let store = BrowserPageWatchStore(fileURL: file)
        let watch = try #require(BrowserPageWatch.make(name: "Status", url: "https://status.example.com", matchMode: .contains, needle: "Operational", intervalMinutes: 10, enabled: true))
        try store.upsert(watch)

        let suite = NSTemporaryDirectory() + "zeus.watchOn.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("true", forKey: FeatureSettings.key("browserAgent.watchesEnabled"))

        let controller = BrowserPageWatchController(store: store, defaults: defaults) { _ in
            "All services Operational today"
        }
        let t0 = Date(timeIntervalSince1970: 1_750_000_000)
        let first = await controller.checkDueWatches(now: t0)
        #expect(first.count == 1)
        #expect(first[0].matched)

        // Immediately checking again before 10 minutes elapse skips the watch.
        let skipped = await controller.checkDueWatches(now: t0.addingTimeInterval(60))
        #expect(skipped.isEmpty)

        // Persisted store recorded digest + timestamps with 0600 permissions.
        let reloaded = store.load()
        #expect(reloaded.count == 1)
        #expect(reloaded[0].lastDigest == first[0].digest)
        #expect(reloaded[0].lastTriggeredAt != nil)
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.uint16Value == 0o600)
        controller.stop()
    }

    @Test @MainActor func runnerContinueDoesNotInterceptWithoutPausedContinuation() {
        let runner = BrowserAgentRunner()
        #expect(runner.lastContinuation == nil)
        #expect(!runner.handleContinue(transcript: "continue"))
        #expect(!runner.handleContinue(transcript: "keep going"))
    }
}
