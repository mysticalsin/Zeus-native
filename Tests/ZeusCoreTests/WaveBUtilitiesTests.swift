import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave B Wallpaper, Notch, Hardware Telemetry, Fan Curve, Process Killer, Hub & Permissions Policies")
struct WaveBUtilitiesTests {
    @Test func wallpaperPolicyFiltersImagesCyclesAndSelectsAppearance() {
        #expect(WallpaperPolicy.isImageFile("/Pictures/sunset.HEIC"))
        #expect(WallpaperPolicy.isImageFile("/Pictures/bg.png"))
        #expect(!WallpaperPolicy.isImageFile("/Pictures/notes.txt"))
        #expect(!WallpaperPolicy.isImageFile("/Pictures/.hidden.jpg"))

        let list = ["/w/b.png", "/w/a.jpg", "/w/c.webp", "/w/readme.md"]
        #expect(WallpaperPolicy.nextWallpaper(from: list, currentPath: nil) == "/w/a.jpg")
        #expect(WallpaperPolicy.nextWallpaper(from: list, currentPath: "/w/a.jpg") == "/w/b.png")
        #expect(WallpaperPolicy.nextWallpaper(from: list, currentPath: "/w/c.webp") == "/w/a.jpg")
        #expect(WallpaperPolicy.nextWallpaper(from: list, currentPath: "/w/a.jpg", step: -1) == "/w/c.webp")

        #expect(WallpaperPolicy.appearanceWallpaper(isDark: true, lightPath: "/l.png", darkPath: "/d.png") == "/d.png")
        #expect(WallpaperPolicy.appearanceWallpaper(isDark: false, lightPath: "/l.png", darkPath: "/d.png") == "/l.png")
        #expect(WallpaperPolicy.appearanceWallpaper(isDark: true, lightPath: "/l.png", darkPath: " ") == nil)

        #expect(WallpaperPolicy.Scaling.parse("Fit") == .fit)
        #expect(WallpaperPolicy.Scaling.parse("unknown") == .fill)
        #expect(WallpaperPolicy.RotationInterval.parse("30 min").seconds == 1800)
        #expect(WallpaperPolicy.RotationInterval.parse("Off").seconds == nil)
    }

    @Test func connectedDevicesPolicyThresholdAndSorting() {
        #expect(ConnectedDevicesPolicy.parseThreshold("Off") == 0)
        #expect(ConnectedDevicesPolicy.parseThreshold("20%") == 20)
        #expect(ConnectedDevicesPolicy.parseThreshold("15%") == 15)

        let devices = [
            ConnectedDevicesPolicy.Device(id: "usb:1", name: "Studio Dock", kind: .usb),
            ConnectedDevicesPolicy.Device(id: "bt:1", name: "Magic Keyboard", kind: .bluetooth, batteryPercent: 12),
            ConnectedDevicesPolicy.Device(id: "bt:2", name: "Magic Mouse", kind: .bluetooth, batteryPercent: 64),
            ConnectedDevicesPolicy.Device(id: "tb:1", name: "Pro Display", kind: .thunderbolt),
        ]
        let sorted = ConnectedDevicesPolicy.sorted(devices)
        #expect(sorted.first?.kind == .bluetooth)
        #expect(sorted.first?.batteryPercent != nil)

        let low = ConnectedDevicesPolicy.lowBatteryDevices(in: devices, threshold: 15)
        #expect(low.map(\.name) == ["Magic Keyboard"])
        let noneWhenOff = ConnectedDevicesPolicy.lowBatteryDevices(in: devices, threshold: 0)
        #expect(noneWhenOff.isEmpty)
    }

