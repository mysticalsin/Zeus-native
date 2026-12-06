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


class AlertSurfaceLint(unittest.TestCase):
    def test_rows_fill_the_icon_gap_and_the_capsule_follows_the_glass(self):
        page = (ALERTS / "AlertsPageViews.swift").read_text(encoding="utf-8")
        row = page[page.index("struct AlertRow"): page.index("private struct AlertRelativeTimeText")]
        self.assertIn("AlertAppIcon(bundleID: item.app, size: AlertSurfaceFit.rowIcon)", row)
        self.assertIn("AlertFittedLine(text: title", row)
        self.assertIn("AlertRelativeTimeText(date: item.date)", row)
        self.assertLess(row.index("AlertRelativeTimeText"), row.index("if hovered"))
        self.assertIn(".contextMenu", row)
        self.assertIn('Button("Open")', row)
        self.assertIn('Button("Clear")', row)
        self.assertIn('.accessibilityAction(named: "Open")', row)
        self.assertIn('.accessibilityAction(named: "Clear")', row)
        self.assertIn(".fixedSize(horizontal: true, vertical: false)", row)
        self.assertNotIn(".padding(.leading, 40)", row)
        header = page[page.index("struct AlertGroupStack"): page.index("struct AlertRow")]
        self.assertIn("AlertSurfaceFit.rowIcon", header)
        self.assertIn("AlertSurfaceFit.rowInset", header)
        expanded = header[header.index("if expanded"):]
        self.assertNotIn(".padding(.horizontal, 4)", expanded)

        capsule = (ALERTS / "AlertViews.swift").read_text(encoding="utf-8")
        self.assertIn("AlertSurfaceFit.ellipsized", capsule)
        self.assertIn("if AlertSurfaceFit.tapOpens(depth: depth) { actions.open(item.id) }", capsule)
        self.assertIn(".offset(y: showActions ? -AlertSurfaceFit.hoverLift : 0)", capsule)
        self.assertIn("AlertReply.supportsReply(item)", capsule)
        self.assertIn("Text(AlertSurfaceFit.replyAction)", capsule)
        self.assertIn("static let width: CGFloat = AlertSurfaceFit.capsuleWidth", capsule)
        title = capsule[capsule.index("HStack(spacing: AlertSurfaceFit.capsuleContentGap)"): capsule.index("if showActions")]
        self.assertNotIn("onTapGesture", title)
        self.assertIn(".allowsHitTesting(false)", title)

        view = (ROOT / "Sources/Zeus/Notch/NotchView.swift").read_text(encoding="utf-8")
        self.assertIn("AlertSurfaceFit.topInset(closedBodyHeight: closedBodyHeight, topOffset: topOffset)", view)

        controller = CONTROLLER.read_text(encoding="utf-8")
        body = controller[controller.index("private func notificationLineRect"):]
        body = body[:body.index("\n    }\n")]
        self.assertIn("NotchFootprintRules.closedHeight", body)
        self.assertIn("AlertSurfaceFit.hitRect", body)
        self.assertNotIn("closedBarHeight", body)

        fit = (ROOT / "Sources/ZeusCore/Alerts/AlertSurfaceFit.swift").read_text(encoding="utf-8")
        rect = fit[fit.index("func hitRect"): fit.index("func capsuleTextWidth")]
        self.assertIn("liftInsideGap", rect)
        self.assertIn("hoverLift", fit)


class AlertsStyleLint(unittest.TestCase):
    def test_alert_sources_have_no_em_dash_and_use_the_shared_material(self):
        for path in sorted(ALERTS.glob("*.swift")):
            self.assertNotIn("—", "\n".join(line for _, line in code_lines(path.read_text())), path.name)
        self.assertIn(".alertGlass(", (ROOT / "Sources/Zeus/Proactive/BriefCard.swift").read_text())
        # The meeting card draws its own liquid-glass slab, not the shared alert material.
        self.assertIn(".scribeCardGlass(", (ROOT / "Sources/Zeus/Scribe/ScribeMeetingCardView.swift").read_text())


if __name__ == "__main__":
    unittest.main()
