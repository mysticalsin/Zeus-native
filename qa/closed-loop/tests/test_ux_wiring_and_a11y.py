"""Wave 4 UX wiring, Light Mode WCAG AA contrast, and VoiceOver/keyboard regression guards."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
SETTINGS_DIR = ROOT / "Sources/Zeus/Settings"
ONBOARDING_DIR = ROOT / "Sources/Zeus/Onboarding"
SCRIBE_DIR = ROOT / "Sources/Zeus/Scribe"


def _channel(byte: int) -> float:
    value = byte / 255.0
    if value <= 0.04045:
        return value / 12.92
    return ((value + 0.055) / 1.055) ** 2.4


def _contrast(a: tuple[int, int, int], b: tuple[int, int, int]) -> float:
    la = 0.2126 * _channel(a[0]) + 0.7152 * _channel(a[1]) + 0.0722 * _channel(a[2])
    lb = 0.2126 * _channel(b[0]) + 0.7152 * _channel(b[1]) + 0.0722 * _channel(b[2])
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


class UxWiringLightModeAndA11yTests(unittest.TestCase):
    def test_every_gspopup_in_settings_has_an_accessibility_label(self):
        unlabeled = []
        for path in sorted(SETTINGS_DIR.glob("*.swift")):
            text = path.read_text(encoding="utf-8")
            for match in re.finditer(r"GSPopup\(", text):
                idx = match.end()
                depth = 1
                while idx < len(text) and depth > 0:
                    ch = text[idx]
                    if ch == "(":
                        depth += 1
                    elif ch == ")":
                        depth -= 1
                    idx += 1
                snippet = text[match.start(): idx + 48]
                if (
                    "label:" not in snippet
                    and ".popupLabel(" not in snippet
                    and ".accessibilityLabel(" not in snippet
                ):
                    line = text[: match.start()].count("\n") + 1
                    unlabeled.append(f"{path.name}:{line}")
        self.assertEqual(unlabeled, [], f"Unlabeled GSPopup call sites: {unlabeled}")

    def test_no_dark_only_glass_segmented_remains_in_live_settings(self):
        hits = []
        for path in sorted(SETTINGS_DIR.glob("*.swift")):
            if "GlassSegmented(" in path.read_text(encoding="utf-8"):
                hits.append(path.name)
        self.assertEqual(hits, [], f"Dark-only GlassSegmented still used in Settings: {hits}")

    def test_ob_settings_palette_is_dynamic_and_adaptive_colors_clear_wcag_aa(self):
        style = (SETTINGS_DIR / "GlanceSettingsStyle.swift").read_text(encoding="utf-8")
        self.assertIn("static var settings: OB.Palette", style)
        self.assertNotIn("static let settings = OB.Palette", style)
        self.assertIn("WindowGlassAppearance.resolved == .light ? OB.light.popup : OB.dark.popup", style)

        ob_style = (ONBOARDING_DIR / "OnboardingStyle.swift").read_text(encoding="utf-8")
        for token in ("blueLight", "blueText", "allowed"):
            match = re.search(
                rf"static let {token} = adaptiveColor\(light: \((\d+), (\d+), (\d+)\), dark: \((\d+), (\d+), (\d+)\)\)",
                ob_style,
            )
            self.assertIsNotNone(match, f"OB.{token} must use adaptiveColor(light:dark:)")
            light_rgb = tuple(int(match.group(i)) for i in (1, 2, 3))
            dark_rgb = tuple(int(match.group(i)) for i in (4, 5, 6))
            for surface_name, surface in (("white", (255, 255, 255)), ("canvas", (244, 245, 248))):
                ratio = _contrast(light_rgb, surface)
                self.assertGreaterEqual(ratio, 4.5, f"OB.{token} light on {surface_name}: {ratio:.2f}")
            dark_ratio = _contrast(dark_rgb, (35, 37, 44))
            self.assertGreaterEqual(dark_ratio, 4.5, f"OB.{token} dark on card: {dark_ratio:.2f}")

    def test_ob_toggle_style_uses_semantic_accessibility_representation(self):
        ob_style = (ONBOARDING_DIR / "OnboardingStyle.swift").read_text(encoding="utf-8")
        self.assertNotIn('.accessibilityLabel(Text("Switch"))', ob_style)
        self.assertIn(".accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }", ob_style)

    def test_onboarding_live_wiring_and_honest_control_step(self):
        deps = (ONBOARDING_DIR / "OnboardingDependencies.swift").read_text(encoding="utf-8")
        self.assertIn('case "insomnia.lidClosed": String(InsomniaController.shared.lidClosedMode)', deps)
        self.assertIn('case "insomnia.lidClosed": if !TopBarStyle.isSnapshot { InsomniaController.shared.lidClosedMode = value == "true" }', deps)
        self.assertIn('case "notify.quietSharing": String(ExtraPreferences.shared.quietWhileSharing)', deps)
        self.assertNotIn('case "general.windowTheme":', deps)
        self.assertNotIn('"sound.answerStyle": "Classic"', deps)
        self.assertIn('"sound.answerStyle": SoundStyles.answer[0]', deps)

        steps = (ONBOARDING_DIR / "OnboardingSteps.swift").read_text(encoding="utf-8")
        self.assertNotIn('options.boolBinding("notify.approvals")', steps)
        self.assertNotIn('options.boolBinding("notify.agentDone")', steps)
        self.assertIn('options.boolBinding("notify.quietSharing")', steps)
        self.assertIn('var unit: String = "percent"', steps)
        self.assertIn('recovery: alertState == .denied', steps)
        self.assertIn('recovery: diskState == .denied', steps)
        self.assertIn('recovery: musicState == .denied', steps)

    def test_live_settings_expose_memory_vault_transfer_and_live_options(self):
        pages = (SETTINGS_DIR / "GlanceSettingsPages.swift").read_text(encoding="utf-8")
        self.assertIn("GSSettingsTransferCard()", pages)
        self.assertIn('isOn: bool("halo.wallpaper")', pages)
        self.assertIn('isOn: bool("present.physicalPointer")', pages)
        self.assertIn('unit: "points"', pages)

        integrations = (SETTINGS_DIR / "GSAIConnectionsPage.swift").read_text(encoding="utf-8")
        self.assertIn("GSMemoryVaultCard()", integrations)

        store = (ROOT / "Sources/Zeus/App/SettingsStore.swift").read_text(encoding="utf-8")
        self.assertIn("if id == PhysicalPointerSettings.defaultsKey", store)
        self.assertIn("defaults.set(value == \"true\", forKey: PhysicalPointerSettings.defaultsKey)", store)

        features = (SETTINGS_DIR / "GSFeaturesPage.swift").read_text(encoding="utf-8")
        for key in (
            "pointing.enabled",
            "pointing.shortcut",
            "pointing.drawWhileHeld",
            "pointing.sendScreenshot",
            "pointing.provider",
            "pointing.textEntry",
            "pointing.dictationFnControl",
            "explanation.enabled",
            "explanation.shortcut",
        ):
            self.assertIn(f'"{key}"', features)

    def test_engine_buttons_trim_whitespace_and_have_distinct_labels(self):
        engine = (SETTINGS_DIR / "GSEnginePage.swift").read_text(encoding="utf-8")
        self.assertNotIn(".disabled(page.jevKeyDraft.isEmpty)", engine)
        self.assertNotIn(".disabled(page.kevKeyDraft.isEmpty)", engine)
        self.assertIn('.accessibilityLabel("Remove Jev API key")', engine)
        self.assertIn('.accessibilityLabel("Remove Jev monthly limit")', engine)
        self.assertIn('.accessibilityLabel("Remove Kev API key")', engine)

    def test_scribe_keyboard_a11y_and_filter_controls(self):
        end_win = (SCRIBE_DIR / "ScribeEndWindow.swift").read_text(encoding="utf-8")
        self.assertIn(".keyboardShortcut(.cancelAction)", end_win)

        meeting_card = (SCRIBE_DIR / "ScribeMeetingCardView.swift").read_text(encoding="utf-8")
        self.assertIn('.accessibilityLabel("More meeting actions")', meeting_card)

        memory = (SCRIBE_DIR / "ScribeMemoryWindow.swift").read_text(encoding="utf-8")
        self.assertIn("Showing \\(shownCount) of \\(totalCount)", memory)
        self.assertIn('Button("Reset filters", action: resetFilters)', memory)


if __name__ == "__main__":
    unittest.main()
