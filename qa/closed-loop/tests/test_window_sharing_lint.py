"""Every window Zeus creates must take the screen-sharing policy.

A new NSWindow or NSPanel is readable by screen shares by default, so "Show Zeus in screen shares: off"
does nothing for it until something writes `sharingType`. Each construction site has to call
`ZeusWindowSharing.applyCurrent(to:)` (or exclude itself with `sharingType = .none`) right after.
System panels (alerts, open and save panels, popovers, sheets) are AppKit's and are not covered here.
"""
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[3]
SOURCES = ROOT / "Sources" / "Zeus"
COVERED = ("ZeusWindowSharing.applyCurrent(to:", "sharingType = .none")
LOOKAHEAD = 14


SUBCLASS = re.compile(r"class (\w+)(?:<[^>]*>)?: *NS(?:Panel|Window)\b")
APPKIT = frozenset({"NSPanel", "NSWindow"})


def subclasses():
    return {name for path in SOURCES.rglob("*.swift") for name in SUBCLASS.findall(path.read_text())}


def construction_sites(text, custom=frozenset()):
    """AppKit's two window classes and every subclass of them in the app, wherever one is called."""
    names = "|".join(sorted(APPKIT | set(custom)))
    call = re.compile(rf"(?<![\w.])({names})\(")
    for index, line in enumerate(text.split("\n")):
        code = line.split("//")[0]
        if "func " in code or "class " in code:
            continue
        for match in call.finditer(code):
            yield index, match.group(1)


def uncovered(text, self_covering, custom=frozenset()):
    lines = text.split("\n")
    return [
        (index + 1, name)
        for index, name in construction_sites(text, custom)
        if name not in self_covering
        and not any(marker in "\n".join(lines[index:index + LOOKAHEAD]) for marker in COVERED)
    ]


class WindowSharingLint(unittest.TestCase):
    def test_every_window_takes_the_screen_sharing_policy(self):
        factory = (SOURCES / "UI" / "PanelKit.swift").read_text()
        # The shared panel class applies the policy in its own initializer, so its callers need nothing.
        body = factory.split("final class BorderlessKeyPanel", 1)[1]
        self.assertIn("ZeusWindowSharing.applyCurrent(to: self)", body)
        custom = subclasses()
        missing = [
            f"{path.relative_to(ROOT)}:{line} {name}"
            for path in sorted(SOURCES.rglob("*.swift"))
            for line, name in uncovered(path.read_text(), {"BorderlessKeyPanel"}, custom)
        ]
        self.assertEqual(missing, [], "windows created without the screen-sharing policy")

    def test_the_lint_sees_a_new_window_that_forgot(self):
        forgot = "let panel = NSPanel(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)\npanel.orderFront(nil)"
        wrapped = "let win = NSWindow(\n    contentRect: .zero,\n    styleMask: [])"
        self.assertEqual(uncovered(forgot, set()), [(1, "NSPanel")])
        self.assertEqual(uncovered(wrapped, set()), [(1, "NSWindow")])
        self.assertEqual(uncovered(forgot + "\nZeusWindowSharing.applyCurrent(to: panel)", set()), [])


if __name__ == "__main__":
    unittest.main()
