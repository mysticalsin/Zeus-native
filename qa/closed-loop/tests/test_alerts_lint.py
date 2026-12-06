"""Alerts surfaces (docs/ALERTS-DESIGN.md) must own no clock while idle.

Every alert animation is a one-shot SwiftUI animation. A Timer, TimelineView, display link or repeating animation
in Sources/Zeus/Alerts would keep running with nothing to show, so none may appear there. Auto-dismiss is one
cancellable sleep to the next deadline (NotchController.alertsChanged), never polling.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
ALERTS = ROOT / "Sources/Zeus/Alerts"
CONTROLLER = ROOT / "Sources/Zeus/Notch/NotchController.swift"
FORBIDDEN = re.compile(
    r"\bTimer\b|\bTimelineView\b|\bDisplaySynchronizedView\b|\bCVDisplayLink\b|\bCADisplayLink\b|\.repeatForever\b|\bTickingView\b")


def code_lines(text):
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip().startswith("//"):
            yield number, line.split("//")[0] if "//" in line and '"' not in line else line


def offenders(text, label="sample"):
    return [f"{label}:{n}" for n, line in code_lines(text) if FORBIDDEN.search(line)]


class AlertsIdleLint(unittest.TestCase):
    def test_alert_views_have_no_timer_display_link_or_repeating_animation(self):
        files = sorted(ALERTS.glob("*.swift"))
        self.assertTrue(files, "Sources/Zeus/Alerts is missing")
        found = []
        for path in files:
            found += offenders(path.read_text(), path.relative_to(ROOT).as_posix())
        self.assertEqual(found, [])

    def test_auto_dismiss_is_one_cancellable_sleep_to_the_next_deadline(self):
        text = CONTROLLER.read_text()
        body = text[text.index("private func alertsChanged()"):]
        body = body[:body.index("\n    }\n")]
        self.assertIn("alertWake?.cancel()", body)
        self.assertIn("nextDeadline()", body)
        self.assertEqual(len(re.findall(r"Task\.sleep", body)), 1)
        self.assertNotIn("Timer", body)

    def test_idle_lint_detects_its_failure_shapes(self):
        self.assertTrue(offenders("TimelineView(.animation) { _ in }"))
        self.assertTrue(offenders("DisplaySynchronizedView(paused: false) { _ in }"))
        self.assertTrue(offenders(".animation(.linear.repeatForever(autoreverses: false), value: x)"))
        self.assertTrue(offenders("let t = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in }"))
        self.assertFalse(offenders("// a Timer would keep running"))
        self.assertFalse(offenders("withAnimation(.linear(duration: 1.2)) { sweep = 1 }"))


class AlertsStyleLint(unittest.TestCase):
    def test_full_cards_keep_accept_and_dismiss_and_the_capsule_hit_uses_the_drawn_body(self):
        page = (ALERTS / "AlertsPageViews.swift").read_text()
        row = page[page.index("struct AlertRow"): page.index("private struct AlertRelativeTimeText")]
        self.assertIn("AlertAppIcon(bundleID: item.app, size: AlertCardFit.iconSize)", row)
        self.assertIn("AlertCardFit.acceptTitle", row)
        self.assertIn("AlertCardFit.dismissTitle", row)
        self.assertIn("AlertRelativeTimeText(date: item.date)", row)
        self.assertIn(".contextMenu", row)
        self.assertNotIn('.padding(.leading, 40)', row)
        self.assertNotIn('title: "Open"', row)
        self.assertNotIn('title: "Clear"', row)
        # The time stays on the title band. It is not swapped out for the actions.
        title_band = row[row.index("HStack(spacing: AlertCardFit.rowGap)"): row.index("HStack(spacing: AlertCardFit.actionGap)")]
        self.assertIn("AlertRelativeTimeText", title_band)
        self.assertNotIn("acceptTitle", title_band)

        capsule = (ALERTS / "AlertViews.swift").read_text()
        self.assertIn("AlertCardFit.notchActions", capsule)
        self.assertIn("AlertCardFit.acceptTitle", capsule)
        self.assertIn("AlertCardFit.dismissTitle", capsule)
        self.assertIn(".onTapGesture { if isFront { actions.open(item.id) } }", capsule)
        self.assertIn("ReplyAccess", capsule)
        self.assertNotIn('title: "Open"', capsule)
        self.assertNotIn('title: "Clear"', capsule)

        controller = CONTROLLER.read_text()
        rect = controller[controller.index("private func notificationLineRect"):]
        rect = rect[:rect.index("\n    }\n")]
        self.assertIn("NotchFootprintRules.closedHeight", rect)
        self.assertIn("AlertCardFit.capsuleHit", rect)
        self.assertIn("AlertCardFit.notchActions", rect)
        self.assertNotIn("closedBarHeight", rect)

    def test_alert_sources_have_no_em_dash_and_use_the_shared_material(self):
        for path in sorted(ALERTS.glob("*.swift")):
            self.assertNotIn("—", "\n".join(line for _, line in code_lines(path.read_text())), path.name)
        self.assertIn(".alertGlass(", (ROOT / "Sources/Zeus/Proactive/BriefCard.swift").read_text())
        # The meeting card draws its own liquid-glass slab, not the shared alert material.
        self.assertIn(".scribeCardGlass(", (ROOT / "Sources/Zeus/Scribe/ScribeMeetingCardView.swift").read_text())


if __name__ == "__main__":
    unittest.main()
