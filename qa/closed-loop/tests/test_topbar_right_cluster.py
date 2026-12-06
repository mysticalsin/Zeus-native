# Source contract for the open top bar. This does not render the notch and is not a tip-exact pass.
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
PLACEMENT = ROOT / "Sources/ZeusCore/TopBar/TopBarCapsulePlacement.swift"
VIEWS = ROOT / "Sources/Zeus/TopBar/TopBarViews.swift"
TESTS = ROOT / "Tests/ZeusCoreTests/TopBarCapsulePlacementTests.swift"


def header(text):
    start = text.index("struct TopBarHeader")
    end = text.index("private struct TabLabelBlur", start)
    return text[start:end]


class TopBarRightClusterTests(unittest.TestCase):
    def test_calendar_weather_and_todo_are_the_right_cluster_in_that_order(self):
        text = PLACEMENT.read_text()
        match = re.search(r"public static let rightOfCapsule: \[TopBarTab\] = \[(.+?)\]", text)
        self.assertIsNotNone(match)
        self.assertEqual(re.sub(r"\s+", "", match.group(1)), ".calendar,.weather,.todo")
        self.assertIn("if snapshot", text)
        self.assertIn("func calendarWeatherAndTodoSitRightOfTheOneCapsule", TESTS.read_text())

    def test_the_header_draws_that_cluster_to_the_right_of_the_one_capsule(self):
        body = header(VIEWS.read_text())
        capsule = body.index("GlanceTint.capsule")
        right = body.index("notch.right-of-capsule")
        self.assertLess(body.index("ForEach(placement.capsule)"), capsule)
        self.assertLess(capsule, body.index("ForEach(placement.right)"))
        self.assertLess(body.index("ForEach(placement.right)"), right)
        fill = "Capsule().fill(GlanceTint.capsule)"
        self.assertEqual(body.count(fill), 1)
        self.assertNotIn(fill, body[right:])
        self.assertIn("TopBarCapsulePlacement.split", body)
