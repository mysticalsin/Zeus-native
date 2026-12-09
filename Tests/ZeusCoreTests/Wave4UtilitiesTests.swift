import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave 4 core utilities")
struct Wave4UtilitiesTests {
    @Test func appSoundSettingsBoostPersistsAndClampsSafely() throws {
        var book = AppSoundBook()
        let entry = AppSoundSettings(bundleID: "com.example.player", displayName: "Player", volume: 1, shapes: true, boost: 1.75)
        #expect(!entry.isNeutral)
        let addResult = book.add(entry)
        #expect(addResult == .added)
        let data = try book.encode()
        let decoded = AppSoundBook.decode(data)
        #expect(!decoded.failed)
        #expect(decoded.book.settings(for: "com.example.player")?.boost == 1.75)

        let over = AppSoundSettings(bundleID: "com.example.over", displayName: "Over", volume: 1, shapes: true, boost: 9.0).clamped()
        #expect(over.boost == SoundDesk.boostCeiling)
    }

    @Test func clipboardAutoClearOnlyClearsMatchingChangeCountAfterDuration() {
        let start = Date(timeIntervalSince1970: 1_000)
        let arm = ClipboardAutoClearPolicy.ArmState(changeCount: 42, armedAt: start, durationSeconds: 300)
        #expect(!ClipboardAutoClearPolicy.shouldClear(enabled: false, arm: arm, currentChangeCount: 42, now: start.addingTimeInterval(600)))
        #expect(!ClipboardAutoClearPolicy.shouldClear(enabled: true, arm: arm, currentChangeCount: 42, now: start.addingTimeInterval(299)))
        #expect(!ClipboardAutoClearPolicy.shouldClear(enabled: true, arm: arm, currentChangeCount: 43, now: start.addingTimeInterval(600)))
        #expect(ClipboardAutoClearPolicy.shouldClear(enabled: true, arm: arm, currentChangeCount: 42, now: start.addingTimeInterval(300)))
        #expect(ClipboardAutoClearPolicy.plainText(from: "https://example.com/a?utm_source=x&id=1", cleanLinks: true) == "https://example.com/a?id=1")
    }

    @Test func windowFillToggleFillsVisibleFrameAndRestoresSavedFrame() {
        let visible = TileRect(x: 0, y: 25, width: 1440, height: 875)
        let small = TileRect(x: 100, y: 120, width: 600, height: 500)
        let first = WindowFillToggle.nextFrame(current: small, visibleFrame: visible, remembered: nil)
        #expect(first == .fill(target: visible, saving: small))

        let second = WindowFillToggle.nextFrame(current: visible, visibleFrame: visible, remembered: small)
        #expect(second == .restore(target: small))
    }

    @Test func musicLaunchBlockerRespectsPlayersAndEscapeHatch() {
        let now = Date(timeIntervalSince1970: 10_000)
        #expect(!MusicLaunchBlockerPolicy.shouldSwallowMediaKey(enabled: false, keyCode: 16, anyMediaPlayerRunning: false, allowUntil: nil, now: now))
        #expect(MusicLaunchBlockerPolicy.shouldSwallowMediaKey(enabled: true, keyCode: 16, anyMediaPlayerRunning: false, allowUntil: nil, now: now))
        #expect(!MusicLaunchBlockerPolicy.shouldSwallowMediaKey(enabled: true, keyCode: 16, anyMediaPlayerRunning: true, allowUntil: nil, now: now))
        #expect(!MusicLaunchBlockerPolicy.shouldSwallowMediaKey(enabled: true, keyCode: 16, anyMediaPlayerRunning: false, allowUntil: now.addingTimeInterval(30), now: now))
        #expect(MusicLaunchBlockerPolicy.shouldBlockLaunch(enabled: true, bundleID: "com.apple.Music", allowUntil: nil, now: now))
        #expect(!MusicLaunchBlockerPolicy.shouldBlockLaunch(enabled: true, bundleID: "com.apple.Music", allowUntil: now.addingTimeInterval(30), now: now))
    }

    @Test func sleepBluetoothPolicyProtectsClamshellBluetoothInput() {
        let clamshell = SleepBluetoothPolicy.Context(enabled: true, bluetoothOn: true, lidClosed: true, hasExternalBluetoothHID: true)
        #expect(SleepBluetoothPolicy.decideOnSleep(clamshell) == .leaveAlone(reason: .clamshellWithBluetoothInput))

        let openLid = SleepBluetoothPolicy.Context(enabled: true, bluetoothOn: true, lidClosed: false, hasExternalBluetoothHID: true)
        #expect(SleepBluetoothPolicy.decideOnSleep(openLid) == .turnOffAndRememberRestore)

        let off = SleepBluetoothPolicy.Context(enabled: false, bluetoothOn: true, lidClosed: false, hasExternalBluetoothHID: false)
        #expect(SleepBluetoothPolicy.decideOnSleep(off) == .leaveAlone(reason: .disabled))
        #expect(SleepBluetoothPolicy.shouldRestoreOnWake(pendingRestore: true))
    }

