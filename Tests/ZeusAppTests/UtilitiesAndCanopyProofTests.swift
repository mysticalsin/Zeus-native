import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Native proof suite for Canopy earbuds top-bar battery readout, lid sounds & notch close motion,
/// opt-in camera preview safety, settings import protection & TCC launch guards, per-app sound boost
/// past unity, Maintenance system-app safety, Command Bar utilities routing, and clean Zeus identity.
/// Uses synthetic stores and controllers with zero TCC prompts, real hardware, or network.
@MainActor
@Suite("Utilities, Canopy, and import safety proofs", .serialized)
struct UtilitiesAndCanopyProofTests {
    @MainActor
    private final class FakeEqualiserController: EqualiserControlling {
        var status = EqualiserStatus(line: "Off", symbol: "speaker.wave.2", rows: [])
        private(set) var switchCalls: [Bool] = []
        private(set) var updated: [AppSoundSettings] = []
        private(set) var forgotten: [String] = []
        private(set) var retries = 0

        func setSwitch(_ on: Bool) { switchCalls.append(on) }
        func update(_ settings: AppSoundSettings) { updated.append(settings) }
        func forget(bundleID: String) { forgotten.append(bundleID) }
        func tryAgain() { retries += 1 }
    }

    @Test func earbudsOutputWatchAndTopBarModelPublishBatteryLevelsAndRespectHiddenDetails() throws {
        let suite = NSTemporaryDirectory() + "zeus.earbuds-proof.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let topBar = TopBarModel(defaults: defaults)
        let watch = EarbudsOutputWatch()
        var statuses: [EarbudsCueFacts?] = []
        var cues: [(EarbudsCueFacts, String, Bool)] = []
        var levelUpdates: [EarbudsCueFacts] = []
        watch.onStatus = { facts in
            statuses.append(facts)
            topBar.updateEarbuds(facts, hideDetails: false)
        }
        watch.present = { facts, token, show in cues.append((facts, token, show)) }
        watch.presentLevels = { facts, _ in levelUpdates.append(facts) }

        // Initial prime on built-in speakers announces nothing.
        watch.poll(.init(id: 1, name: "MacBook Pro Speakers", bluetooth: false))
        #expect(statuses.count == 1)
        #expect(statuses[0] == nil)
        #expect(cues.isEmpty)
        #expect(topBar.earbudsStatus == nil)

        // Bluetooth earbuds connect with L/R/Case battery readings.
        let initialParts = [
            EarbudsPartReading(part: .left, level: .fresh(85)),
            EarbudsPartReading(part: .right, level: .fresh(80)),
            EarbudsPartReading(part: .case, level: .fresh(60)),
        ]
        watch.poll(.init(id: 2, name: "AirPods Pro", bluetooth: true, parts: initialParts))
        #expect(cues.count == 1)
        #expect(topBar.earbudsStatus?.displayName == "AirPods Pro")
        #expect(topBar.earbudsStatus?.compactLevels == "L 85% · R 80% · Case 60%")
        #expect(topBar.earbudsStatus?.panelParts.count == 3)

        // Updated battery percentages trigger level update without duplicate connect cue.
        let updatedParts = [
            EarbudsPartReading(part: .left, level: .fresh(75)),
            EarbudsPartReading(part: .right, level: .fresh(70)),
            EarbudsPartReading(part: .case, level: .fresh(60)),
        ]
        watch.poll(.init(id: 2, name: "AirPods Pro", bluetooth: true, parts: updatedParts))
        #expect(cues.count == 1)
        #expect(levelUpdates.count == 1)
        #expect(topBar.earbudsStatus?.compactLevels == "L 75% · R 70% · Case 60%")

        // Hidden-details privacy mode strips per-part battery details and device name.
        let latestFacts = try #require(statuses.last ?? nil)
        topBar.updateEarbuds(latestFacts, hideDetails: true)
        #expect(topBar.earbudsStatus?.compactLevels == nil)
        #expect(topBar.earbudsStatus?.panelParts.isEmpty == true)

        // Disconnect clears the top bar status.
        watch.poll(.init(id: 1, name: "MacBook Pro Speakers", bluetooth: false))
        #expect(topBar.earbudsStatus == nil)
    }

    @Test func lidSoundsDefaultOnAndNotchCloseMotionSnapsUnderReduceMotion() {
        #expect(SettingsCatalog.option(ChimeSettingsKey.enabled)?.defaultValue == "true")

        var debouncer = ChimeDebouncer()
        let beforeArm = debouncer.receive(.willSleep, at: 1.0)
        #expect(beforeArm == .none)

        debouncer.arm()
        let closeCommand = debouncer.receive(.willSleep, at: 10.0)
        let duplicateClose = debouncer.receive(.screensDidSleep, at: 10.2)
        let wakeCommand = debouncer.receive(.didWake, at: 20.0)
        let powerOffClose = debouncer.receive(.willSleep, at: 30.0)
        let powerOffCancel = debouncer.receive(.willPowerOff, at: 30.1)
        #expect(closeCommand == .play(.close))
        #expect(duplicateClose == .none)
        #expect(wakeCommand == .play(.open))
        #expect(powerOffClose == .play(.close))
        #expect(powerOffCancel == .cancel)

        // Notch close motion animates normally and snaps immediately under Reduce Motion.
        #expect(Motion.reducible(Motion.panelClose, reduceMotion: false) != nil)
        #expect(Motion.reducible(Motion.panelClose, reduceMotion: true) == nil)
        #expect(Motion.spring(MotionTokens.panelClose, reduceMotion: false) != nil)
        #expect(Motion.spring(MotionTokens.panelClose, reduceMotion: true) == nil)
    }

