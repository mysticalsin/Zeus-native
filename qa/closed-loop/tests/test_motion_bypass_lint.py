"""Overlay and avatar motion goes through Motion.reducible, so Reduce Motion can turn it off.

Pass 2: a raw curve on .animation, withAnimation, a digit roll, or a phase animator has to name
Reduce Motion in that expression, or sit in a block that already returned when motion is reduced.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
APP = ROOT / "Sources/Zeus"
FILES = [
    ROOT / "Sources/Zeus/Overlay/BuddyOverlayView.swift",
    ROOT / "Sources/Zeus/Avatar/LivingMascot.swift",
    ROOT / "Sources/Zeus/Avatar/Avatar.swift",
]
RAW = re.compile(r"(?:withAnimation|\.animation)\((?!Motion\.reducible\b)")
CURVE = re.compile(r"\.(?:spring|easeInOut|easeIn|easeOut|linear|timingCurve|interpolatingSpring|snappy|bouncy|smooth)\b")
MARKER = re.compile(
    r"reduceMotion|ReduceMotion|Motion\.reduced|Motion\.reducible|Motion\.live\(|Motion\.page\(|"
    r"Motion\.feedback\(|Motion\.spring\(|OnboardingTransition|Glass\.(?:spring|quick)|TopBarStyle\.|"
    r"AlertStyle|ScribeMeetingCardMotion|wingsSpring|RecordingMotion|MotionTokens\.|"
    r"AlertMotion\.reducedFade|Motion\.crossfadeDuration"
)
CROSSFADE = re.compile(r"Motion\.crossfadeDuration|AlertMotion\.reducedFade|MotionTokens\.crossfadeDuration")
SPRINGY = re.compile(r"\.(?:spring|snappy|bouncy|smooth|interpolatingSpring)\b")
CALL = re.compile(r"(?<![\w.])withAnimation\s*(?:\(|\{)|\.animation\(")


def code_lines(text):
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip().startswith("//"):
            yield number, line


def blank_comments(source):
    """Blank // and /* */ comments. A // inside a string stays. Newlines stay so line numbers hold."""
    out = []
    in_string = in_line = in_block = False
    i = 0
    chars = source
    while i < len(chars):
        c = chars[i]
        nxt = chars[i + 1] if i + 1 < len(chars) else ""
        if in_line:
            if c == "\n":
                in_line = False
                out.append(c)
            else:
                out.append(" ")
        elif in_block:
            if c == "*" and nxt == "/":
                in_block = False
                out.append("  ")
                i += 1
            else:
                out.append("\n" if c == "\n" else " ")
        elif in_string:
            out.append(c)
            if c == "\\" and i + 1 < len(chars):
                out.append(chars[i + 1])
                i += 1
            elif c == '"':
                in_string = False
        elif c == "/" and nxt == "/":
            in_line = True
            out.append("  ")
            i += 1
        elif c == "/" and nxt == "*":
            in_block = True
            out.append("  ")
            i += 1
        else:
            if c == '"':
                in_string = True
            out.append(c)
        i += 1
    return "".join(out)


def argument(text, open_paren):
    depth = 0
    i = open_paren
    start = open_paren + 1
    while i < len(text):
        if text[i] == "(":
            depth += 1
        elif text[i] == ")":
            depth -= 1
            if depth == 0:
                return text[start:i]
        i += 1
    return text[start:]


def line_number(text, index):
    return text.count("\n", 0, index) + 1


def enclosing_allows_motion(text, index):
    """True when this call is in the motion-on branch: an if !reduceMotion block, a guard that
    returned, or the code after `if reduceMotion { return ... }`."""
    depth = 0
    i = index
    while i > 0:
        c = text[i - 1]
        if c == "}":
            depth += 1
        elif c == "{":
            if depth == 0:
                line_start = text.rfind("\n", 0, i) + 1
                prev = text.rfind("\n", 0, max(0, line_start - 1)) + 1
                header = text[prev:i]
                if re.search(r"if\s*!\s*(?:reduceMotion|Motion\.reduced|systemReduceMotion)\b", header):
                    return True
                if re.search(r"if\s+(?:reduceMotion|Motion\.reduced)\b", header) and not re.search(
                    r"if\s*!\s*(?:reduceMotion|Motion\.reduced)\b", header
                ):
                    return "reduced"
                body = text[i:index]
                if re.search(r"guard\b[^{]*!(?:reduceMotion|Motion\.reduced|systemReduceMotion)\b", body):
                    return True
                if re.search(r"guard\b[^{]*\breduceMotion\s*:", body):
                    return True
                if re.search(r"if\s+(?:reduceMotion|Motion\.reduced)\b[^{]*\{\s*return\b", body):
                    return True
            else:
                depth -= 1
        i -= 1
    return False


