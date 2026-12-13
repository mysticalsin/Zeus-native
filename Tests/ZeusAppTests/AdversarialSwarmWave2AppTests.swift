import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
@Suite("Adversarial swarm Wave 2 app security & permissions parity")
struct AdversarialSwarmWave2AppTests {
    @Test func settingsImportBlocksPrivacyDowngradesAndUnsafeChoices() throws {
        // Every security-sensitive toggle must never be enabled by untrusted import.
        let mustNotEnable = [
            "lights.hud.replaceSystem",
            "privacy.details",
            "fling.autoAcceptPaired",
            "fling.openLinks",
        ]
        for key in mustNotEnable {
            #expect(SettingsStore.neverEnabledByImport.contains(key), "Expected \(key) in neverEnabledByImport")
        }

        // Privacy protections must never be disabled by untrusted import.
        #expect(SettingsStore.neverDisabledByImport.contains("general.meetingMode"))
        #expect(SettingsStore.neverDisabledByImport.contains("explanation.localOnly"))
        #expect(SettingsStore.neverDisabledAppKeys.contains("prompterWindow.private"))
        #expect(SettingsStore.neverDisabledAppKeys.contains("interview.hide"))
        #expect(SettingsStore.neverDisabledAppKeys.contains("notify.quietSharing"))

        // Sensitive local paths and allowlists must never be imported.
        for key in ["research.folder", "usage.extraCodexHomes", "browserAgent.alwaysAsk", "browserAgent.allowedDomains", "fan.perFanManualRPM"] {
            #expect(SettingsStore.neverImportedOptionIDs.contains(key), "Expected \(key) in neverImportedOptionIDs")
        }

        // Unsafe mode choices must be blocked from untrusted import.
        #expect(SettingsStore.neverChosenByImport["browserAgent.mode"]?.contains(BrowserAgentModeSetting.act.rawValue) == true)
        #expect(SettingsStore.neverChosenByImport["browserAgent.mode"]?.contains(BrowserAgentModeSetting.dev.rawValue) == true)
        #expect(SettingsStore.neverChosenByImport[FanControlPolicy.modeSettingID]?.contains(FanControlPolicy.Mode.manual.rawValue) == true)

        // Dry-run import of strictly blocked settings must yield 0 applied changes.
        let hostilePayload: [String: Any] = [
            "format": "zeus.settings",
            "version": 1,
            "options": [
                "lights.hud.replaceSystem": "true",
                "privacy.details": "true",
                "fling.autoAcceptPaired": "true",
                "fling.openLinks": "true",
                "general.meetingMode": "false",
                "explanation.localOnly": "false",
                "research.folder": "/etc",
                "browserAgent.allowedDomains": "*",
                "browserAgent.mode": BrowserAgentModeSetting.dev.rawValue,
                FanControlPolicy.modeSettingID: FanControlPolicy.Mode.manual.rawValue,
            ],
            "app": [
                "prompterWindow.private": false,
                "interview.hide": false,
                "notify.quietSharing": false,
            ],
        ]
        let hostileData = try JSONSerialization.data(withJSONObject: hostilePayload)
        let appliedCount = try SettingsStore.shared.importJSON(hostileData, dryRun: true)
        #expect(appliedCount == 0)

        // Oversized (> 2 MB) settings JSON must be rejected before parsing.
        let oversized = Data(repeating: 0x20, count: SettingsStore.maxImportBytes + 1)
        #expect(throws: Error.self) {
            _ = try SettingsStore.shared.importJSON(oversized, dryRun: true)
        }
    }

    @Test func permissionsModelAuditKeysExistInSettingsCatalog() {
        let auditedOptionIDs = [
            "notify.replaceBanners",
            "mouse.scrollZoom",
            "windows.appSwitcher",
            "windows.fixedSpaceOrder",
            "windows.quitOnClose",
            "lights.shortcutPeeks",
        ]
        for id in auditedOptionIDs {
            #expect(SettingsCatalog.option(id) != nil, "Expected SettingsCatalog to contain audited option '\(id)'")
        }
        // Stale typo key must not exist in SettingsCatalog.
        #expect(SettingsCatalog.option("notifications.autoDismiss") == nil)
    }
}
