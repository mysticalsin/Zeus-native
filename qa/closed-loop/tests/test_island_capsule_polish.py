"""The open island tab capsule is a black stadium. Pass 2 keeps a half-point hairline and a real selected pill.

A 1 pt stroke drawn inside the capsule ate the 3 pt gap around the 28 pt pill. Daily icons that were the open
page drew as plain icons, so the selection was a brighter glyph and nothing else. Each check is a function over
source text, so every one has a sample that must fail it.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
CHROME = ROOT / "Sources/ZeusCore/TopBar/IslandCapsuleChrome.swift"
VIEW = ROOT / "Sources/Zeus/TopBar/TopBarViews.swift"
CARDS = ROOT / "Sources/Zeus/TopBar/GlanceHomeCards.swift"
BAR = ROOT / "Sources/ZeusCore/TopBar/GlanceTopBar.swift"


def _literal(text, name):
    match = re.search(rf"static let {name}: \w+ = ([0-9.]+)", text)
    return match.group(1) if match else None


def chrome_problems(text):
    found = []
    if _literal(text, "hairline") != "0.5":
        found.append("hairline is not 0.5")
    if _literal(text, "rimTop") != "0.22":
        found.append("rim top is not 0.22")
    if _literal(text, "rimBottom") != "0.08":
        found.append("rim bottom is not 0.08")
    if _literal(text, "unselectedIcon") != "0.85":
        found.append("unselected icon is not 0.85")
    if not re.search(r"func usesSelectedPill\(selected: Bool\) -> Bool \{ selected \}", text):
        found.append("selected pill rule is missing")
    formula = "(GlanceTopBar.tabRowHeight - GlanceTopBar.selectedPill.height) / 2 - hairline / 2"
    if formula not in text:
        found.append("the pill gap does not account for a centered hairline")
    return found


def view_problems(text):
    found = []
    strokes = re.findall(r"Capsule\(\)\.stroke\(GlanceTint\.capsuleRim, lineWidth: ([^)]+)\)", text)
    if strokes != ["IslandCapsuleChrome.hairline", "IslandCapsuleChrome.hairline"]:
        found.append(f"capsule strokes are {strokes}")
    if "strokeBorder(GlanceTint.capsuleRim" in text:
        found.append("the capsule rim is drawn inside the fill")
    if "IslandCapsuleChrome.usesSelectedPill(selected:" not in text:
        found.append("a selected daily icon does not use the pill")
    if text.count("IslandCapsuleChrome.unselectedIcon") < 2:
        found.append("unselected icons do not use the measured white")
    if "IslandCapsuleChrome.selectedIcon" not in text:
        found.append("the selected icon does not use the chrome")
    if text.count("IslandCapsuleChrome.symbolPoints") < 2:
        found.append("icons do not share the 12.5 pt symbol")
    return found


def rim_problems(text):
    found = []
    if "static let capsule = Color.black" not in text:
        found.append("the capsule fill is not black")
    if "IslandCapsuleChrome.rimTop" not in text or "IslandCapsuleChrome.rimBottom" not in text:
        found.append("the capsule rim does not use the chrome")
    return found


def gap_from(chrome_text, bar_text):
    hair = _literal(chrome_text, "hairline")
    row = re.search(r"static let tabRowHeight: CGFloat = ([0-9.]+)", bar_text)
    pill = re.search(r"static let selectedPill = CGSize\(width: [0-9.]+, height: ([0-9.]+)\)", bar_text)
    if hair is None or row is None or pill is None:
        return None
    return (float(row.group(1)) - float(pill.group(1))) / 2 - float(hair) / 2


class IslandCapsulePolish(unittest.TestCase):
    def test_the_capsule_hairline_is_half_a_point(self):
        self.assertEqual(chrome_problems(CHROME.read_text()), [])

    def test_the_open_capsule_uses_that_hairline(self):
        self.assertEqual(view_problems(VIEW.read_text()), [])

    def test_the_rim_stays_on_a_black_fill(self):
        self.assertEqual(rim_problems(CARDS.read_text()), [])

    def test_the_pill_gap_stays_above_the_old_one_point_stroke(self):
        gap = gap_from(CHROME.read_text(), BAR.read_text())
        self.assertIsNotNone(gap)
        self.assertGreater(gap, 2.5)
        self.assertLess(gap, 3)

    def test_samples_fail(self):
        self.assertTrue(chrome_problems("static let hairline: CGFloat = 1\n"))
        inside = "Capsule().strokeBorder(GlanceTint.capsuleRim, lineWidth: 1)"
        self.assertTrue(view_problems(inside))
        self.assertTrue(rim_problems("static let capsule = Color.white.opacity(0.1)\n"))
        self.assertIsNone(gap_from("static let hairline: CGFloat = 1\n", "no row"))


if __name__ == "__main__":
    unittest.main()