def in_reduce_motion_ternary(text, index):
    """True when a `reduceMotion ?` or `Motion.reduced ?` wraps this call."""
    depth = 0
    i = index
    while i > 0:
        c = text[i - 1]
        if c == ")":
            depth += 1
        elif c == "(":
            if depth == 0:
                pass
            else:
                depth -= 1
        elif c == "?" and depth == 0:
            start = max(0, i - 180)
            window = text[start:i]
            if re.search(r"reduceMotion|Motion\.reduced", window):
                return True
        elif c in "{};" and depth == 0:
            break
        i -= 1
    return False


def raw_motion_ignoring_reduce_motion(source):
    """Call sites whose curve still runs when Reduce Motion is on."""
    text = blank_comments(source)
    found = []
    for match in CALL.finditer(text):
        token = match.group(0)
        if token.startswith("withAnimation") and token.rstrip().endswith("{"):
            gate = enclosing_allows_motion(text, match.start())
            if gate is True:
                continue
            found.append(f"line {line_number(text, match.start())}: withAnimation {{")
            continue
        open_paren = match.end() - 1
        if text[open_paren] != "(":
            continue
        args = argument(text, open_paren)
        stripped = args.lstrip()
        if stripped.startswith("minimumInterval"):
            continue
        if not CURVE.search(args):
            continue
        if MARKER.search(args) or in_reduce_motion_ternary(text, match.start()):
            continue
        gate = enclosing_allows_motion(text, match.start())
        if gate is True:
            continue
        if gate == "reduced" and CROSSFADE.search(args) and not SPRINGY.search(args):
            continue
        snippet = " ".join(args.split())
        if len(snippet) > 140:
            snippet = snippet[:140] + "…"
        found.append(f"line {line_number(text, match.start())}: {snippet}")
    for match in re.finditer(r"\.contentTransition\(\s*\.numericText\(", text):
        window = text[max(0, match.start() - 80):match.end()]
        if re.search(r"reduceMotion|Motion\.reduced", window):
            continue
        found.append(f"line {line_number(text, match.start())}: contentTransition(.numericText())")
    for match in re.finditer(r"\.phaseAnimator\(", text):
        window = text[max(0, match.start() - 220):match.start()]
        if re.search(r"reduceMotion|Motion\.reduced", window):
            continue
        found.append(f"line {line_number(text, match.start())}: phaseAnimator")
    return found


class MotionBypassLint(unittest.TestCase):
    def test_overlay_and_avatar_animation_uses_the_motion_helper(self):
        raw = []
        for path in FILES:
            text = path.read_text()
            for number, line in code_lines(text):
                if RAW.search(line):
                    raw.append(f"{path.relative_to(ROOT)}:{number}: {line.strip()}")
        self.assertEqual(raw, [])

    def test_a_bare_curve_is_flagged_and_a_reduce_motion_branch_is_not(self):
        bare = raw_motion_ignoring_reduce_motion(
            'Toggle("On") { }\n.animation(.spring(response: 0.28, dampingFraction: 0.85), value: on)\n'
        )
        self.assertEqual(len(bare), 1)
        self.assertIn(".spring", bare[0])
        allowed = "\n".join([
            '.animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85), value: on)',
            '.animation(Motion.reduced ? .easeInOut(duration: Motion.crossfadeDuration) : .spring(response: 0.36, dampingFraction: 0.85), value: step)',
            '.transition(reduceMotion ? .identity : .opacity.animation(.easeOut(duration: 0.05)))',
            'func sweep() {\nguard !reduceMotion else { return }\nwithAnimation(.easeInOut(duration: 1.8)) { sweep = 1 }\n}',
            'func removal() {\nif reduceMotion { return .opacity }\nreturn .opacity.animation(.spring(response: 0.36, dampingFraction: 0.82))\n}',
            'if !reduceMotion {\n.animation(.easeOut(duration: 0.6), value: open)\n}',
            '.contentTransition(reduceMotion ? .identity : .numericText())',
            'if animated, !Motion.reduced { base.phaseAnimator([false, true]) { c, h in c } }',
        ])
        hits = raw_motion_ignoring_reduce_motion(allowed)
        self.assertEqual(hits, [], hits)
        self.assertTrue(raw_motion_ignoring_reduce_motion("withAnimation { value = 1 }\n"))
        self.assertTrue(raw_motion_ignoring_reduce_motion('.contentTransition(.numericText())\n'))
        self.assertEqual(raw_motion_ignoring_reduce_motion("// .animation(.spring(response: 0.3, dampingFraction: 0.8), value: x)\n"), [])

    def test_reduce_motion_polishes_raw_ui_animations(self):
        problems = []
        for path in sorted(APP.rglob("*.swift")):
            for hit in raw_motion_ignoring_reduce_motion(path.read_text(encoding="utf-8")):
                problems.append(f"{path.relative_to(ROOT)}: {hit}")
        self.assertEqual(problems, [])


if __name__ == "__main__":
    unittest.main()