    @Test func cameraPreviewLaunchesOffProtectedFromImportAndClosesCleanly() {
        #expect(SettingsCatalog.option(CameraPreviewController.settingID)?.defaultValue == "false")
        #expect(SettingsStore.neverEnabledByImport.contains(CameraPreviewController.settingID))

        CameraPreviewController.shared.close(clearSetting: false)
        #expect(!CameraPreviewController.shared.isOpen)
    }

    @Test func settingsImportBlocksSensitiveTogglesAndLaunchDefaultsStayOffWithoutTccFolderScans() throws {
        let suite = NSTemporaryDirectory() + "zeus.import-safety.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        let payload: [String: Any] = [
            "format": "zeus.settings",
            "version": 1,
            "options": [
                "voice.heyZeus": "true",
                "camera.preview": "true",
                "face.presence": "true",
                "fling.enabled": "true",
                "assistant.provider": "OpenAI",
                "pointing.provider": "Anthropic + ElevenLabs",
            ],
            "app": [
                "topBar.weatherCity": "Paris",
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let changed = try store.importJSON(data)
        #expect(changed == 0)
        #expect(!store.bool("voice.heyZeus"))
        #expect(!store.bool("camera.preview"))
        #expect(!store.bool("face.presence"))
        #expect(!store.bool("fling.enabled"))
        #expect(store.string("assistant.provider") != "OpenAI")
        #expect(store.string("pointing.provider") != "Anthropic + ElevenLabs")
        #expect(defaults.string(forKey: "topBar.weatherCity") == nil)

        // Aligned default-off switches.
        #expect(SettingsCatalog.option("lights.hud.volume")?.defaultValue == "false")
        #expect(SettingsCatalog.option("lights.hud.replaceSystem")?.defaultValue == "false")
        #expect(SettingsCatalog.option("insomnia.lidClosed")?.defaultValue == "false")

        // Launch ProjectScanner excludes macOS TCC folders unless previously asked/granted.
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-projects-cache-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let scannerDefault = ProjectScanner(cacheURL: tempCache, defaults: defaults)
        let defaultNames = Set(scannerDefault.scannedRootsForTest.map(\.lastPathComponent))
        #expect(!defaultNames.contains("Desktop"))
        #expect(!defaultNames.contains("Documents"))
        #expect(!defaultNames.contains("Downloads"))

        defaults.set(true, forKey: "permissions.folder.documents.asked")
        let scannerGrantedDocs = ProjectScanner(cacheURL: tempCache, defaults: defaults)
        let docsNames = Set(scannerGrantedDocs.scannedRootsForTest.map(\.lastPathComponent))
        #expect(docsNames.contains("Documents"))
        #expect(!docsNames.contains("Desktop"))
        #expect(!docsNames.contains("Downloads"))
    }

    @Test func equaliserBoostPastUnityMaintenanceGuardAndCommandBarUtilitiesRouting() throws {
        let eq = FakeEqualiserController()
        let actions = EqualiserCardActions(controller: eq)
        let row = EqualiserRow(
            settings: AppSoundSettings(
                bundleID: "com.spotify.client",
                displayName: "Spotify",
                gainsDB: [Double](repeating: 0, count: EqualiserParameters.bandCount),
                volume: 1.0,
                shapes: true,
                boost: 1.0
            ),
            isPlaying: true
        )

        actions.setVolume(of: row, percent: 175)
        let boosted = try #require(eq.updated.last)
        #expect(boosted.volume == 1.0)
        #expect(abs(boosted.boost - 1.75) < 0.001)

        actions.setVolume(of: row, percent: 260)
        let clamped = try #require(eq.updated.last)
        #expect(clamped.volume == 1.0)
        #expect(clamped.boost == SoundDesk.boostCeiling)

        actions.setVolume(of: row, percent: 60)
        let attenuated = try #require(eq.updated.last)
        #expect(abs(attenuated.volume - 0.6) < 0.001)
        #expect(attenuated.boost == 1.0)

        // Maintenance refuses /System/Applications and protects Zeus's own PID.
        let maintenance = MaintenanceController()
        maintenance.uninstallAppToTrash(
            appURL: URL(fileURLWithPath: "/System/Applications/Safari.app"),
            includeLeftovers: false
        )
        #expect(maintenance.lastStatus == "System apps cannot be uninstalled.")

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownPort = MaintenanceModels.ListeningPort(
            pid: ownPID,
            processName: "Zeus",
            port: 8080,
            address: "127.0.0.1"
        )
        let otherPort = MaintenanceModels.ListeningPort(
            pid: ownPID == 99999 ? 99998 : 99999,
            processName: "node",
            port: 3000,
            address: "127.0.0.1"
        )
        #expect(!ownPort.canSafelyStop(ownPID: ownPID))
        #expect(otherPort.canSafelyStop(ownPID: ownPID))

        // Command Bar Utilities routing resolves cleanly to Settings > Features.
        #expect(GlanceSettingsSnapshotMapping.resolveSectionID("utilities") == "features")
        #expect(GSSection.matching("Utilities") == .features)
    }

    @Test func explainShowcaseExcludesThirdPartyClickyTriggerWords() {
        #expect(ExplainShowcase.plan(for: "hey zeus draw on my screen how a car flies") != nil)
        #expect(ExplainShowcase.plan(for: "heyclicky draw on my screen how a car flies") == nil)
        #expect(ExplainShowcase.plan(for: "clicky draw on my screen how a car flies") == nil)
    }
}
