import AppKit
import Foundation
import Testing
@testable import Zeus
@testable import ZeusCore

@Suite("Hardening, concurrency safety, keyboard & craft proofs")
@MainActor
struct HardeningAndCraftProofTests {
    @Test func maintenanceStaleUninstallCallbackIsRejectedAfterClear() {
        let controller = MaintenanceController.shared
        controller.clearPendingUninstall()
        defer { controller.clearPendingUninstall() }

        let staleGen = controller.currentUninstallGeneration
        let appA = MaintenanceModels.InstalledAppSummary(
            bundleID: "com.example.alpha",
            name: "Alpha",
            version: "1.0",
            path: "/Applications/Alpha.app",
            sizeBytes: 1024
        )
        let leftoverA = [
            MaintenanceModels.AppLeftoverItem(
                bucket: "Caches",
                name: "com.example.alpha",
                path: "/tmp/zeus-test-alpha",
                bytes: 512,
                ageDays: 2
            ),
        ]

        // Clearing pending uninstall bumps the generation, invalidating any in-flight leftover scan for Alpha.
        controller.clearPendingUninstall()
        let appliedStale = controller.applyPendingUninstallIfCurrent(
            generation: staleGen,
            app: appA,
            leftovers: leftoverA
        )
        #expect(!appliedStale)
        #expect(controller.pendingUninstallApp == nil)
        #expect(controller.pendingUninstallLeftovers.isEmpty)

        // A scan matching the current generation applies cleanly.
        let currentGen = controller.currentUninstallGeneration
        let appB = MaintenanceModels.InstalledAppSummary(
            bundleID: "com.example.beta",
            name: "Beta",
            version: "2.0",
            path: "/Applications/Beta.app",
            sizeBytes: 2048
        )
        let appliedCurrent = controller.applyPendingUninstallIfCurrent(
            generation: currentGen,
            app: appB,
            leftovers: []
        )
        #expect(appliedCurrent)
        #expect(controller.pendingUninstallApp?.bundleID == "com.example.beta")
    }

    @Test func maintenanceOrderedBusyTasksPreserveOuterSpinnerWhenInnerFinishes() {
        let controller = MaintenanceController.shared
        let outer = controller.beginBusyTask("Checking updates…")
        let inner = controller.beginBusyTask("Scanning ports…")
        defer {
            controller.endBusyTask(inner)
            controller.endBusyTask(outer)
        }

        #expect(controller.busyMessage == "Scanning ports…")
        controller.endBusyTask(inner)
        #expect(controller.busyMessage == "Checking updates…")
        controller.endBusyTask(outer)
        #expect(controller.busyMessage == nil)
        // Ending an unknown token is a safe no-op.
        controller.endBusyTask(UUID())
        #expect(controller.busyMessage == nil)
    }

    @Test func appWindowSwitcherSwallowsCommandQWMWhenEmptyAndRespectsToggle() {
        let switcher = AppWindowSwitcherController.shared
        switcher.close()
        defer { switcher.close() }

        // Default setting is off, so open() must never show the HUD.
        let store = SettingsStore.shared
        let previous = store.string(WindowUtilitiesPolicy.appSwitcherSettingID)
        store.set(WindowUtilitiesPolicy.appSwitcherSettingID, "false")
        defer { store.set(WindowUtilitiesPolicy.appSwitcherSettingID, previous) }

        switcher.open()
        #expect(!switcher.isVisible)
        #expect(!switcher.handleKeyDown(keyCode: 12, flags: .command))

        // While visible, Cmd+Q (12), Cmd+W (13), and Cmd+M (46) must always be consumed even when entries is empty
        // so Cmd+Q can never fall through to terminate Zeus.
        #expect(switcher.entries.isEmpty)
        #expect(switcher.handleVisibleKeyDown(keyCode: 12, flags: .command))
        #expect(switcher.handleVisibleKeyDown(keyCode: 13, flags: .command))
        #expect(switcher.handleVisibleKeyDown(keyCode: 46, flags: .command))
        // Plain letter typing must not be swallowed so the search field keeps receiving characters.
        #expect(!switcher.handleVisibleKeyDown(keyCode: 0, flags: []))
    }

