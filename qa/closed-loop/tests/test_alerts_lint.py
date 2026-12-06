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


class AlertCardChromeLint(unittest.TestCase):
    def test_notification_and_stack_cards_keep_a_full_accept_dismiss_row(self):
        page = (ALERTS / "AlertsPageViews.swift").read_text(encoding="utf-8")
        row = page[page.index("struct AlertRow"): page.index("private struct AlertRelativeTimeText")]
        self.assertIn("AlertCardChrome.acceptTitle", row)
        self.assertIn("AlertCardChrome.dismissTitle", row)
        self.assertIn(".lineLimit(AlertCardChrome.maxTitleLines)", row)
        self.assertIn(".lineLimit(AlertCardChrome.maxBodyLines)", row)
        self.assertIn(".frame(minWidth: AlertCardChrome.acceptButtonWidth)", row)
        self.assertIn(".frame(minWidth: AlertCardChrome.dismissButtonWidth)", row)
        self.assertIn("AlertCardChrome.pageHeight", row)
        self.assertNotIn(".padding(.leading, 40)", row)
        self.assertNotIn('title: "Open"', row)
        self.assertNotIn('title: "Clear"', row)

        capsule = (ALERTS / "AlertViews.swift").read_text(encoding="utf-8")
        body = capsule[capsule.index("struct AlertCapsule"): capsule.index("private struct Stagger")]
        self.assertIn("AlertCardChrome.capsuleHeight", body)
        self.assertIn("private var decisionRow", body)
        self.assertIn("AlertCardChrome.acceptTitle", body)
        self.assertIn("AlertCardChrome.dismissTitle", body)
        self.assertIn(".lineLimit(AlertCardChrome.maxTitleLines)", body)
        self.assertIn(".lineLimit(AlertCardChrome.maxBodyLines)", body)
        self.assertNotIn('title: "Open"', body)
        self.assertNotIn('title: "Clear"', body)
        stack = capsule[capsule.index("struct AlertStackView"):]
        self.assertIn("AlertCardChrome.stackHeight", stack)

        controller = CONTROLLER.read_text(encoding="utf-8")
        rect = controller[controller.index("private func notificationLineRect"):]
        rect = rect[:rect.index("\n    }\n")]
        self.assertIn("NotchFootprintRules.closedHeight", rect)
        self.assertIn("AlertCardChrome.hitRect", rect)
        self.assertIn("showsActions: true", rect)
        self.assertNotIn("closedBarHeight", rect)


class AlertsStyleLint(unittest.TestCase):
    def test_alert_sources_have_no_em_dash_and_use_the_shared_material(self):
        for path in sorted(ALERTS.glob("*.swift")):
            self.assertNotIn("—", "\n".join(line for _, line in code_lines(path.read_text())), path.name)
        self.assertIn(".alertGlass(", (ROOT / "Sources/Zeus/Proactive/BriefCard.swift").read_text())
        # The meeting card draws its own liquid-glass slab, not the shared alert material.
        self.assertIn(".scribeCardGlass(", (ROOT / "Sources/Zeus/Scribe/ScribeMeetingCardView.swift").read_text())


if __name__ == "__main__":
    unittest.main()
