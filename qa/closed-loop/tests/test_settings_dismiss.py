"""Settings close and dismiss stay wired to the ladder. Source reading only."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


class SettingsDismissWiringTests(unittest.TestCase):
    def setUp(self):
        self.window = (ROOT / "Sources/Zeus/Settings/GlanceSettingsWindow.swift").read_text(encoding="utf-8")
        self.recorder = (ROOT / "Sources/Zeus/Settings/GSShortcutRecorder.swift").read_text(encoding="utf-8")
        self.search = (ROOT / "Sources/Zeus/App/GlassTheme.swift").read_text(encoding="utf-8")

    def test_escape_peels_and_system_close_releases_then_closes(self):
        self.assertIn("SettingsDismiss.plan(request: .escape, layers: currentLayers())", self.window)
        self.assertIn("SettingsDismiss.plan(request: .systemClose, layers: currentLayers())", self.window)
        self.assertIn("override func cancelOperation", self.window)
        self.assertIn("performClose(nil)", self.window)
        self.assertIn("accessibilityIdentifier(\"settings.close\")", self.window)
        self.assertIn("SettingsDismiss.closePress", self.window)
        self.assertIn("accessibilityReduceMotion", self.window)
        self.assertIn("ShortcutRecorderModel.cancelListening()", self.window)
        self.assertIn("static func cancelListening()", self.recorder)
        self.assertIn("SettingsDismiss.plan(request: .escape, layers: layers)", self.search)
        self.assertIn("[.clearSearch]", self.search)


if __name__ == "__main__":
    unittest.main()