    @Test func notchQueueWatchGesturesAndDownloadsProgressPolicies() {
        let rows = "2\tStarlight\tMuse\tBlack Holes\t240\n3\tSupermassive\tMuse\tBlack Holes\t209\n"
        let tracks = NotchQueuePolicy.parseAppleScriptRows(rows)
        #expect(tracks.count == 2)
        #expect(tracks[0].index == 2)
        #expect(tracks[0].title == "Starlight")
        #expect(tracks[1].durationSeconds == 209)

        #expect(NotchWatchPolicy.extractFirstNumber(from: "Progress: 98.5% complete") == 98.5)
        #expect(NotchWatchPolicy.extractFirstNumber(from: "$1,250.25") == 1250.25)

        let changed = NotchWatchPolicy.evaluate(
            rule: .changes, previousHash: 10, currentHash: 20,
            previousText: "Building", currentText: "Done",
            matchText: "", thresholdValue: nil, settledCount: 0
        )
        #expect(changed.triggered)

        let settle1 = NotchWatchPolicy.evaluate(
            rule: .settles, previousHash: 10, currentHash: 10,
            previousText: "Idle", currentText: "Idle",
            matchText: "", thresholdValue: nil, settledCount: 1, requiredQuietSamples: 2
        )
        #expect(settle1.triggered)

        let contains = NotchWatchPolicy.evaluate(
            rule: .contains, previousHash: 10, currentHash: 10,
            previousText: "Running", currentText: "Build Succeeded in 4s",
            matchText: "succeeded", thresholdValue: nil, settledCount: 0
        )
        #expect(contains.triggered)

        let reaches = NotchWatchPolicy.evaluate(
            rule: .reaches, previousHash: 10, currentHash: 10,
            previousText: "99%", currentText: "100% finished",
            matchText: "", thresholdValue: 100, settledCount: 0
        )
        #expect(reaches.triggered)

        #expect(NotchGesturesPolicy.classify(enabled: false, deltaX: 0, deltaY: 40, isOpen: false, hasActiveMedia: false) == .none)
        #expect(NotchGesturesPolicy.classify(enabled: true, deltaX: 0, deltaY: 30, isOpen: false, hasActiveMedia: false) == .open)
        #expect(NotchGesturesPolicy.classify(enabled: true, deltaX: 0, deltaY: -30, isOpen: true, hasActiveMedia: false) == .close)
        #expect(NotchGesturesPolicy.classify(enabled: true, deltaX: -30, deltaY: 0, isOpen: false, hasActiveMedia: true) == .nextTrack)
        #expect(NotchGesturesPolicy.classify(enabled: true, deltaX: 30, deltaY: 0, isOpen: true, hasActiveMedia: false) == .previousTab)

        #expect(NotchDownloadsProgressPolicy.isInProgressFile("Installer.dmg.crdownload"))
        #expect(!NotchDownloadsProgressPolicy.isInProgressFile("Installer.dmg"))
        #expect(NotchDownloadsProgressPolicy.displayName(for: "Archive.zip.download") == "Archive.zip")
    }

    @Test func utilityHubPresetsKeepUnsafeTogglesExplicit() {
        let minimalPlan = UtilityHubPolicy.plan(applying: .minimal) { $0 == QuickPanelPolicy.enabledSettingID }
        #expect(minimalPlan.toEnable.isEmpty)
        #expect(minimalPlan.toDisable == [QuickPanelPolicy.enabledSettingID])

        let proPlan = UtilityHubPolicy.plan(applying: .windowInputPro) { _ in false }
        let includesQuickPanel = proPlan.toEnable.contains(QuickPanelPolicy.enabledSettingID)
        #expect(includesQuickPanel)

        let allSafe = UtilityHubPolicy.Preset.allUtilities.enabledIDs
        #expect(!allSafe.contains(FanControlPolicy.enabledSettingID))
        #expect(!allSafe.contains(DisplayDeskHardwarePolicy.xdrHeadroomSettingID))
        #expect(!allSafe.contains(NotchWatchPolicy.enabledSettingID))
        #expect(!allSafe.contains(WallpaperPolicy.enabledSettingID))

        let count = UtilityHubPolicy.activeCount(in: .toolsCapture) { $0 == QuickPanelPolicy.enabledSettingID }
        #expect(count == 1)
    }

    @Test func processKillerParserProtectionAndSorting() {
        #expect(!MaintenanceModels.RunningProcessItem.canSafelyStop(pid: 1, name: "launchd", ownPID: 500))
        #expect(!MaintenanceModels.RunningProcessItem.canSafelyStop(pid: 500, name: "Zeus", ownPID: 500))
        #expect(!MaintenanceModels.RunningProcessItem.canSafelyStop(pid: 88, name: "WindowServer", ownPID: 500))
        #expect(MaintenanceModels.RunningProcessItem.canSafelyStop(pid: 912, name: "node", ownPID: 500))

        let ps = """
          1  0.1  1024 /sbin/launchd
        912 45.2 204800 /usr/local/bin/node server.js
        915 12.0 512000 /Applications/Safari.app/Contents/MacOS/Safari
        """
        let parsed = MaintenanceModels.parsePsProcesses(ps, ownPID: 500)
        #expect(parsed.count == 3)
        let byCPU = MaintenanceModels.filterProcesses(parsed, query: "", sort: .cpu)
        #expect(byCPU.first?.pid == 912)
        let byMem = MaintenanceModels.filterProcesses(parsed, query: "", sort: .memory)
        #expect(byMem.first?.pid == 915)
        let queried = MaintenanceModels.filterProcesses(parsed, query: "server.js", sort: .name)
        #expect(queried.map(\.pid) == [912])
    }

