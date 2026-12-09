import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave 1 Rust-backed utilities core policies")
struct Wave1RustUtilitiesTests {
    @Test func mouseConfigParsingAndAppExclusions() {
        #expect(MouseUtilityTransform.parseSpeed("0.5x") == 0.5)
        #expect(MouseUtilityTransform.parseSpeed("2x") == 2.0)
        #expect(MouseUtilityTransform.parseResponse("Soft") == 14.0)
        #expect(MouseUtilityTransform.parseResponse("Snappy") == 34.0)
        #expect(MouseUtilityTransform.parseLinearLines("6 lines") == 6.0)
        #expect(MouseUtilityTransform.parseDebounceMs("75 ms") == 75.0)
        #expect(MouseUtilityTransform.parseSidewaysModifierMask("Shift") == 1)
        #expect(MouseUtilityTransform.parseSidewaysModifierMask("Off") == 0)

        let excluded = MouseUtilityTransform.parseExcludedApps("Blender, com.figma.Desktop; Xcode\n")
        #expect(MouseUtilityTransform.isAppExcluded(bundleID: "com.figma.desktop", appName: nil, excluded: excluded))
        #expect(MouseUtilityTransform.isAppExcluded(bundleID: nil, appName: "Blender", excluded: excluded))
        #expect(!MouseUtilityTransform.isAppExcluded(bundleID: "com.apple.Safari", appName: "Safari", excluded: excluded))

        let linearCfg = MouseUtilityTransform.Config(reverseWheel: true, linearScroll: true, linearLines: 4)
        #expect(MouseUtilityTransform.scrollDelta(rawDeltaY: 12, isContinuous: false, config: linearCfg) == -4)
        #expect(MouseUtilityTransform.scrollDelta(rawDeltaY: 12, isContinuous: true, config: linearCfg) == 12)
    }

    @Test func mouseButtonShortcutsOverrideLegacySideButtons() {
        var cfg = MouseUtilityTransform.Config(sideButtons: true)
        #expect(cfg.binding(forButton: 3) == .back)
        #expect(cfg.binding(forButton: 4) == .forward)
        #expect(cfg.binding(forButton: 5) == .none)

        cfg.buttonShortcuts = true
        cfg.button3 = .missionControl
        cfg.button5 = .commandBar
        #expect(cfg.binding(forButton: 3) == .missionControl)
        #expect(cfg.binding(forButton: 5) == .commandBar)
    }

