"""The open notch is one capsule: Calendar, Music, To-do and Weather on the right.

Home's row is lowered by TopBarSection.homeDrop. Music and those four use the same
item() path as Home, so they get the gray pill and the press scale. Today is not a
second sun beside Weather. This does not add Soft Digests or the Zeus Desk program.
"""

from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]
CORE = ROOT / "Sources/ZeusCore/TopBar/GlanceTopBar.swift"
VIEW = ROOT / "Sources/Zeus/TopBar/TopBarViews.swift"
NOTCH = ROOT / "Sources/Zeus/Notch/NotchView.swift"


def header_region(view):
    start = view.index("struct TopBarHeader")
    end = view.index("// MARK: Tab editor")
    return view[start:end]


def section_problems(core, view, notch):
    found = []
    header = header_region(view) if "struct TopBarHeader" in view and "// MARK: Tab editor" in view else view
    if "public static let standardRight: [TopBarTab] = [.calendar, .music, .todo, .weather]" not in core:
        found.append("the right cluster is not calendar, music, to-do, weather")
    if '"sun.horizon.fill": "cloud.sun.fill"' not in core:
        found.append("Today's sun is not treated as a lookalike of Weather")
    if "static var homeDrop" not in core:
        found.append("Home has no drop")
    if "TopBarSection.homeDrop" not in notch or "gapUnderTabRow" not in notch:
        found.append("the notch does not lower the Home row")
    if "func quickItem" in view:
        found.append("a second icon path skips Home's gray pill")
    if "ForEach(right) { tab in item(tab) }" not in header:
        found.append("the right-hand icons do not use the Home tab item")
    if "Capsule().fill(GlanceTint.pill)" not in header:
        found.append("the selected pill is not the gray Home pill")
    if "buttonStyle(PressableStyle())" not in header:
        found.append("press scale is missing")
    if header.count("Capsule().fill(GlanceTint.capsule)") != 1:
        found.append("the top bar is not one capsule")
    cards = ROOT / "Sources/Zeus/TopBar/GlanceHomeCards.swift"
    if cards.exists() and "static let capsule = Color.black" not in cards.read_text():
        found.append("the capsule fill is not black")
    return found


class TopBarSectionLint(unittest.TestCase):
    def test_the_open_bar_is_one_capsule(self):
        self.assertEqual(section_problems(CORE.read_text(), VIEW.read_text(), NOTCH.read_text()), [])

    def test_a_split_bar_fails(self):
        problems = section_problems(
            "public static let standardRight: [TopBarTab] = [.today, .weather]",
            "func quickItem() {}\nCapsule().fill(GlanceTint.capsule)\nCapsule().fill(GlanceTint.capsule)",
            "Color.clear",
        )
        self.assertTrue(problems)


if __name__ == "__main__":
    unittest.main()
