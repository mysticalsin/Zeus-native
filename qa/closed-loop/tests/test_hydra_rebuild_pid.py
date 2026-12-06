"""Selftests for the Hydra rebuild pid rule. No app is launched and nothing is signed."""
import io
import json
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hydra_rebuild_pid as rule  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
TIP = "0123456789abcdef0123456789abcdef01234567"
OTHER = "fedcba9876543210fedcba9876543210fedcba98"
OLD = "cdhash:" + "ab" * 20
NEW = "cdhash:" + "cd" * 20
SCRATCH = "/Users/toto/AI-Brain-build/zeus-hydra/build/Zeus.app/Contents/MacOS/Zeus"
INSTALLED = "/Applications/Zeus.app/Contents/MacOS/Zeus"


def process(pid, executable=SCRATCH, image=NEW, alive=True, started=2000):
    return {"pid": pid, "executable": executable, "image_id": image, "alive": alive, "started_at": started}


def before(*rows):
    return {"processes": list(rows)}


def rebuild(image=NEW, tip=TIP, finished=1500, executable=SCRATCH):
    return {"kind": "hydra-rebuild", "tip": tip, "executable": executable, "image_id": image, "finished_at": finished}


def admitted():
    return rule.admit(
        before(process(100, INSTALLED, OLD, started=1000)),
        process(200, started=1600),
        rebuild(),
        TIP,
    )


