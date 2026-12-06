"""The open panel is absolute black behind its content: no ambient glow, no grey chrome, no grey card fill.

The owner asked for pitch black. A render of the panel showed the body at 0,0,0 but the tab capsule, the more
button and the Home cards at about 19 to 24 grey, and a tinted glow behind the cards. The open tab capsule is
clear so it does not paint a second slab; the body stays the black fill and the more button stays black.
Hits on the open panel stay inside the notch window. Each check is a function over source text, so every one
has a sample that must fail it.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
VIEW = ROOT / "Sources/Zeus/Notch/NotchView.swift"
CARDS = ROOT / "Sources/Zeus/TopBar/GlanceHomeCards.swift"
HEADER = ROOT / "Sources/Zeus/TopBar/TopBarViews.swift"
CONTROLLER = ROOT / "Sources/Zeus/Notch/NotchController.swift"


def view_problems(text):
    return ["the open panel draws an ambient glow"] if "RadialGradient(colors: [contentGlow" in text else []


def tint_problems(text):
    found = []
    capsule = re.search(r"static let capsule = (.+)", text)
    more = re.search(r"static let more = (.+)", text)
    if not capsule or capsule.group(1).strip() != "Color.clear":
        found.append("GlanceTint.capsule is not clear")
    if not more or more.group(1).strip() != "Color.black":
        found.append("GlanceTint.more is not Color.black")
    return found


def capsule_hit_problems(text):
    """Each open-notch capsule fill is clear and names a capsule hit shape on the next lines."""
    found = []
    for match in re.finditer(r"Capsule\(\)\.fill\(GlanceTint\.capsule\)", text):
        window = text[match.end():match.end() + 280]
        if ".contentShape(Capsule())" not in window:
            found.append("a clear capsule has no capsule hit shape")
    if not found and "GlanceTint.capsule" not in text:
        found.append("the open capsule is missing")
    return found


def open_panel_hit_problems(text):
    found = []
    if "GlanceTopBar.openPanelTakesMouse" not in text:
        found.append("the open panel does not use openPanelTakesMouse")
    if re.search(r"case \.panel:\s*return false", text):
        found.append("the open panel takes every hit in the window")
    if "openPanelContains(pointer())" not in text or "openPanelContains(mouse)" not in text:
        found.append("show and the pointer check do not share the window hit")
    return found


def card_problems(text):
    start = text.index("case .glass?, .liquidGlass?:")
    block = text[start:text.index("case let finish?:", start)]
    found = []
    if "tint.opacity(0.08)" in block:
        found.append("glass cards are tinted grey")
    if "Color.white.opacity(0.035)" in block:
        found.append("glass cards are lifted with a white gradient")
    if "strokeBorder" not in block:
        found.append("glass cards lost their edge")
    return found


class PanelAbsoluteBlackLint(unittest.TestCase):
    def test_the_panel_has_no_ambient_glow(self):
        self.assertEqual(view_problems(VIEW.read_text()), [])

    def test_the_open_capsule_is_clear_and_more_is_black(self):
        self.assertEqual(tint_problems(CARDS.read_text()), [])

    def test_the_clear_capsule_keeps_a_hit_shape(self):
        self.assertEqual(capsule_hit_problems(HEADER.read_text()), [])

    def test_the_open_panel_hit_stays_inside_the_window(self):
        self.assertEqual(open_panel_hit_problems(CONTROLLER.read_text()), [])

    def test_home_cards_are_black_with_an_edge(self):
        self.assertEqual(card_problems(CARDS.read_text()), [])

    def test_samples_fail(self):
        self.assertTrue(view_problems("RadialGradient(colors: [contentGlow.opacity(0.35), .clear])"))
        self.assertTrue(tint_problems("static let capsule = Color(red: 19 / 255, green: 19 / 255, blue: 21 / 255)\nstatic let more = Color.black"))
        self.assertTrue(tint_problems("static let capsule = Color.black\nstatic let more = Color.black"))
        self.assertEqual(tint_problems("static let capsule = Color.clear\nstatic let more = Color.black"), [])
        self.assertTrue(capsule_hit_problems("Capsule().fill(GlanceTint.capsule)\n.overlay(Capsule())\n"))
        self.assertEqual(capsule_hit_problems("Capsule().fill(GlanceTint.capsule)\n.contentShape(Capsule())\n"), [])
        self.assertTrue(open_panel_hit_problems("case .panel: return false\n"))
        self.assertTrue(card_problems("case .glass?, .liquidGlass?:\n shape.fill(tint.opacity(0.08)) .strokeBorder(x)\ncase let finish?:"))


if __name__ == "__main__":
    unittest.main()
