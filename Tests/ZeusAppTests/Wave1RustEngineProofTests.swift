import Foundation
import Testing
@testable import Zeus
import ZeusCore

@Suite("Wave 1 Rust FFI bridge and default-off/import-safety proof")
struct Wave1RustEngineProofTests {
    @Test func rustFFIInputDSPAndWindowGeometryRoundTrip() {
        let cfg = MouseUtilityTransform.Config(
            reverseWheel: true,
            reverseHorizontal: false,
            smoothScroll: true,
            smoothSpeed: 1.5,
            smoothResponse: 22.0,
            linearScroll: true,
            linearLines: 4.0,
            sidewaysModifierMask: UtilityShortcutRegistry.modShift
        )
        let sideways = ZeusRustScroll.transform(
            rawY: 9, rawX: 0, isContinuous: false,
            modifiers: UtilityShortcutRegistry.modShift,
            config: cfg, reduceMotion: false, excludedApp: false
        )
        #expect(sideways.changed)
        #expect(sideways.deltaY == 0)
        #expect(sideways.deltaX == -4)

        let smooth = RustSmoothScroll2D()
        smooth.configure(speed: 1.0, response: 22.0)
        let imm = smooth.addImpulse(ticksY: 1, ticksX: 0, reduceMotion: true)
        #expect(imm.immediate?.0 == 36.0)
        #expect(!imm.needsTimer)

        let mDebounce = RustMouseDebounce()
        #expect(!mDebounce.shouldDropDown(button: 0, now: 1.000, windowMs: 45))
        #expect(mDebounce.shouldDropDown(button: 0, now: 1.020, windowMs: 45))
        #expect(mDebounce.shouldDropUp(button: 0))

        let kDebounce = RustKeyDebounce()
        #expect(!kDebounce.shouldDrop(keyCode: 12, isAutorepeat: false, now: 2.000, windowMs: 40))
        #expect(kDebounce.shouldDrop(keyCode: 12, isAutorepeat: false, now: 2.015, windowMs: 40))
        #expect(!kDebounce.shouldDrop(keyCode: 12, isAutorepeat: true, now: 2.020, windowMs: 40))

        let superKey = RustSuperKey()
        #expect(superKey.onTriggerDown(now: 1.0, excludedApp: false) == .consumeTrigger)
        #expect(superKey.onTriggerUp(now: 1.1, excludedApp: false) == .emitTapAction)

        let quitProtect = RustQuitProtection()
        let first = quitProtect.onKeyDown(keyCode: 12, isAutorepeat: false, modifiers: UtilityShortcutRegistry.modCommand, now: 5.0, mode: .doublePress)
        #expect(first.action == 1)
        let second = quitProtect.onKeyDown(keyCode: 12, isAutorepeat: false, modifiers: UtilityShortcutRegistry.modCommand, now: 5.2, mode: .doublePress)
        #expect(second.action == 2)
        // Verify hold mode cancel + autorepeat latch
        let holdStart = quitProtect.onKeyDown(keyCode: 12, isAutorepeat: false, modifiers: UtilityShortcutRegistry.modCommand, now: 10.0, mode: .hold)
        #expect(holdStart.action == 1)
        quitProtect.cancelHold()
        let holdRestart = quitProtect.onKeyDown(keyCode: 12, isAutorepeat: false, modifiers: UtilityShortcutRegistry.modCommand, now: 10.1, mode: .hold)
        #expect(holdRestart.action == 1)
        let holdComplete = quitProtect.onKeyDown(keyCode: 12, isAutorepeat: true, modifiers: UtilityShortcutRegistry.modCommand, now: 10.9, mode: .hold)
        #expect(holdComplete.action == 2)
        let holdLatched = quitProtect.onKeyDown(keyCode: 12, isAutorepeat: true, modifiers: UtilityShortcutRegistry.modCommand, now: 11.0, mode: .hold)
        #expect(holdLatched.action == 3)

        let gesture = RustButtonGesture()
        gesture.onDown(button: 3, x: 100, y: 100)
        #expect(gesture.onDrag(button: 3, x: 170, y: 100) == .right)
        #expect(gesture.onUp(button: 3) == .none)

        let focus = RustFocusFollowsMouse()
        #expect(focus.update(hoveredWindow: 77, now: 1.0, delayMs: 150, suppressed: false) == 0)
        #expect(focus.update(hoveredWindow: 77, now: 1.2, delayMs: 150, suppressed: false) == 77)

        let ring = RustSnippetRing()
        for scalar in ";hi".unicodeScalars { ring.push(scalar: scalar.value) }
        let matched = ring.matchLongest(triggers: [";hi", ";hello"])
        #expect(matched?.index == 0)
        #expect(matched?.charCount == 3)
        let encodedMatched = ring.matchLongest(encodedUTF8: Array(";hi\0;hello".utf8))
        #expect(encodedMatched?.index == 0)
        #expect(encodedMatched?.charCount == 3)

        let vis = TileRect(x: 0, y: 25, width: 1440, height: 875)
        let left = ZeusRustWindows.snapFrame(zone: .leftHalf, visible: vis, gap: 0)
        #expect(left.x == 0 && left.width == 720)
        #expect(ZeusRustWindows.edgeSnapZone(px: 4, py: 400, visible: vis) == .leftHalf)
        #expect(ZeusRustWindows.dockCycleNext(count: 3, current: 2) == 0)
    }

    @MainActor
    @Test func everyWave1SwitchDefaultsOffAndIsImportProtected() {
        let wave1Toggles = [
            "windows.appSwitcher",
            "windows.edgeSnap",
            "windows.modifierDrag",
            "windows.greenButtonMaximize",
            "windows.fixedSpaceOrder",
            "windows.focusFollowsMouse",
            "windows.quitOnClose",
            "windows.quitProtection",
            "mouse.reverseHorizontal",
            "mouse.linearScroll",
            "mouse.buttonShortcuts",
            "mouse.buttonDragGestures",
            "mouse.threeFingerMiddleClick",
            "keyboard.debounce",
            "keyboard.superKey",
            "snippets.autoExpand",
            "shortcuts.takeoverMacOS",
        ]
        for key in wave1Toggles {
            let option = SettingsCatalog.option(key)
            #expect(option != nil, "Missing catalog option \(key)")
            #expect(option?.defaultValue == "false", "\(key) must default to false")
            #expect(SettingsStore.neverEnabledByImport.contains(key), "\(key) must be protected against import")
        }

        // Verify string choices that install event taps default to "Off" and are rejected by import.
        let tapChoices = [MouseUtilityTransform.sidewaysModifierSettingID]
            + UtilityShortcutRegistry.ActionID.allCases.map(\.settingID)
        for key in tapChoices {
            let option = SettingsCatalog.option(key)
            #expect(option != nil, "Missing catalog option \(key)")
            #expect(option?.defaultValue == "Off", "\(key) must default to Off")
            let disallowed = SettingsStore.neverChosenByImport[key] ?? []
            #expect(!disallowed.isEmpty, "\(key) must reject non-Off values on import")
            #expect(!disallowed.contains("Off"), "\(key) must allow Off on import")
        }
    }
}
