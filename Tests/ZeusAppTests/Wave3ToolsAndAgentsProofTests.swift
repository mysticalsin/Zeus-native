import Foundation
import Testing
@testable import Zeus
@testable import ZeusCore

@Suite("Wave 3 Rust tools bridge, everyday utilities, and import-safety proofs")
@MainActor
struct Wave3ToolsAndAgentsProofTests {
    @Test func rustCalcUnitsEmojiURLAndAgentLogBridgeRoundTrip() {
        let math = ZeusRustToolsBridge.evaluateQuery("(12 + 8) * 4 - 10%")
        #expect(math?.formatted == "72")

        let temp = ZeusRustToolsBridge.convertUnit("72 f to c")
        #expect(temp != nil)
        #expect(abs((temp?.value ?? 0) - 22.2222) < 0.01)

        let emoji = ZeusRustToolsBridge.searchEmoji("zeus", limit: 5)
        #expect(emoji.first?.glyph == "⚡")

        let cleaned = ZeusRustToolsBridge.cleanURL("https://l.facebook.com/l.php?u=https%3A%2F%2Fexample.com%2Fdoc%3Fpage%3D2%26utm_source%3Dfb%26fbclid%3D999")
        #expect(cleaned?.status == .cleaned)
        #expect(cleaned?.cleaned == "https://example.com/doc?page=2")
        #expect((cleaned?.strippedCount ?? 0) >= 2)

        let copilot = ZeusRustToolsBridge.parseAgentLogs(
            providerKind: 1,
            text: "2026-12-04T12:00:00Z [shutdown] model=gpt-4.1 project=zeus prompt_tokens=600 completion_tokens=150"
        )
        #expect(copilot.count == 1)
        #expect(copilot[0].model == "gpt-4.1")
        #expect(copilot[0].inputTokens == 600)
        #expect(copilot[0].outputTokens == 150)
    }

    @Test func everyWave3SwitchDefaultsOffAndIsImportProtected() {
        let switches = [
            ClipboardAutoClearPolicy.clearOnSleepSettingID,
            ClipboardAutoClearPolicy.clearOnLockSettingID,
            ClipboardAutoClearPolicy.autoCleanURLsSettingID,
            ClipboardAutoClearPolicy.persistHistorySettingID,
            FloatingShelfPolicy.nearCursorTraySettingID,
            FinderCutPastePolicy.f2RenameSettingID,
            FinderCutPastePolicy.pasteImageAsPNGSettingID,
            DMGInstallPolicy.autoWatchSettingID,
            QuickPanelPolicy.enabledSettingID,
            NotchDownloadsPolicy.settingID,
            NotchDownloadsPolicy.embeddedCameraSettingID,
        ]
        for id in switches {
            let option = SettingsCatalog.option(id)
            #expect(option != nil, "Missing settings catalog option for \(id)")
            #expect(option?.defaultValue == "false", "\(id) must launch off")
            #expect(SettingsStore.neverEnabledByImport.contains(id), "\(id) must be blocked from import enable")
        }

        // Verify FloatingShelf parking and Radial submenu state work cleanly without TCC prompts.
        let parked = FloatingShelfPolicy.makeParkedTextOrLink("https://swift.org/?utm_medium=email")
        #expect(parked?.payload == "https://swift.org/")
        if let parked {
            FloatingShelfController.shared.park(parked)
            #expect(FloatingShelfController.shared.parkedItems.contains(where: { $0.id == parked.id }))
            FloatingShelfController.shared.removeParked(parked.id)
        }
    }
}