class HydraRebuildPidTests(unittest.TestCase):
    def test_a_pid_that_starts_after_the_rebuild_is_admitted(self):
        result = admitted()
        self.assertEqual(result["pid"], 200)
        self.assertEqual(result["tip"], TIP)
        self.assertEqual(result["image_id"], NEW)
        self.assertEqual(result["executable"], SCRATCH)

    def test_the_pre_rebuild_pid_is_refused(self):
        with self.assertRaisesRegex(rule.Refusal, "already running"):
            rule.admit(before(process(100, started=1000)), process(100, started=1600), rebuild(), TIP)

    def test_reusing_the_same_pid_number_after_the_rebuild_is_refused(self):
        # The old process exited and the kernel handed the number out again.
        with self.assertRaisesRegex(rule.Refusal, "already running"):
            rule.admit(
                before(process(100, alive=False, image=OLD, started=1000)),
                process(100, started=1600),
                rebuild(),
                TIP,
            )

    def test_a_new_pid_with_the_pre_rebuild_image_is_refused(self):
        with self.assertRaisesRegex(rule.Refusal, "not the rebuilt image"):
            rule.admit(before(), process(200, image=OLD, started=1600), rebuild(), TIP)

    def test_a_new_pid_that_started_before_the_rebuild_finished_is_refused(self):
        with self.assertRaisesRegex(rule.Refusal, "before the rebuild finished"):
            rule.admit(before(), process(200, started=1500), rebuild(), TIP)

    def test_a_path_other_than_the_rebuilt_executable_is_refused(self):
        other = "/Users/toto/AI-Brain-build/zeus-hydra/other/Zeus.app/Contents/MacOS/Zeus"
        with self.assertRaisesRegex(rule.Refusal, "not the rebuilt Zeus"):
            rule.admit(before(), process(200, executable=other, started=1600), rebuild(), TIP)

    def test_the_installed_copy_is_outside_the_harness(self):
        with self.assertRaisesRegex(rule.Refusal, "/Applications"):
            rule.admit(before(), process(200, executable=INSTALLED, started=1600), rebuild(executable=INSTALLED), TIP)

    def test_a_live_process_on_the_rebuild_path_blocks_the_path_check(self):
        with self.assertRaisesRegex(rule.Refusal, "pid 100 is running"):
            rule.path_clear(SCRATCH, before(process(100, alive=True), process(300, INSTALLED, OLD)))

    def test_an_installed_zeus_leaves_the_scratch_path_clear(self):
        result = rule.path_clear(SCRATCH, before(process(300, INSTALLED, OLD, alive=True)))
        self.assertEqual(result["executable"], SCRATCH)

    def test_a_dead_process_on_the_rebuild_path_does_not_block_it(self):
        result = rule.path_clear(SCRATCH, before(process(100, alive=False, started=1000)))
        self.assertEqual(result["executable"], SCRATCH)

    def test_an_empty_live_set_leaves_the_scratch_path_clear(self):
        self.assertEqual(rule.path_clear(SCRATCH, before())["executable"], SCRATCH)

    def test_a_cdhash_is_not_compared_with_a_sha256(self):
        digest = "sha256:" + "ab" * 32
        with self.assertRaisesRegex(rule.Refusal, "different schemes"):
            rule.admit(before(), process(200, image=digest, started=1600), rebuild(), TIP)

    def test_the_checkout_tip_has_to_match_the_rebuild_record(self):
        with self.assertRaisesRegex(rule.Refusal, "checkout tip"):
            rule.admit(before(), process(200, started=1600), rebuild(), OTHER)

    def test_relative_dotdot_and_non_zeus_paths_are_unusable(self):
        for executable in ("build/Zeus.app/Contents/MacOS/Zeus",
                           "/tmp/../tmp/Zeus.app/Contents/MacOS/Zeus",
                           "/tmp/Zeus.app/Contents/MacOS/Zeus/extra",
                           "/tmp//Zeus.app/Contents/MacOS/Zeus"):
            with self.subTest(executable=executable):
                with self.assertRaises(rule.RecordError):
                    rule.lexical_executable(executable, scratch=True)

    def test_unknown_keys_and_a_boolean_pid_are_unusable(self):
        row = process(200)
        row["verdict"] = "PASS"
        with self.assertRaises(rule.RecordError):
            rule.parse_process(row, scratch=True)
        row = process(True)  # bool is an int subclass; it is not a pid.
        with self.assertRaises(rule.RecordError):
            rule.parse_process(row, scratch=True)

    def test_a_repeated_before_pid_is_unusable(self):
        with self.assertRaisesRegex(rule.RecordError, "repeats a pid"):
            rule.parse_before(before(process(100, started=1000), process(100, INSTALLED, OLD, started=900)))

    def test_the_module_does_not_name_a_signing_tool(self):
        source = Path(rule.__file__).read_text(encoding="utf-8")
        for banned in ("codesign", "subprocess", "os.system", "--sign", "--force"):
            self.assertNotIn(banned, source, banned)

    def test_the_harness_doc_only_displays_a_signature(self):
        text = (ROOT / "docs/HYDRA-REBUILD-SMOKE.md").read_text(encoding="utf-8")
        commands = [line.strip() for line in text.splitlines() if "codesign " in line]
        self.assertGreaterEqual(len(commands), 2)
        for command in commands:
            self.assertIn("--display", command)
            self.assertNotIn("--sign", command)
            self.assertNotIn("--force", command)
        self.assertIn("not a tip-exact PASS", text)

    def test_admit_cli_names_the_pid_without_a_pass_word(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "before.json").write_text(json.dumps(before(process(100, INSTALLED, OLD, started=1000))))
            (root / "after.json").write_text(json.dumps(process(200, started=1600)))
            (root / "rebuild.json").write_text(json.dumps(rebuild()))
            out, err = io.StringIO(), io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                code = rule.main(["admit", "--before", str(root / "before.json"), "--after", str(root / "after.json"),
                                  "--rebuild", str(root / "rebuild.json"), "--tip", TIP])
        self.assertEqual(code, 0)
        self.assertEqual(err.getvalue(), "")
        text = out.getvalue().strip()
        self.assertEqual(text, f"admitted pid=200 tip={TIP}")
        self.assertNotIn("PASS", text.upper())

    def test_a_refused_admit_exits_2(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "before.json").write_text(json.dumps(before(process(200, started=1000))))
            (root / "after.json").write_text(json.dumps(process(200, started=1600)))
            (root / "rebuild.json").write_text(json.dumps(rebuild()))
            err = io.StringIO()
            with redirect_stdout(io.StringIO()), redirect_stderr(err):
                code = rule.main(["admit", "--before", str(root / "before.json"), "--after", str(root / "after.json"),
                                  "--rebuild", str(root / "rebuild.json"), "--tip", TIP])
        self.assertEqual(code, 2)
        self.assertIn("already running", err.getvalue())

    def test_a_broken_record_exits_64(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "live.json"
            path.write_text('{"processes": [{"pid": 1, "pid": 2}]}')
            err = io.StringIO()
            with redirect_stdout(io.StringIO()), redirect_stderr(err):
                code = rule.main(["path-check", "--executable", SCRATCH, "--live", str(path)])
        self.assertEqual(code, 64)
        self.assertIn("duplicate JSON key", err.getvalue())


if __name__ == "__main__":
    unittest.main(verbosity=2)
