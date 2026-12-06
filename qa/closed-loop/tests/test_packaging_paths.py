import importlib.util
import tempfile
import unittest
from pathlib import Path


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


_CLOSED_LOOP = Path(__file__).resolve().parents[1]
_REPO = _CLOSED_LOOP.parents[1]
paths = _load("zeus_packaging_paths", _CLOSED_LOOP / "packaging_paths.py")
gate = _load("zeus_packaging_gate", _CLOSED_LOOP / "gate.py")


class PackagingPathTests(unittest.TestCase):
    def test_windows_drive_unc_and_backslash_receipts_are_rejected(self):
        # Linux Path.is_absolute() is false for C:\ and C:/, so the gate has to reject them itself.
        temporary = tempfile.TemporaryDirectory(prefix="zeus-path-receipt-")
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name).resolve()
        (root / "test.log").write_text("ok\n")
        nested = root / "native-evidence"
        nested.mkdir()
        (nested / "result.json").write_text("{}\n")
        self.assertEqual(gate.artifact(root, "test.log").name, "test.log")
        self.assertEqual(gate.artifact(root, "native-evidence/result.json").name, "result.json")
        refused = (
            r"C:\repo\test.log",
            "C:/repo/test.log",
            "C:test.log",
            r"\\server\share\test.log",
            "//server/share/test.log",
            r"native-evidence\result.json",
            "../test.log",
            "/tmp/test.log",
            "foo/../../etc/passwd",
            "foo/./test.log",
            "",
            None,
        )
        for relative in refused:
            with self.subTest(relative=relative):
                with self.assertRaises(ValueError):
                    gate.artifact(root, relative)

    def test_package_stage_stays_inside_the_build_directory(self):
        temporary = tempfile.TemporaryDirectory(prefix="zeus-path-stage-")
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name).resolve()
        build = root / "build"
        stage = paths.make_package_stage(build)
        self.assertTrue(stage.name.startswith(".zeus-package."))
        self.assertTrue(paths.stage_inside(build, stage))
        self.assertEqual((stage / "ZEUS-stage.txt").read_text(), "stage\n")
        outside = root / "outside"
        outside.mkdir()
        self.assertFalse(paths.stage_inside(build, outside))
        self.assertFalse(paths.stage_inside(build, build / ".." / "outside"))
        self.assertFalse(paths.stage_inside(build, build))
        linked = build / "linked-stage"
        try:
            linked.symlink_to(stage, target_is_directory=True)
        except OSError:
            linked.write_text("not-a-directory\n")
            self.assertFalse(linked.is_dir())
            self.assertFalse(paths.stage_inside(build, linked))
        else:
            self.assertTrue(linked.is_symlink())
            self.assertFalse(paths.stage_inside(build, linked))

    def test_windows_package_stage_cannot_leave_its_parent_or_drive(self):
        parent = r"C:\repo\build"
        self.assertTrue(paths.windows_stage_inside(parent, r"C:\repo\build\.zeus-package.abc"))
        self.assertTrue(paths.windows_stage_inside("C:/repo/build", "C:/repo/build/.zeus-package.abc"))
        self.assertTrue(paths.windows_stage_inside(parent, r"C:\repo\build\.zeus-package.abc\image"))
        refused = (
            r"C:\repo\other\.zeus-package.abc",
            r"C:\repo\build\..\outside",
            r"D:\repo\build\.zeus-package.abc",
            r"\\server\share\.zeus-package.abc",
            r"C:\repo\build",
            r"build\.zeus-package.abc",
            "",
        )
        for stage in refused:
            with self.subTest(stage=stage):
                self.assertFalse(paths.windows_stage_inside(parent, stage))
        self.assertFalse(paths.windows_stage_inside("", parent))

    def test_install_stage_matches_either_separator(self):
        self.assertTrue(paths.staged_install_app("/tmp/Apps/.zeus-install.abc/Zeus.app"))
        self.assertTrue(paths.staged_install_app(r"C:\Users\me\.zeus-install.abc\Zeus.app"))
        self.assertTrue(paths.staged_install_app("C:/Users/me/.zeus-install.abc/Zeus.app"))
        for path in ("/tmp/Zeus.app", "/tmp/.zeus-install.abc/NotZeus.app",
                     "/tmp/.zeus-install.abc/Zeus.app/extra", "", None):
            with self.subTest(path=path):
                self.assertFalse(paths.staged_install_app(path))

    def test_current_packaging_scripts_keep_relative_stage_directories(self):
        self.assertEqual(paths.packaging_script_problems(_REPO), [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