    @Test func displayDeskHardwarePolicyCapsShadeAndBuildsValidDDCPacket() {
        #expect(DisplayDeskHardwarePolicy.clampedShade(1.0) == DisplayDeskHardwarePolicy.maxShadeAlpha)
        #expect(DisplayDeskHardwarePolicy.clampedShade(-0.5) == 0)
        #expect(DisplayDeskHardwarePolicy.clampedShade(.nan) == 0)

        let packet = DisplayDeskHardwarePolicy.ddcSetBrightnessPacket(unit: 0.5, maxValue: 100)
        #expect(packet.count == 6)
        #expect(packet[0] == 0x84 && packet[1] == 0x03 && packet[2] == 0x10 && packet[3] == 0x00 && packet[4] == 50)
        let expectedChecksum: UInt8 = 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ 0x00 ^ 50
        #expect(packet[5] == expectedChecksum)
    }

    @Test func clipboardIgnoredAppsMatchesBundleAndAppNames() {
        let ignored = "1Password, com.apple.keychainaccess; Bitwarden"
        #expect(ClipboardAutoClearPolicy.shouldIgnoreApp(bundleID: "com.apple.keychainaccess", appName: "Keychain Access", ignoredRaw: ignored))
        #expect(ClipboardAutoClearPolicy.shouldIgnoreApp(bundleID: "com.1password.1password", appName: "1Password", ignoredRaw: ignored))
        #expect(!ClipboardAutoClearPolicy.shouldIgnoreApp(bundleID: "com.apple.Safari", appName: "Safari", ignoredRaw: ignored))
        #expect(!ClipboardAutoClearPolicy.shouldIgnoreApp(bundleID: "com.apple.Safari", appName: "Safari", ignoredRaw: ""))
    }

    @Test func finderNewFilePolicySanitizesAndAvoidsCollisions() {
        #expect(FinderNewFilePolicy.builtInTemplates.count == 9)
        #expect(FinderNewFilePolicy.sanitizedBaseName("../secret/notes:1") == "-secret-notes-1")
        #expect(FinderNewFilePolicy.sanitizedBaseName("   ") == "Untitled")

        let existing: Set<String> = ["Notes.md", "Notes 2.md"]
        #expect(FinderNewFilePolicy.uniqueFileName(baseName: "Notes", fileExtension: "md", existingNames: existing) == "Notes 3.md")
        #expect(FinderNewFilePolicy.uniqueFileName(baseName: "Notes.md", fileExtension: "md", existingNames: existing) == "Notes 3.md")
        #expect(FinderNewFilePolicy.uniqueFileName(baseName: "Draft", fileExtension: "txt", existingNames: existing) == "Draft.txt")
    }

    @Test func dmgInstallPolicyHonorsBrowsableAndAncestorOptOutSentinels() {
        let sentinels = DMGInstallPolicy.ancestorSentinelPaths(forBackingImagePath: "/Users/me/Downloads/Apps/Cool.dmg")
        let hasAppsZeusSentinel = sentinels.contains("/Users/me/Downloads/Apps/.zeus-no-install")
        let hasAppsSecondarySentinel = sentinels.contains("/Users/me/Downloads/Apps/.no-install")
        let hasDownloadsSentinel = sentinels.contains("/Users/me/Downloads/.zeus-no-install")
        #expect(hasAppsZeusSentinel)
        #expect(hasAppsSecondarySentinel)
        #expect(hasDownloadsSentinel)

        let hidden = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: "/Volumes/AppInstaller",
            topLevelEntries: ["App.app"],
            backingImagePath: "/Users/me/Downloads/App.dmg",
            downloadsDirectory: "/Users/me/Downloads",
            hasQuarantineAttribute: true,
            volumeIsBrowsable: false
        )
        #expect(hidden == .ignore(reason: "hidden-non-browsable-volume"))

        let ancestorOptOut = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: "/Volumes/AppInstaller",
            topLevelEntries: ["App.app"],
            backingImagePath: "/Users/me/Downloads/App.dmg",
            downloadsDirectory: "/Users/me/Downloads",
            hasQuarantineAttribute: true,
            volumeIsBrowsable: true,
            ancestorHasOptOutSentinel: true
        )
        #expect(ancestorOptOut == .ignore(reason: "opt-out-sentinel"))

        let secondaryOptOut = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: "/Volumes/AppInstaller",
            topLevelEntries: ["App.app", ".no-install"],
            backingImagePath: "/Users/me/Downloads/App.dmg",
            downloadsDirectory: "/Users/me/Downloads",
            hasQuarantineAttribute: true
        )
        #expect(secondaryOptOut == .ignore(reason: "opt-out-sentinel"))
    }
}