    @Test func quickPanelAndCustomRadialMenuCodecs() {
        let tiles = [
            QuickPanelPolicy.Tile(id: "app1", title: "Safari", symbol: "safari", shortcutHint: "", kind: .app, target: "/Applications/Safari.app"),
            QuickPanelPolicy.Tile(id: "url1", title: "Docs", symbol: "globe", shortcutHint: "", kind: .url, target: "https://swift.org"),
        ]
        let encoded = QuickPanelPolicy.encodeTiles(tiles)
        #expect(encoded != nil)
        let decoded = encoded.flatMap(QuickPanelPolicy.decodeTiles)
        #expect(decoded?.count == 2)
        #expect(decoded?[0].shortcutHint == "1")
        #expect(decoded?[1].shortcutHint == "2")
        #expect(decoded?[1].kind == .url)

        let custom = RadialMenuProfilePolicy.CustomProfile(
            id: "dev",
            name: "Dev Flow",
            sectors: [
                RadialMenuProfilePolicy.Sector(id: "s1", title: "Run Tests", symbol: "bolt.fill", kind: .shortcut, target: "Run Suite"),
            ]
        )
        let data = RadialMenuProfilePolicy.encodeCustomProfiles([custom])
        let restored = data.map(RadialMenuProfilePolicy.decodeCustomProfiles) ?? []
        #expect(restored.count == 1)
        let names = RadialMenuProfilePolicy.allProfileNames(customProfiles: restored)
        #expect(names.contains("Dev Flow"))
        let sectors = RadialMenuProfilePolicy.sectors(forProfile: "Dev Flow", customProfiles: restored)
        #expect(sectors.first?.kind == .shortcut)
        #expect(sectors.first?.target == "Run Suite")
    }

    @Test func fanCustomCurvePerFanOverridesAndTelemetryBatteryAlerts() {
        let pts = FanControlPolicy.parseCustomCurve("40:0,60:50,80:100")
        #expect(pts.count == 3)
        #expect(abs(FanControlPolicy.interpolatedFraction(tempC: 50, points: pts) - 0.25) < 0.001)
        #expect(abs(FanControlPolicy.interpolatedFraction(tempC: 70, points: pts) - 0.75) < 0.001)
        #expect(FanControlPolicy.serializeCustomCurve(pts) == "40:0,60:50,80:100")

        let overrides = FanControlPolicy.parsePerFanManual("0:3200,1:2600,9:9999")
        #expect(overrides == [0: 3200, 1: 2600])
        #expect(FanControlPolicy.serializePerFanManual(overrides) == "0:3200,1:2600")

        let vols = [
            SystemTelemetryAlerts.DiskVolume(name: "Macintosh HD", mountPath: "/", freeBytes: 100, totalBytes: 1000),
            SystemTelemetryAlerts.DiskVolume(name: "TimeMachine", mountPath: "/Volumes/TimeMachine", freeBytes: 50, totalBytes: 500, isInternal: false),
        ]
        let kept = SystemTelemetryAlerts.filterVolumes(vols, excludedRaw: "TimeMachine")
        #expect(kept.map(\.name) == ["Macintosh HD"])

        #expect(SystemTelemetryAlerts.parseBatteryTempC("43°C") == 43)
        #expect(SystemTelemetryAlerts.parseBatteryTempC("Off") == nil)

        var evaluator = SystemTelemetryAlerts.Evaluator(thresholds: .init(batteryTempCelsius: 42, sustainedSamples: 2))
        let warm = SystemTelemetryAlerts.Sample(batteryTemperatureCelsius: 45.0)
        #expect(evaluator.evaluate(warm, enabled: true, at: Date(timeIntervalSince1970: 10)).isEmpty)
        let fired = evaluator.evaluate(warm, enabled: true, at: Date(timeIntervalSince1970: 15))
        #expect(fired.map(\.kind) == [.highBatteryThermal])
    }