    @Test func quickUtilitiesRadialSubmenuTracksParentTitleAndEscPopsFirst() {
        let quick = QuickUtilitiesController.shared
        quick.closeRadialMenu()
        defer { quick.closeRadialMenu() }

        let parent = RadialMenuProfilePolicy.Sector(
            id: "snapGroup",
            title: "Window Snap",
            symbol: "rectangle.split.2x2",
            submenu: [
                RadialMenuProfilePolicy.Sector(id: "snapLeft", title: "Left Half", symbol: "rectangle.lefthalf.filled"),
                RadialMenuProfilePolicy.Sector(id: "snapRight", title: "Right Half", symbol: "rectangle.righthalf.filled"),
            ]
        )

        quick.triggerRadialSector(parent)
        #expect(quick.radialActiveSubmenu?.count == 2)
        #expect(quick.radialSubmenuTitle == "Window Snap")

        // Esc pops the submenu first rather than tearing down the whole menu state immediately.
        quick.handleRadialEscape()
        #expect(quick.radialActiveSubmenu == nil)
        #expect(quick.radialSubmenuTitle == nil)

        // Refreshing live Quick Toggles state is safe to invoke on demand.
        quick.refreshToggleStates()
    }

    @Test func quickPanelGridNavigationWrapsCleanlyAcrossTiles() {
        let panel = QuickPanelController.shared
        let total = QuickPanelPolicy.defaultTiles.count
        #expect(total == 8)

        let start = panel.selectedIndex
        panel.moveSelection(delta: 1)
        #expect(panel.selectedIndex == (start + 1) % total)
        panel.moveSelection(delta: -1)
        #expect(panel.selectedIndex == start)
        panel.moveSelection(delta: 4)
        #expect(panel.selectedIndex == (start + 4) % total)
        panel.moveSelection(delta: -4)
        #expect(panel.selectedIndex == start)
    }

    @Test func captureEditorStopScrollingAndWatermarkDebounceAreSafeWhenIdle() {
        let capture = CaptureEditorController.shared
        capture.stopScrollingCapture()
        #expect(!capture.isScrollingCapture)
        let prev = capture.state.watermark.text
        defer { capture.setWatermarkTextDebounced(prev) }
        capture.setWatermarkTextDebounced("Zeus Draft")
        #expect(capture.state.watermark.text == "Zeus Draft")
    }

    @Test func mediaToolsCancelWhenIdleIsSafeNoOp() {
        let media = MediaToolsController.shared
        #expect(!media.busy)
        media.cancelActiveJob()
        #expect(!media.busy)
    }

    @Test func logWatcherCreateStopAndDeinitAreIdempotentWithoutUseAfterFree() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-logwatcher-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var watcher = LogWatcher(roots: [tempDir], latency: 0.05)
        #expect(watcher != nil)
        try Data("line\n".utf8).write(to: tempDir.appendingPathComponent("session.jsonl"))
        watcher?.stop()
        watcher?.stop()
        watcher = nil
    }

    @Test func liveWindowThemeAndCheckNowAreShownWhileSafetySwitchesStayImportProtected() {
        let windowTheme = SettingsCatalog.option("general.windowTheme")
        #expect(windowTheme?.state == .live)
        #expect(windowTheme?.isShown == true)
        #expect(windowTheme?.defaultValue == "System")

        let checkNow = SettingsCatalog.option("about.checkNow")
        #expect(checkNow?.state == .live)
        #expect(checkNow?.isShown == true)

        let switcher = SettingsCatalog.option(WindowUtilitiesPolicy.appSwitcherSettingID)
        #expect(switcher?.defaultValue == "false")
        #expect(SettingsStore.neverEnabledByImport.contains(WindowUtilitiesPolicy.appSwitcherSettingID))
        #expect(SettingsStore.neverEnabledByImport.contains("about.autoUpdate"))
        #expect(SettingsStore.neverImportedOptionIDs.contains("about.updateFeedURL"))
    }
}
