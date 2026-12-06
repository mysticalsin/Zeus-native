"""Top-bar icons span the row, every icon grows on click, and Home drops for the notch.

The Swift tests in Tests/ZeusCoreTests/TopBarIconRowTests.swift are the math guard.
This file locks the source wiring those tests describe. It does not draw the notch
and it is not on-screen acceptance.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
ROW = ROOT / "Sources/ZeusCore/TopBar/TopBarIconRow.swift"
VIEWS = ROOT / "Sources/Zeus/TopBar/TopBarViews.swift"
NOTCH = ROOT / "Sources/Zeus/Notch/NotchView.swift"
CONTROLLER = ROOT / "Sources/Zeus/Notch/NotchController.swift"
_NEXT_TYPE = re.compile(r"\n(?:private |fileprivate |public |internal )?struct ")
_NEXT_MEMBER = re.compile(r"\n    (?:private |fileprivate )?func |\n    private var ")


def type_body(text, name):
    start = text.index(f"struct {name}")
    match = _NEXT_TYPE.search(text, start + 1)
    return text[start:match.start() if match else len(text)]


def member_body(text, signature):
    start = text.index(signature)
    match = _NEXT_MEMBER.search(text, start + len(signature))
    return text[start:match.start() if match else len(text)]


def home_drop_problems(notch, controller):
    problems = []
    if "guard topBar?.selectedTab == .home else { return 0 }" not in notch:
        problems.append("Home drop is not limited to the Home tab")
    if "TopBarIconRow.homeDrop(screenHeight:" not in notch:
        problems.append("the notch does not ask TopBarIconRow for the Home drop")
    if "home && homeDrop.isFinite ? max(homeDrop, 0) : 0" not in notch:
        problems.append("the panel height ignores the drop except on Home")
    if "GlanceTopBar.tabRowTop + (topBar.selectedTab == .home ? max(homeDrop, 0) : 0)" not in notch:
        problems.append("Home content does not move down with the drop")
    if "TopBarIconRow.homeDrop(screenHeight: screen.frame.height)" not in controller:
        problems.append("hit testing does not use the same Home drop as the drawing")
    return problems


def header_problems(views):
    problems = []
    if "struct TopBarHeader" not in views:
        return ["the top bar header is missing"]
    header = type_body(views, "TopBarHeader")
    if "FullWidthIconRow(" not in header:
        problems.append("the icon row is not the full-width layout")
    if ".frame(maxWidth: .infinity)" not in header:
        problems.append("the icon row does not take the full width it is offered")
    if "PressableStyle" in header:
        problems.append("a top-bar icon still uses the shrink press style")
    if header.count("TopBarIconButtonStyle()") < 4:
        problems.append("not every icon button uses the click-grow style")
    if 'Image(systemName: "ellipsis")' not in header or '"notch.more"' not in header:
        problems.append("the last icon (more) is missing")
    else:
        more = header[header.index('Image(systemName: "ellipsis")'):header.index('"notch.more"')]
        if "TopBarIconButtonStyle()" not in more:
            problems.append("the last icon (more) does not grow on click")
    for name in ("func item(", "func quickItem(", "func headerCircleButton("):
        if name not in header or "TopBarIconButtonStyle()" not in member_body(header, name):
            problems.append(f"{name} does not grow on click")
    if "struct TopBarIconButtonStyle" not in views:
        problems.append("the click-grow style is missing")
    else:
        style = type_body(views, "TopBarIconButtonStyle")
        if "TopBarIconRow.growScale" not in style:
            problems.append("the click style does not use the shared grow scale")
        make_body = style.split("func makeBody", 1)[-1]
        if "Motion.reduced" in make_body:
            problems.append("the click style reads Reduce Motion inside makeBody")
    return problems


class TopBarIconRowLint(unittest.TestCase):
    def test_the_row_grows_every_icon_and_home_drops_only_on_home(self):
        row = ROW.read_text()
        self.assertIn("public static let growScale: CGFloat = 1.08", row)
        self.assertIn("public static let homeDropFraction: CGFloat = 0.02", row)
        self.assertIn("guard pressed, !reduceMotion, count > 0, (0..<count).contains(index) else { return 1 }", row)
        self.assertIn("return growScale", row)
        self.assertIn("return (screenHeight * homeDropFraction * 10).rounded() / 10", row)
        self.assertEqual(header_problems(VIEWS.read_text()), [])
        self.assertEqual(home_drop_problems(NOTCH.read_text(), CONTROLLER.read_text()), [])

    def test_a_header_that_shrinks_the_last_icon_fails(self):
        sample = """
struct TopBarHeader: View {
    var body: some View {
        HStack {
            Button { } label: { Image(systemName: "ellipsis") }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("notch.more")
        }
    }
}
struct Next: View {}
"""
        self.assertTrue(header_problems(sample))

    def test_a_home_drop_applied_to_every_page_fails(self):
        notch = "let drop = TopBarIconRow.homeDrop(screenHeight: facts?.frame.height ?? 0)\n"
        self.assertTrue(home_drop_problems(notch, ""))


if __name__ == "__main__":
    unittest.main()