    @Test func usagePricingLatestModelsAndPermissionConsumers() {
        let pricing = UsagePricing.standard
        #expect(pricing.price(for: "claude-opus-4-6-20260101")?.input == 5)
        #expect(pricing.price(for: "claude-sonnet-4-5")?.input == 3)
        #expect(pricing.price(for: "gpt-4.1-mini")?.input == 0.40)
        #expect(pricing.price(for: "gpt-4.1-nano")?.input == 0.10)
        #expect(pricing.price(for: "gpt-4.1")?.input == 2.00)

        let active = PermissionAuditPolicy.ActiveFeatures(
            systemAudioFeatures: true,
            filesFeatures: true,
            recordlyFeatures: true,
            notchWatchFeatures: true
        )
        let screenConsumers = PermissionAuditPolicy.activeConsumers(for: .screen, activeFeatures: active)
        #expect(screenConsumers.contains("Screen Recorder"))
        #expect(screenConsumers.contains("Notch Region Watch"))
        let sysAudioConsumers = PermissionAuditPolicy.activeConsumers(for: .systemAudio, activeFeatures: active)
        #expect(sysAudioConsumers.contains("Per-app Sound Desk"))
        let fileConsumers = PermissionAuditPolicy.activeConsumers(for: .filesAndFolders, activeFeatures: active)
        #expect(!fileConsumers.isEmpty)
    }

    @Test func portableDotfilesSanitizersStripAppsShortcutsAndNestedSubmenus() {
        let tiles: [QuickPanelPolicy.Tile] = [
            .init(id: "commandBar", title: "Search", symbol: "magnifyingglass", shortcutHint: "1", kind: .builtIn),
            .init(id: "app1", title: "Safari", symbol: "app", shortcutHint: "2", kind: .app, target: "/Applications/Safari.app"),
            .init(id: "file1", title: "Secret", symbol: "doc", shortcutHint: "3", kind: .file, target: "/Users/me/secret.txt"),
            .init(id: "http1", title: "Insecure", symbol: "globe", shortcutHint: "4", kind: .url, target: "http://example.com"),
            .init(id: "https1", title: "Docs", symbol: "globe", shortcutHint: "5", kind: .url, target: "https://example.com"),
        ]
        let safeTiles = QuickPanelPolicy.portableTiles(tiles)
        #expect(safeTiles.map(\.id) == ["commandBar", "https1"])

        let profiles: [RadialMenuProfilePolicy.CustomProfile] = [
            .init(
                id: "p1",
                name: "Mixed",
                sectors: [
                    .init(id: "ocr", title: "OCR", symbol: "text.viewfinder", kind: .builtIn),
                    .init(id: "runApp", title: "App", symbol: "app", kind: .app, target: "/Applications/Terminal.app"),
                    .init(id: "runSC", title: "Shortcut", symbol: "bolt", kind: .shortcut, target: "Danger"),
                    .init(
                        id: "sub1",
                        title: "Sub",
                        symbol: "folder",
                        kind: .submenu,
                        submenu: [
                            .init(id: "nestedApp", title: "App", symbol: "app", kind: .app, target: "/Applications/Safari.app"),
                            .init(id: "nestedSC", title: "SC", symbol: "bolt", kind: .shortcut, target: "RunMe"),
                            .init(id: "fill", title: "Fill", symbol: "macwindow", kind: .builtIn),
                        ]
                    ),
                    .init(
                        id: "subEmpty",
                        title: "AllUnsafe",
                        symbol: "folder",
                        kind: .submenu,
                        submenu: [
                            .init(id: "onlySC", title: "SC", symbol: "bolt", kind: .shortcut, target: "Evil"),
                        ]
                    ),
                ]
            )
        ]
        let safeProfiles = RadialMenuProfilePolicy.portableProfiles(profiles)
        #expect(safeProfiles.count == 1)
        #expect(safeProfiles[0].sectors.map(\.id) == ["ocr", "sub1"])
        #expect(safeProfiles[0].sectors[1].submenu.map(\.id) == ["fill"])
    }
}
