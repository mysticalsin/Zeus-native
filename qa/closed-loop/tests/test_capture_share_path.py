"""Explain and walkthrough use one capture and share decision.

The portable decision lives in ZeusCore. These checks keep the macOS call sites on that
decision: capture only after Screen Recording is already granted, never by requesting it,
and the share refresh reaches the explanation drawing and card as well as the walkthrough.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]


def text(path):
    return (ROOT / path).read_text(encoding="utf-8")


def problems():
    found = []
    plan = text("Sources/ZeusCore/ScreenShare/CaptureSharePlan.swift")
    if "CGRequestScreenCaptureAccess" in plan:
        found.append("the decision requests Screen Recording")
    if "excludeZeusFromModelImage: true" not in plan:
        found.append("Zeus pixels are not excluded")

    sharing = text("Sources/Zeus/App/ZeusWindowSharing.swift")
    policy = function_body(sharing, "static func policy(")
    if "CaptureSharePlan.decide" not in policy:
        found.append("the share policy does not use the capture and share decision")
    refresh = function_body(sharing, "static func refresh(")
    if "policy(" not in refresh:
        found.append("share refresh does not use the capture and share decision")
    if "ExplanationShareBridge.apply" not in refresh:
        found.append("share refresh does not reach the explanation")

    controller = text("Sources/Zeus/Explanation/ExplanationController.swift")
    if "ExplanationShareBridge.register" not in controller:
        found.append("an explanation does not register for the share refresh")
    apply = function_body(controller, "func applyScreenSharePolicy(visibleInShare: Bool)")
    if "overlay.applyScreenSharePolicy" not in apply or "desktopCard.applyScreenSharePolicy" not in apply:
        found.append("the explanation does not apply the share choice to the drawing and the card")

    card = text("Sources/Zeus/Explanation/ExplanationDesktopCard.swift")
    card_apply = function_body(card, "func applyScreenSharePolicy(visibleInShare: Bool)")
    if "visibleInShare = visibleInShare" not in card_apply:
        found.append("a new explanation card forgets the share choice")
    if "visibleInShare" not in function_body(card, "private func basePanel("):
        found.append("a new explanation panel does not use the share choice")

    tour = text("Sources/Zeus/Mac/WalkthroughController.swift")
    if "CaptureSharePlan.decide" not in function_body(tour, "private func shareDecision()"):
        found.append("the walkthrough does not consult the capture and share decision")
    present = function_body(tour, "private func present()")
    if "needsFreshCapture" not in present or "recaptureScreens" not in present:
        found.append("a walkthrough step does not refresh a stale capture")
    if "CGRequestScreenCaptureAccess" in tour:
        found.append("the walkthrough requests Screen Recording")

    for path in (
        "Sources/Zeus/Screen/ScreenCapture.swift",
        "Sources/Zeus/Explanation/ExplanationScreenContext.swift",
    ):
        body = text(path)
        if "CaptureSharePlan.decide" not in body:
            found.append(f"{path} does not use the capture decision")
        if "CGPreflightScreenCaptureAccess" not in body:
            found.append(f"{path} does not preflight Screen Recording")
        if "CGRequestScreenCaptureAccess" in body:
            found.append(f"{path} requests Screen Recording")
        if "excludingApplications" not in body:
            found.append(f"{path} does not exclude Zeus from the capture")
    return found


def function_body(source, signature):
    start = source.index(signature)
    brace = source.index("{", start)
    depth = 0
    for index in range(brace, len(source)):
        depth += {"{": 1, "}": -1}.get(source[index], 0)
        if depth == 0:
            return source[brace:index + 1]
    raise AssertionError(signature)


class CaptureSharePathTests(unittest.TestCase):
    def test_explain_and_walkthrough_use_the_capture_share_plan(self):
        self.assertEqual(problems(), [])
