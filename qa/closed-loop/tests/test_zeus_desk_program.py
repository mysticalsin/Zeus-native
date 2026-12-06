import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]


class ZeusDeskProgramPath(unittest.TestCase):
    def test_the_gpl_program_stays_out_of_the_zeus_package(self):
        zeus = (ROOT / "Package.swift").read_text(encoding="utf-8")
        self.assertNotIn("ZeusDesk", zeus)
        self.assertNotIn("Utilities/ZeusDesk", zeus)

        desk_root = ROOT / "Utilities" / "ZeusDesk"
        desk = (desk_root / "Package.swift").read_text(encoding="utf-8")
        self.assertIn('name: "ZeusDesk"', desk)
        self.assertIn('name: "ZeusDesk"', desk.split("executableTarget", 1)[1])
        self.assertNotIn("ZeusCore", desk)
        self.assertNotIn("../Sources/Zeus", desk)

        license_text = (desk_root / "LICENSE").read_text(encoding="utf-8")
        self.assertIn("GNU GENERAL PUBLIC LICENSE", license_text)
        self.assertIn("Version 3", license_text)

        identity = (ROOT / "Sources/ZeusCore/Desk/ZeusDeskProgram.swift").read_text(encoding="utf-8")
        self.assertIn('bundleIdentifier = "app.zeus.desk"', identity)
        self.assertIn('sourcePath = "Utilities/ZeusDesk"', identity)
        self.assertIn("does not link", identity)

        linked = []
        for path in desk_root.rglob("*.swift"):
            text = path.read_text(encoding="utf-8", errors="replace")
            if "import Zeus" in text or "ZeusCore" in text:
                linked.append(str(path.relative_to(ROOT)))
        self.assertEqual(linked, [])


if __name__ == "__main__":
    unittest.main()
