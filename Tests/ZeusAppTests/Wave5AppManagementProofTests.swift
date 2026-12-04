import Foundation
import Testing
@testable import Zeus
@testable import ZeusCore

@Suite("Wave 5 Rust filesystem scanner FFI, symlink confinement & App Management proofs")
@MainActor
struct Wave5AppManagementProofTests {
    private static func makeTempRoot(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-wave5-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func rustScannerFindsCleanerItemsAllElevenLeftoverBucketsAndMessagingDownloadsSafely() throws {
        let root = try Self.makeTempRoot("scanner")
        defer { try? FileManager.default.removeItem(at: root) }

        let fm = FileManager.default
        let home = root.appendingPathComponent("home", isDirectory: true)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        let lib = home.appendingPathComponent("Library", isDirectory: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 65_536).write(to: outside.appendingPathComponent("secret.bin"))

        // 1. Cleaner fixtures: Apple cache (must skip), stale user cache, log, installed container (skip), orphan container.
        for rel in [
            "Caches/com.apple.Safari",
            "Caches/com.demo.stale",
            "Logs/com.demo.stale",
            "Containers/com.installed.keep",
            "Containers/com.removed.orphan",
        ] {
            try fm.createDirectory(at: lib.appendingPathComponent(rel), withIntermediateDirectories: true)
        }
        try Data(repeating: 1, count: 1024).write(to: lib.appendingPathComponent("Caches/com.apple.Safari/a"))
        try Data(repeating: 2, count: 4096).write(to: lib.appendingPathComponent("Caches/com.demo.stale/b"))
        try Data(repeating: 3, count: 512).write(to: lib.appendingPathComponent("Logs/com.demo.stale/app.log"))
        try Data(repeating: 4, count: 2048).write(to: lib.appendingPathComponent("Containers/com.installed.keep/d"))
        try Data(repeating: 5, count: 8192).write(to: lib.appendingPathComponent("Containers/com.removed.orphan/e"))

        // Symlink escape inside Caches must NEVER be followed or counted.
        try fm.createSymbolicLink(at: lib.appendingPathComponent("Caches/com.demo.stale/escape"), withDestinationURL: outside)
        try fm.createSymbolicLink(at: lib.appendingPathComponent("Caches/com.evil.link"), withDestinationURL: outside)

        let futureNow = UInt64(Date().timeIntervalSince1970) + 45 * 86_400
        let cleaner = ZeusRustMaintenanceBridge.scanCleaner(
            homeDirectory: home.path,
            installedBundleIDs: ["com.installed.keep"],
            minAgeDays: 30,
            nowEpochSeconds: futureNow
        )
        #expect(cleaner.count == 3)
        #expect(cleaner[0].category == .orphanContainer && cleaner[0].name == "com.removed.orphan" && cleaner[0].bytes == 8192)
        #expect(cleaner[1].category == .cache && cleaner[1].name == "com.demo.stale" && cleaner[1].bytes == 4096)
        #expect(cleaner[2].category == .log && cleaner[2].name == "com.demo.stale")

        // dirSizeBytes enforces root confinement and ignores symlinks.
        #expect(ZeusRustMaintenanceBridge.dirSizeBytes(path: lib.appendingPathComponent("Caches/com.demo.stale").path, allowedRoot: home.path) == 4096)
        #expect(ZeusRustMaintenanceBridge.dirSizeBytes(path: lib.appendingPathComponent("Caches/com.evil.link").path, allowedRoot: home.path) == 0)
        #expect(ZeusRustMaintenanceBridge.dirSizeBytes(path: outside.path, allowedRoot: home.path) == 0)

        // 2. App Uninstaller leftover scan across all 11 ~/Library buckets.
        let id = "com.example.widget"
        for rel in [
            "Application Support/\(id)",
            "Caches/\(id)",
            "Preferences",
            "Saved Application State/\(id).savedState",
            "Logs/\(id)",
            "Containers/\(id)",
            "Group Containers/TEAM99.\(id)",
            "WebKit/\(id)",
            "HTTPStorages/\(id)",
            "LaunchAgents",
            "Application Scripts/\(id)",
        ] {
            try fm.createDirectory(at: lib.appendingPathComponent(rel), withIntermediateDirectories: true)
        }
        try Data(repeating: 1, count: 100).write(to: lib.appendingPathComponent("Application Support/\(id)/a"))
        try Data(repeating: 1, count: 200).write(to: lib.appendingPathComponent("Caches/\(id)/b"))
        try Data(repeating: 1, count: 50).write(to: lib.appendingPathComponent("Preferences/\(id).plist"))
        try Data(repeating: 1, count: 60).write(to: lib.appendingPathComponent("Saved Application State/\(id).savedState/c"))
        try Data(repeating: 1, count: 70).write(to: lib.appendingPathComponent("Logs/\(id)/d.log"))
        try Data(repeating: 1, count: 80).write(to: lib.appendingPathComponent("Containers/\(id)/e"))
        try Data(repeating: 1, count: 90).write(to: lib.appendingPathComponent("Group Containers/TEAM99.\(id)/f"))
        try Data(repeating: 1, count: 110).write(to: lib.appendingPathComponent("WebKit/\(id)/g"))
        try Data(repeating: 1, count: 120).write(to: lib.appendingPathComponent("HTTPStorages/\(id)/h"))
        try Data(repeating: 1, count: 30).write(to: lib.appendingPathComponent("LaunchAgents/\(id).plist"))
        try Data(repeating: 1, count: 20).write(to: lib.appendingPathComponent("Application Scripts/\(id)/i"))

        let leftovers = ZeusRustMaintenanceBridge.scanAppLeftovers(
            homeDirectory: home.path,
            bundleID: id,
            appName: "Widget",
            nowEpochSeconds: futureNow
        )
        let buckets = Set(leftovers.map(\.bucket))
        #expect(buckets.count == 11)
        #expect(ZeusRustMaintenanceBridge.scanAppLeftovers(homeDirectory: home.path, bundleID: "../etc", appName: "Bad").isEmpty)

        // 3. Messaging Downloads scan filters by size/age and skips SQLite databases.
        try fm.createDirectory(at: lib.appendingPathComponent("Messages/Attachments/01/02"), withIntermediateDirectories: true)
        try fm.createDirectory(at: home.appendingPathComponent("Downloads/Telegram Desktop"), withIntermediateDirectories: true)
        try Data(repeating: 7, count: 4096).write(to: lib.appendingPathComponent("Messages/Attachments/01/02/photo.heic"))
        try Data(repeating: 7, count: 9000).write(to: lib.appendingPathComponent("Messages/Attachments/01/02/chat.db"))
        try Data(repeating: 8, count: 8192).write(to: home.appendingPathComponent("Downloads/Telegram Desktop/clip.mp4"))

        let downloads = ZeusRustMaintenanceBridge.scanMessagingDownloads(
            homeDirectory: home.path,
            minAgeDays: 7,
            minBytes: 1024,
            nowEpochSeconds: futureNow
        )
        #expect(downloads.count == 2)
        #expect(downloads[0].app == "Telegram" && downloads[0].name == "clip.mp4")
        #expect(downloads[1].app == "Messages" && downloads[1].name == "photo.heic")

        // 4. Swift Trash target confinement rejects symlinks (leaf and intermediate), Keychains, bucket roots, databases, and outside paths.
        try fm.createDirectory(at: lib.appendingPathComponent("Keychains"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 64).write(to: lib.appendingPathComponent("Keychains/login.keychain-db"))
        try fm.createSymbolicLink(
            at: lib.appendingPathComponent("Caches/sneaky"),
            withDestinationURL: lib.appendingPathComponent("Keychains")
        )
        #expect(MaintenanceController.isSafeUserTrashTarget(
            path: lib.appendingPathComponent("Caches/com.demo.stale").path,
            home: home.path,
            allowTelegramDownloads: false
        ))
        // Reject bucket root itself, Keychains, Apple cache, and intermediate symlink into Keychains.
        #expect(!MaintenanceController.isSafeUserTrashTarget(
            path: lib.appendingPathComponent("Caches").path,
            home: home.path,
            allowTelegramDownloads: false
        ))
        #expect(!MaintenanceController.isSafeUserTrashTarget(
            path: lib.appendingPathComponent("Keychains/login.keychain-db").path,
            home: home.path,
            allowTelegramDownloads: false
        ))
        #expect(!MaintenanceController.isSafeUserTrashTarget(
            path: lib.appendingPathComponent("Caches/com.apple.Safari").path,
            home: home.path,
            allowTelegramDownloads: false
        ))
        #expect(!MaintenanceController.isSafeUserTrashTarget(
            path: lib.appendingPathComponent("Caches/sneaky/login.keychain-db").path,
            home: home.path,
            allowTelegramDownloads: false
        ))
        #expect(!MaintenanceController.isSafeUserTrashTarget(
            path: lib.appendingPathComponent("Caches/com.evil.link").path,
            home: home.path,
            allowTelegramDownloads: false
        ))
        #expect(!MaintenanceController.isSafeUserTrashTarget(
            path: outside.appendingPathComponent("secret.bin").path,
            home: home.path,
            allowTelegramDownloads: true
        ))
        #expect(!MaintenanceController.isSafeUserTrashTarget(
            path: lib.appendingPathComponent("Messages/Attachments/01/02/chat.db").path,
            home: home.path,
            allowTelegramDownloads: true
        ))
        #expect(MaintenanceController.isSafeUserTrashTarget(
            path: home.appendingPathComponent("Downloads/Telegram Desktop/clip.mp4").path,
            home: home.path,
            allowTelegramDownloads: true
        ))
        #expect(!MaintenanceController.isSafeUserTrashTarget(
            path: home.appendingPathComponent("Downloads/Telegram Desktop/clip.mp4").path,
            home: home.path,
            allowTelegramDownloads: false
        ))

        // B4 fail-closed: empty installed bundle IDs never flag Containers as orphaned.
        let emptyInstalledScan = ZeusRustMaintenanceBridge.scanCleaner(
            homeDirectory: home.path,
            installedBundleIDs: [],
            minAgeDays: 30,
            nowEpochSeconds: futureNow
        )
        #expect(emptyInstalledScan.allSatisfy { $0.category != .orphanContainer })

        // B7: validateUninstallTarget rejects non-.app files and /System/ paths.
        #expect(MaintenanceController.shared.validateUninstallTarget(appURL: outside.appendingPathComponent("secret.bin")) != nil)
        #expect(MaintenanceController.shared.validateUninstallTarget(appURL: URL(fileURLWithPath: "/System/Applications/Safari.app")) != nil)
    }

    @Test func wave5SwitchesDefaultOffAndAreImportProtected() {
        let reminder = SettingsCatalog.option(MaintenanceModels.cleanerReminderEnabledSettingID)
        #expect(reminder != nil)
        #expect(reminder?.defaultValue == "false")
        #expect(SettingsStore.neverEnabledByImport.contains(MaintenanceModels.cleanerReminderEnabledSettingID))

        let interval = SettingsCatalog.option(MaintenanceModels.cleanerReminderIntervalSettingID)
        #expect(interval?.defaultValue == "Weekly")
    }
}