    @Test func dockClickModeSupportsHideMinimizeAndCycle() {
        #expect(DockUtilityPolicy.actionForDockInteraction(
            enabled: true, isMiddleClick: false, scrollDeltaY: 0,
            isAppRunning: true, isFrontmost: true, clickMode: .hide
        ) == .hideOrActivate)
        #expect(DockUtilityPolicy.actionForDockInteraction(
            enabled: true, isMiddleClick: false, scrollDeltaY: 0,
            isAppRunning: true, isFrontmost: true, clickMode: .minimize
        ) == .minimizeAll)
        #expect(DockUtilityPolicy.actionForDockInteraction(
            enabled: true, isMiddleClick: false, scrollDeltaY: 0,
            isAppRunning: true, isFrontmost: true, clickMode: .cycle
        ) == .cycleWindows)
    }

    @Test func keyboardAndShortcutRegistryPolicies() {
        #expect(KeyDebouncePolicy.parseMs("60 ms") == 60.0)
        #expect(SuperKeyPolicy.Trigger.capsLock.keyCode == 57)
        #expect(SuperKeyPolicy.Trigger.rightOption.keyCode == 61)
        #expect(SnippetAutoExpandPolicy.isSecureField(role: "AXTextField", subrole: "AXSecureTextField"))
        #expect(!SnippetAutoExpandPolicy.isSecureField(role: "AXTextField", subrole: "AXSearchField"))

        #expect(UtilityShortcutRegistry.parseBinding("Off") == nil)
        let quickPanel = UtilityShortcutRegistry.parseBinding("Control-Command-V")
        #expect(quickPanel?.keyCode == 9)
        #expect(quickPanel?.modMask == (UtilityShortcutRegistry.modControl | UtilityShortcutRegistry.modCommand))
        #expect(quickPanel?.requiresTakeover == false)

        let cmdTab = UtilityShortcutRegistry.parseBinding("Command-Tab (takeover)")
        #expect(cmdTab?.keyCode == 48)
        #expect(cmdTab?.modMask == UtilityShortcutRegistry.modCommand)
        #expect(cmdTab?.requiresTakeover == true)
    }

    @Test func windowUtilitiesPoliciesAndFrameHistory() {
        #expect(WindowUtilitiesPolicy.parseFocusDelayMs("350 ms") == 350.0)
        #expect(!WindowUtilitiesPolicy.protectsCloseKey(scopeChoice: "Quit (Cmd+Q)"))
        #expect(WindowUtilitiesPolicy.protectsCloseKey(scopeChoice: "Quit and Close (Cmd+Q, Cmd+W)"))
        #expect(WindowUtilitiesPolicy.QuitProtectionMode.parse("Double Press") == .doublePress)
        #expect(WindowUtilitiesPolicy.QuitProtectionMode.parse("Hold Option") == .extraModifier)

        // Quit-on-close never quits Finder, Dock, or Zeus.
        #expect(!WindowUtilitiesPolicy.shouldQuitOnClose(
            bundleID: "com.apple.finder", appName: "Finder",
            configuredRaw: "Finder, Preview", ownBundleID: "com.zeus.app", remainingStandardWindows: 0
        ))
        #expect(WindowUtilitiesPolicy.shouldQuitOnClose(
            bundleID: "com.apple.Preview", appName: "Preview",
            configuredRaw: "Finder, Preview", ownBundleID: "com.zeus.app", remainingStandardWindows: 0
        ))
        #expect(!WindowUtilitiesPolicy.shouldQuitOnClose(
            bundleID: "com.apple.Preview", appName: "Preview",
            configuredRaw: "Preview", ownBundleID: "com.zeus.app", remainingStandardWindows: 1
        ))

        // Frame history deduplicates consecutive identical frames and caps depth.
        var history = WindowFrameHistory()
        let f1 = TileRect(x: 10, y: 20, width: 600, height: 400)
        let f2 = TileRect(x: 100, y: 50, width: 800, height: 600)
        history.record(windowKey: "42:wid:9", frame: f1)
        history.record(windowKey: "42:wid:9", frame: f1)
        #expect(history.depth(for: "42:wid:9") == 1)
        history.record(windowKey: "42:wid:9", frame: f2)
        #expect(history.pop(windowKey: "42:wid:9") == f2)
        #expect(history.pop(windowKey: "42:wid:9") == f1)
        #expect(history.pop(windowKey: "42:wid:9") == nil)
    }

    @Test func appWindowSwitcherFiltersByQueryAndDisplay() {
        let entries = [
            AppWindowSwitcherPolicy.Entry(id: "1", pid: 10, bundleID: "com.apple.Safari", appName: "Safari", windowTitle: "Zeus PR", displayID: 1, displayName: "Built-in", cgWindowID: 100),
            AppWindowSwitcherPolicy.Entry(id: "2", pid: 20, bundleID: "com.apple.dt.Xcode", appName: "Xcode", windowTitle: "Package.swift", displayID: 2, displayName: "Studio Display", cgWindowID: 200),
        ]
        #expect(AppWindowSwitcherPolicy.filter(entries: entries, query: "zeus", displayID: nil).map(\.id) == ["1"])
        #expect(AppWindowSwitcherPolicy.filter(entries: entries, query: "", displayID: 2).map(\.id) == ["2"])
        #expect(AppWindowSwitcherPolicy.filter(entries: entries, query: "xcode", displayID: 1).isEmpty)
    }

    @Test func mouseScrollSpeedZoomCustomShortcutsAndSideWheel() {
        #expect(MouseUtilityTransform.parseSpeed("2.5x") == 2.5)
        #expect(MouseUtilityTransform.parseZoomModifierMask("Option") == 4)
        #expect(MouseUtilityTransform.parseZoomModifierMask("Control") == 2)
        #expect(MouseUtilityTransform.parseZoomModifierMask("Command") == 8)

        let speedCfg = MouseUtilityTransform.Config(smoothScroll: false, smoothSpeed: 2.0)
        #expect(speedCfg.needsEventTap)
        #expect(MouseUtilityTransform.scrollDelta(rawDeltaY: 3, isContinuous: false, config: speedCfg) == 6)
        #expect(MouseUtilityTransform.scrollDelta(rawDeltaY: 3, isContinuous: true, config: speedCfg) == 3)

        let zoomCfg = MouseUtilityTransform.Config(scrollZoom: true, zoomModifierMask: 4)
        #expect(zoomCfg.needsEventTap)

        let threeFingerCfg = MouseUtilityTransform.Config(threeFingerMiddleClick: true)
        #expect(threeFingerCfg.needsEventTap)

        let parsed = MouseUtilityTransform.CustomShortcut.parse("Command-Shift-T")
        #expect(parsed?.keyCode == 17)
        #expect(parsed?.modMask == (UtilityShortcutRegistry.modCommand | UtilityShortcutRegistry.modShift))
        let minusPlus = MouseUtilityTransform.CustomShortcut.parse("Cmd+-")
        #expect(minusPlus?.keyCode == 27)
        #expect(minusPlus?.modMask == UtilityShortcutRegistry.modCommand)
        let minusDash = MouseUtilityTransform.CustomShortcut.parse("Command--")
        #expect(minusDash?.keyCode == 27)
        #expect(minusDash?.modMask == UtilityShortcutRegistry.modCommand)
        #expect(MouseUtilityTransform.CustomShortcut.parse("") == nil)
        #expect(MouseUtilityTransform.CustomShortcut.parse("NotAKey") == nil)

        let gatedSideWheelCfg = MouseUtilityTransform.Config(
            buttonShortcuts: false,
            sideWheelLeft: .previousSpace,
            sideWheelRight: .nextSpace
        )
        #expect(!gatedSideWheelCfg.needsEventTap)

        let sideWheelCfg = MouseUtilityTransform.Config(
            buttonShortcuts: true,
            sideWheelLeft: .previousSpace,
            sideWheelRight: .nextSpace
        )
        #expect(sideWheelCfg.needsEventTap)
        #expect(sideWheelCfg.sideWheelLeft == .previousSpace)
        #expect(sideWheelCfg.sideWheelRight == .nextSpace)
    }

    @Test func superKeyRightModifiersCustomTapAndAllUtilityShortcutsParse() {
        #expect(SuperKeyPolicy.Trigger.rightControl.keyCode == 62)
        #expect(SuperKeyPolicy.Trigger.rightShift.keyCode == 60)
        #expect(SuperKeyPolicy.TapAction(rawValue: "Custom Shortcut") == .customShortcut)

        for action in UtilityShortcutRegistry.ActionID.allCases {
            for choice in action.choices where choice != "Off" {
                let parsed = UtilityShortcutRegistry.parseBinding(choice)
                #expect(parsed != nil)
            }
        }
        #expect(WindowUtilitiesPolicy.ModifierDragPreset.parse("Control + Option") == .controlOption)
        #expect(WindowUtilitiesPolicy.ModifierDragPreset.parse("Command + Option") == .commandOption)
        #expect(WindowUtilitiesPolicy.ModifierDragPreset.parse("Command + Shift") == .commandShift)
        #expect(WindowUtilitiesPolicy.ModifierDragPreset.parse("unknown") == .controlOption)
    }
}
