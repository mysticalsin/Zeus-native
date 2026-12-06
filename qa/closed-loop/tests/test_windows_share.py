import importlib.util
import json
import tempfile
import unittest
from pathlib import Path


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


_REPO = Path(__file__).resolve().parents[3]
share = _load("zeus_windows_share", _REPO / "qa/windows-build/share.py")
prepare = _load("zeus_windows_prepare", _REPO / "qa/portable-core/prepare.py")
runner = _load("zeus_windows_run", _REPO / "qa/windows-build/run.py")


class WindowsShareLimitTests(unittest.TestCase):
    def test_support_names_and_mac_only_markers_come_from_the_shared_source(self):
        self.assertEqual(share.shared_source(), "Sources/ZeusCore/ZeusPaths.swift")
        self.assertEqual(share.shared_interior_names(), [
            "bin", "ChromeExtension", "runs", "zeus.sock", "chrome.sock",
            "insomnia-journal.json", "hands-commands.log", "learned-shortcuts.json",
        ])
        markers = share.mac_os_only_markers()
        for name in ("Sources/Zeus", "ZeusFling", "ZeusObjCGuard", "ZeusWhisperKit",
                     "CZeusVisual", "FluidAudio", "unix-socket-transport", "chrome-native-host-file"):
            self.assertIn(name, markers)
        self.assertNotIn("Sources/ZeusCore", markers)
        package = share.production_package_text()
        self.assertIn('platforms: [.macOS("14.2")]', package)
        self.assertIn('.executable(name: "Zeus"', package)
        self.assertNotIn("Zeus Desk", package)

    def test_windows_package_omits_the_mac_floor_and_refuses_other_groups(self):
        with tempfile.TemporaryDirectory(prefix="zeus-win-share-") as directory:
            root = prepare.prepare(Path(directory), "windows-path", platform_name="win32")
            text = (root / "Package.swift").read_text()
            copied = [row["source"] for row in json.loads((root / "validation-manifest.json").read_text())["files"]]
            self.assertEqual(share.windows_package_rejects(text, copied), [])
            self.assertNotIn("platforms:", text)
            self.assertIn('name: "ZeusPortableValidation"', text)
            linux = prepare.prepare(Path(directory) / "linux-out", "windows-path", platform_name="linux")
            linux_text = (linux / "Package.swift").read_text()
            self.assertIn('platforms: [.macOS("14.2")]', linux_text)
        with self.assertRaises(ValueError):
            prepare.prepare(Path(tempfile.mkdtemp(prefix="zeus-win-refuse-")), "polyglot", platform_name="win32")

    def test_receipt_never_records_a_tip_exact_pass(self):
        receipt = runner.path_receipt(
            head="f808aa660e778c5aecc8c0e64328ca9e9a8651ea",
            dirty=False,
            platform_name="linux",
            groups=["windows-path"],
            swift="Swift 6.2",
            results=[{"exit_code": 0}],
        )
        self.assertFalse(receipt["tip_exact_pass"])
        self.assertEqual(receipt["soft_digests"], "void")
        self.assertEqual(receipt["tested_sha"], "f808aa660e778c5aecc8c0e64328ca9e9a8651ea")
        self.assertEqual(receipt["base_tip"], "f808aa660e778c5aecc8c0e64328ca9e9a8651ea")
        self.assertTrue(receipt["group_tests_completed"])
        dirty = runner.path_receipt(
            head="f808aa660e778c5aecc8c0e64328ca9e9a8651ea",
            dirty=True,
            platform_name="win32",
            groups=["windows-path"],
            swift=None,
            results=[{"exit_code": None}],
        )
        self.assertIsNone(dirty["tested_sha"])
        self.assertFalse(dirty["tip_exact_pass"])
        self.assertFalse(dirty["group_tests_completed"])
        self.assertEqual(dirty["pull_request_754"], "separate program; not this slice")

    def test_windows_job_sits_beside_the_two_tip_exact_mac_jobs(self):
        self.assertEqual(share.windows_workflow_problems(), [])
        self.assertEqual(share.document_problems(), [])
        job = share.windows_job_text()
        self.assertIn("runs-on: windows-latest", job)
        self.assertNotIn("macos-15", job)


if __name__ == "__main__":
    unittest.main(verbosity=2)
