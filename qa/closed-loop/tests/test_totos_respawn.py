# The post-merge helper must not treat a pre-kill Zeus pid, a soft digest, or a
# Linux process as a new-pid observation. No Zeus is launched here.
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import totos_respawn as respawn  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "scripts/totos-respawn.sh"
TIP = "a" * 40
OTHER = "b" * 40
SHA = "cd" * 32
ROOT_PATH = "/Users/totos/AI-Brain-build"
SCRATCH = ROOT_PATH + "/zeus-totos-respawn/" + TIP
BINARY = SCRATCH + "/build/Zeus.app/Contents/MacOS/Zeus"
OLD = ROOT_PATH + "/zeus-totos-respawn/" + OTHER + "/build/Zeus.app/Contents/MacOS/Zeus"
INODE = "16777220:99"
OLD_INODE = "16777220:50"


def observation(**overrides):
    base = {
        "platform": "Darwin",
        "ci": False,
        "soft_digest": None,
        "tip": TIP,
        "head": TIP,
        "tree_clean": True,
        "scratch": SCRATCH,
        "respawn_root": ROOT_PATH,
        "binary": BINARY,
        "previous": [{"pid": 100, "exe": OLD, "inode": OLD_INODE}],
        "alive_after_kill": [],
        "candidates": [{"pid": 300, "exe": BINARY, "inode": INODE}],
        "build_status": "built",
        "binary_inode": INODE,
        "binary_sha256": SHA,
        "launch_attempted": False,
    }
    base.update(overrides)
    return base


def run_script(*args, stdin=None, env=None):
    merged = os.environ.copy()
    merged.pop("CI", None)
    merged.pop("GITHUB_ACTIONS", None)
    if env:
        merged.update(env)
    return subprocess.run(
        ["bash", str(SCRIPT), *args],
        input=stdin,
        text=True,
        capture_output=True,
        env=merged,
        check=False,
    )


