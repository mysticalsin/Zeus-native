#!/usr/bin/env python3
"""Closed-loop regression guards for Wave 6 (Canopy, Earbuds, Banner Safety & Menu Bar Toolkit)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


class Wave6CanopyMenuBarTests(unittest.TestCase):
    def test_banner_auto_dismisser_fails_closed_via_matcher_and_decision(self):
        dismisser = read("Sources/Zeus/App/BannerAutoDismisser.swift")
        self.assertIn("BannerDismissMatcher.match(", dismisser)
        self.assertIn("BannerDismissDecision.shouldDismiss(", dismisser)
        self.assertIn("NotificationsController.shared.items", dismisser)
        rules = read("Sources/ZeusCore/TopBar/BannerDismissRules.swift")
        self.assertIn("public enum BannerDismissMatcher", rules)

    def test_all_seven_menubar_readout_controllers_use_shared_coordinator(self):
        controllers = (
            "Sources/Zeus/MenuBar/MenuBarSoundController.swift",
            "Sources/Zeus/MenuBar/MenuBarFocusController.swift",
            "Sources/Zeus/MenuBar/MenuBarBrightnessController.swift",
            "Sources/Zeus/MenuBar/MenuBarNightShiftController.swift",
            "Sources/Zeus/MenuBar/MenuBarTrueToneController.swift",
            "Sources/Zeus/MenuBar/MenuBarClipboardController.swift",
            "Sources/Zeus/MenuBar/MenuBarAppSwitcherController.swift",
        )
        for rel in controllers:
            text = read(rel)
            self.assertIn("MenuBarStatusCoordinator.coordinator(for: item, button: button)", text, rel)
            self.assertNotIn("button.title =", text, rel)
            self.assertNotIn("item.length =", text, rel)

    def test_menubar_toolkit_exposed_in_settings_and_exported_safely(self):
        card = read("Sources/Zeus/Settings/GSMenuBarToolkitCard.swift")
        self.assertIn("struct GSMenuBarToolkitCard", card)
        self.assertIn("struct GSCanopyOptionsCard", card)
        self.assertIn("MenuBarSnap.presetNameKey", card)
        pages = read("Sources/Zeus/Settings/GlanceSettingsPages.swift")
        self.assertIn("GSCanopyOptionsCard()", pages)
        self.assertIn("GSMenuBarToolkitCard()", pages)
        store = read("Sources/Zeus/App/SettingsStore.swift")
        for key in (
            '"meters.menuBar.cpu"',
            '"sound.menuBar.microphone"',
            '"focus.menuBar"',
            '"brightness.menuBar"',
            '"nightShift.menuBar"',
            '"trueTone.menuBar"',
            '"clipboard.menuBar"',
            '"appSwitcher.menuBar"',
            '"snap.menuBar"',
            '"snap.menuBar.preset"',
            '"lights.focus"',
        ):
            self.assertIn(key, store)

    def test_canopy_earbuds_and_listening_mode_stay_opt_in_with_single_caller(self):
        catalog = read("Sources/Zeus/App/SettingsCatalog.swift")
        for key in (
            '"lights.earbuds"',
            '"earbuds.listeningMode"',
            '"lights.focus"',
            '"lockScreen.enabled"',
            '"lockScreen.showTrackDetails"',
            '"lockScreen.lyrics"',
        ):
            self.assertIn(key, catalog)
            line = next(l for l in catalog.splitlines() if f'id: {key}' in l)
            self.assertIn('defaultValue: "false"', line, key)

        # ListeningModeController.choose(_:) must only be called from MusicPage in TopBarViews.swift.
        callers = []
        for path in sorted((ROOT / "Sources").rglob("*.swift")):
            text = path.read_text(encoding="utf-8")
            if "listeningMode.choose(" in text or "ListeningModeController.shared.choose(" in text:
                callers.append(path.relative_to(ROOT).as_posix())
        self.assertEqual(callers, ["Sources/Zeus/TopBar/TopBarViews.swift"])

        model = read("Sources/Zeus/TopBar/TopBarModel.swift")
        self.assertIn('case .earbuds: "lights.earbuds"', model)
        self.assertIn("MusicWingsHold.reduce(", model)

        app = read("Sources/Zeus/App/AppDelegate.swift")
        self.assertIn("if options.bool(EarbudsSwitchForwarder.presenceID)", app)
        self.assertIn('case "lights.airDrop", "lights.screenshot":', app)
        self.assertIn("self?.topBarServices?.updateIntakeWatcher()", app)
        self.assertIn("SystemFocusNotchController.shared.launch(topBar: topBar)", app)
        self.assertIn("LockScreenCoordinator.shared.launch(topBar: topBar)", app)

    def test_top_bar_services_removed_duplicate_startup_syncs_and_uses_default_output_watch(self):
        services = read("Sources/Zeus/TopBar/TopBarServices.swift")
        self.assertIn("DefaultOutputWatch.shared.subscribe", services)
        self.assertIn("DefaultOutput.current()", services)
        for dup in (
            "MusicLaunchBlockerController.shared.sync()",
            "SleepBluetoothController.shared.launch()",
            "DockUtilityController.shared.sync()",
            "MouseUtilityController.shared.sync()",
            "KeyboardUtilityController.shared.sync()",
            "WindowUtilitiesController.shared.sync()",
            "FinderUtilityController.shared.sync()",
        ):
            self.assertNotIn(dup, services)

    def test_wave6_review_blocker_guards(self):
        output_list = read("Sources/Zeus/TopBar/OutputListController.swift")
        self.assertIn("OutputListText.sentence(for: failure)", output_list)
        self.assertNotIn("OutputListCopy", output_list)

        card = read("Sources/Zeus/Settings/GSMenuBarToolkitCard.swift")
        self.assertNotIn("defaultValue: true", card)
        self.assertEqual(card.count("defaultValue: false"), 17)

        focus = read("Sources/Zeus/SystemFocus/SystemFocusNotchController.swift")
        self.assertIn("expectedStamps == nil ? nil : lastReaderStamps", focus)

        lock = read("Sources/Zeus/LockScreen/LockScreenCoordinator.swift")
        self.assertIn("space.attach(windowNumber: created.windowNumber)", lock)
        self.assertIn("LockContentPolicy.scene(", lock)


if __name__ == "__main__":
    unittest.main()
