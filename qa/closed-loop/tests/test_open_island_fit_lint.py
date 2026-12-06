"""The open capsule clears a hardware notch, and a click on its glass hits an icon.

The drop and the page height come from OpenIslandFit, so an approval cannot push the island
past the notch window. The icon row pads each logo with IslandCapsuleHits, so the glass and
the gap between logos are part of the hit.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]
VIEW = ROOT / "Sources/Zeus/Notch/NotchView.swift"
HEADER = ROOT / "Sources/Zeus/TopBar/TopBarViews.swift"
CONTROLLER = ROOT / "Sources/Zeus/Notch/NotchController.swift"


def fit_problems(view, header, controller):
    problems = []
    if "OpenIslandFit.measure" not in view:
        problems.append("the panel does not measure the open island")
    if "fit.panelHeight" not in view:
        problems.append("the panel height is not the fitted height")
    if "fit.drop" not in view:
        problems.append("the capsule does not use the fitted drop")
    if "fit.pageFrameHeight" not in view:
        problems.append("the page does not use the fitted frame")
    if "GlanceTopBar.tabRowTop + capsuleDrop" not in view and "GlanceTopBar.tabRowTop + fit.drop" not in view:
        problems.append("the tab row does not move down with the drop")
    # The size call is wrapped. Read it through the following lines, not only the line that names it.
    view_lines = view.splitlines()
    size_calls = []
    for index, line in enumerate(view_lines):
        if "topBarPanelSize(" in line and "func topBarPanelSize" not in line:
            size_calls.append(" ".join(view_lines[index:index + 4]))
    if not size_calls or any("screenHeight:" not in call for call in size_calls):
        problems.append("the view sizes the panel without the screen height")
    panel = controller[controller.find("case .panel:"): controller.find("private var closeTask")]
    if "screenHeight: screen.frame.height" not in panel or "footprint: footprint" not in panel:
        problems.append("the open shape is not the fitted panel")
    header_body = header[header.find("struct TopBarHeader"): header.find("struct TabLabelBlur")]
    if "IslandCapsuleHits.outset" not in header_body:
        problems.append("the capsule icons do not use the glass hit")
    if "HStack(spacing: 0)" not in header_body:
        problems.append("the capsule still keeps a gap the icons do not own")
    return problems


class OpenIslandFitLint(unittest.TestCase):
    def test_the_open_capsule_uses_the_fitted_drop_and_the_glass_hit(self):
        self.assertEqual(fit_problems(VIEW.read_text(), HEADER.read_text(), CONTROLLER.read_text()), [])

    def test_a_panel_that_ignores_the_fit_fails(self):
        view = VIEW.read_text().replace("OpenIslandFit.measure", "GlanceTopBar.panelSize")
        self.assertIn("does not measure", " ".join(fit_problems(view, HEADER.read_text(), CONTROLLER.read_text())))

    def test_a_capsule_without_the_glass_hit_fails(self):
        header = HEADER.read_text().replace("IslandCapsuleHits.outset", "Capsule().inset")
        self.assertIn("glass hit", " ".join(fit_problems(VIEW.read_text(), header, CONTROLLER.read_text())))


if __name__ == "__main__":
    unittest.main()