class NewPidDecisionTests(unittest.TestCase):
    def test_hydra_rebuild_accepts_only_a_pid_absent_from_the_pre_kill_set(self):
        receipt, code = respawn.decide(observation())
        self.assertEqual(code, 0)
        self.assertEqual(receipt["status"], "new-pid-observed")
        self.assertEqual(receipt["pid"], 300)
        self.assertEqual(receipt["previous_pids"], [100])
        self.assertEqual(receipt["binary_inode"], INODE)
        self.assertEqual(receipt["binary_sha256"], SHA)
        self.assertEqual(receipt["product_acceptance"], "unpaid")
        self.assertEqual(receipt["digest_class"], "void")
        self.assertIsNone(receipt["digest"])
        self.assertFalse(receipt["launch_attempted"])
        self.assertNotIn("PASS", json.dumps(receipt))

    def test_the_pre_merge_pid_stays_stale_when_its_path_still_matches(self):
        receipt, code = respawn.decide(observation(
            candidates=[{"pid": 100, "exe": OLD, "inode": OLD_INODE}],
        ))
        self.assertEqual(code, 1)
        self.assertEqual(receipt["status"], "stale-pid")
        self.assertEqual(receipt["pid"], 100)

    def test_same_path_with_the_old_inode_is_not_the_binary_just_built(self):
        receipt, code = respawn.decide(observation(
            candidates=[{"pid": 300, "exe": BINARY, "inode": OLD_INODE}],
        ))
        self.assertEqual(code, 1)
        self.assertEqual(receipt["status"], "stale-pid")

    def test_pid_reuse_of_a_pre_kill_pid_is_not_a_new_pid(self):
        receipt, code = respawn.decide(observation(
            candidates=[{"pid": 100, "exe": BINARY, "inode": INODE}],
        ))
        self.assertEqual(code, 1)
        self.assertEqual(receipt["status"], "stale-pid")

    def test_a_deleted_mapping_of_the_old_binary_is_stale(self):
        receipt, code = respawn.decide(observation(
            candidates=[{"pid": 100, "exe": OLD + " (deleted)", "inode": OLD_INODE}],
        ))
        self.assertEqual(code, 1)
        self.assertEqual(receipt["status"], "stale-pid")

    def test_a_survivor_blocks_a_candidate_that_would_otherwise_look_new(self):
        receipt, code = respawn.decide(observation(alive_after_kill=[100]))
        self.assertEqual(code, 1)
        self.assertEqual(receipt["status"], "kill-incomplete")
        self.assertIsNone(receipt["pid"])
        self.assertEqual(receipt["alive_pids"], [100])

    def test_an_applications_zeus_is_not_a_kill_target(self):
        installed = "/Applications/Zeus.app/Contents/MacOS/Zeus"
        receipt, code = respawn.decide(observation(
            previous=[
                {"pid": 100, "exe": OLD, "inode": OLD_INODE},
                {"pid": 200, "exe": installed, "inode": "16777220:7"},
            ],
            phase="preflight",
        ))
        self.assertEqual(code, 2)
        self.assertEqual(receipt["status"], "blocked-other-zeus")
        self.assertEqual(receipt["kill_pids"], [])
        self.assertEqual(receipt["untouched_pids"], [200])
        self.assertEqual(receipt["action"], "stop")

    def test_preflight_plans_a_scratch_kill_and_is_not_an_observation(self):
        receipt, code = respawn.decide(observation(phase="preflight", candidates=[], build_status="not-built"))
        self.assertEqual(code, 10)
        self.assertEqual(receipt["status"], "kill-planned")
        self.assertEqual(receipt["action"], "kill")
        self.assertEqual(receipt["kill_pids"], [100])
        self.assertIsNone(receipt["pid"])
        self.assertNotEqual(code, 0)

    def test_a_soft_digest_voids_the_run_without_recording_the_value(self):
        token = "soft-digest-token-not-a-binary-hash"
        receipt, code = respawn.decide(observation(soft_digest=token))
        self.assertEqual(code, 2)
        self.assertEqual(receipt["status"], "soft-digest-void")
        self.assertIsNone(receipt["digest"])
        self.assertEqual(receipt["digest_class"], "void")
        self.assertIsNone(receipt["pid"])
        self.assertNotIn(token, json.dumps(receipt))

    def test_ci_refuses_and_does_not_observe_a_pid(self):
        receipt, code = respawn.decide(observation(ci=True))
        self.assertEqual(code, 78)
        self.assertEqual(receipt["status"], "refused")
        self.assertIsNone(receipt["pid"])
        self.assertIn("does not cancel", receipt["reason"])

    def test_a_pull_request_head_is_not_the_fetched_main_tip(self):
        receipt, code = respawn.decide(observation(head=OTHER))
        self.assertEqual(code, 2)
        self.assertEqual(receipt["status"], "tip-mismatch")
        self.assertIsNone(receipt["pid"])

    def test_a_dirty_scratch_tree_is_not_tip_exact(self):
        receipt, code = respawn.decide(observation(tree_clean=False))
        self.assertEqual(code, 2)
        self.assertEqual(receipt["status"], "dirty-tree")

    def test_linux_does_not_turn_a_fixture_into_an_executed_smoke(self):
        receipt, code = respawn.decide(observation(platform="Linux"))
        self.assertEqual(code, 2)
        self.assertEqual(receipt["status"], "not-executed")
        self.assertFalse(receipt["launch_attempted"])
        self.assertIsNone(receipt["pid"])

    def test_two_pids_mapping_the_new_binary_are_ambiguous(self):
        receipt, code = respawn.decide(observation(candidates=[
            {"pid": 300, "exe": BINARY, "inode": INODE},
            {"pid": 301, "exe": BINARY, "inode": INODE},
        ]))
        self.assertEqual(code, 1)
        self.assertEqual(receipt["status"], "ambiguous-pid")
        self.assertIsNone(receipt["pid"])

    def test_missing_binary_hash_cannot_borrow_a_new_pid(self):
        receipt, code = respawn.decide(observation(binary_sha256=None))
        self.assertEqual(code, 2)
        self.assertEqual(receipt["status"], "refused")
        self.assertIsNone(receipt["pid"])

    def test_lsof_text_keeps_scratch_inodes_and_drops_pid_one(self):
        text = "\n".join([
            "p100",
            "D0x1000004",
            "i50",
            "n" + OLD,
            "p200",
            "D0x1000004",
            "i7",
            "n/Applications/Zeus.app/Contents/MacOS/Zeus",
            "p9",
            "D0x1000004",
            "i3",
            "n/usr/bin/python3",
            "p1",
            "D0x1000004",
            "i1",
            "n/sbin/launchd",
        ])
        rows = respawn.parse_lsof(text)
        self.assertEqual(rows[0], {"pid": 100, "exe": OLD, "inode": "16777220:50"})
        self.assertEqual(rows[1]["pid"], 200)
        self.assertEqual([row["pid"] for row in rows], [100, 200, 9])

    def test_preflight_cli_plans_the_scratch_pid_only(self):
        with tempfile.TemporaryDirectory() as directory:
            listing = Path(directory) / "previous.lsof"
            listing.write_text("\n".join(["p100", "D0x1000004", "i50", "n" + OLD]) + "\n")
            result = subprocess.run(
                [sys.executable, "-I", str(ROOT / "qa/closed-loop/totos_respawn.py"), "preflight",
                 "--platform", "Darwin", "--tip", TIP, "--head", TIP, "--clean", "yes",
                 "--scratch", SCRATCH, "--respawn-root", ROOT_PATH, "--binary", BINARY,
                 "--previous-lsof", str(listing)],
                text=True, capture_output=True, check=False,
            )
        self.assertEqual(result.returncode, 10, result.stderr)
        receipt = json.loads(result.stdout)
        self.assertEqual(receipt["status"], "kill-planned")
        self.assertEqual(receipt["kill_pids"], [100])
        self.assertNotIn("PASS", result.stdout)

    def test_script_on_linux_does_not_launch_or_claim_an_observation(self):
        result = run_script()
        self.assertEqual(result.returncode, 2, result.stderr)
        receipt = json.loads(result.stdout)
        self.assertEqual(receipt["status"], "not-executed")
        self.assertFalse(receipt["launch_attempted"])
        self.assertNotIn("PASS", result.stdout + result.stderr)

    def test_script_refuses_ci_without_cancelling_anything(self):
        result = run_script("--decide", env={"CI": "1"}, stdin="{}\n")
        self.assertEqual(result.returncode, 78, result.stderr)
        receipt = json.loads(result.stdout)
        self.assertEqual(receipt["status"], "refused")
        self.assertIn("does not cancel", receipt["reason"])

    def test_script_soft_digest_flag_voids_before_decide(self):
        result = run_script("--soft-digest", "not-a-real-digest", "--decide", stdin=json.dumps(observation()))
        self.assertEqual(result.returncode, 2, result.stderr)
        receipt = json.loads(result.stdout)
        self.assertEqual(receipt["status"], "soft-digest-void")
        self.assertIsNone(receipt["digest"])
        self.assertNotIn("not-a-real-digest", result.stdout)

    def test_script_decide_reports_a_fixture_without_launching(self):
        fresh = run_script("--decide", stdin=json.dumps(observation()))
        self.assertEqual(fresh.returncode, 0, fresh.stderr)
        self.assertEqual(json.loads(fresh.stdout)["status"], "new-pid-observed")
        self.assertFalse(json.loads(fresh.stdout)["launch_attempted"])
        stale = run_script("--decide", stdin=json.dumps(observation(
            candidates=[{"pid": 100, "exe": OLD, "inode": OLD_INODE}],
        )))
        self.assertEqual(stale.returncode, 1, stale.stderr)
        self.assertEqual(json.loads(stale.stdout)["status"], "stale-pid")
        self.assertNotIn("PASS", fresh.stdout + stale.stdout)

    def test_helper_does_not_cancel_tip_exact_app_jobs(self):
        workflow = (ROOT / ".github/workflows/build.yml").read_text()
        self.assertIn("cancel-in-progress: false", workflow)
        app = workflow.split("  app:\n", 1)[1].split("\n  extension:", 1)[0]
        self.assertIn("ref: ${{ github.sha }}", app)
        script = SCRIPT.read_text()
        module = (ROOT / "qa/closed-loop/totos_respawn.py").read_text()
        for text in (script, module):
            self.assertNotIn("pgrep", text)
            self.assertNotIn("gh run cancel", text)
            self.assertNotIn("cancel-in-progress", text)
            self.assertNotIn("PASS", text)
        self.assertIn("origin/main", script)
        self.assertNotIn("open ", script)


if __name__ == "__main__":
    unittest.main()
