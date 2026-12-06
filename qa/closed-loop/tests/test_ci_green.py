import importlib.util
import unittest
from pathlib import Path


SPEC = importlib.util.spec_from_file_location(
    "zeus_ci_green", Path(__file__).resolve().parents[1] / "ci_green.py")
ci_green = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ci_green)


class CiGreenHelpers(unittest.TestCase):
    def test_tip_exact_full_digests_are_green(self):
        tested = "a" * 40
        head = "b" * 40
        digest = "c" * 64
        self.assertTrue(ci_green.full_digest(digest))
        self.assertTrue(ci_green.checkout_matches(tested, tested))
        self.assertTrue(ci_green.tip_exact(tested, head, tested, head, tested))
        self.assertIsNone(ci_green.job_green(
            tested, head, tested, head,
            {"build": "success", "test": "success"},
            {"build.log": digest, "test.log": "d" * 64},
            actual_sha=tested,
        ))

    def test_soft_digest_and_a_different_tip_are_void(self):
        tested = "a" * 40
        head = "b" * 40
        other = "e" * 40
        digest = "c" * 64
        checks = {"test": "success"}
        files = {"test.log": digest}
        self.assertEqual(
            ci_green.job_green(other, head, tested, head, checks, files),
            "receipt is not tip-exact",
        )
        self.assertEqual(
            ci_green.job_green(tested, other, tested, head, checks, files),
            "receipt is not tip-exact",
        )
        self.assertEqual(
            ci_green.job_green(tested, head, tested, head, checks, files, actual_sha=other),
            "receipt is not tip-exact",
        )
        self.assertFalse(ci_green.checkout_matches(other, tested))
        self.assertEqual(
            ci_green.job_green(tested, head, tested, head, {"test": "failure"}, files),
            "job checks are not green",
        )
        self.assertEqual(
            ci_green.job_green(tested, head, tested, head, {}, files),
            "job checks are not green",
        )
        self.assertEqual(
            ci_green.job_green(tested, head, tested, head, checks, {"test.log": digest[:16]}),
            "soft digest is void: test.log",
        )
        self.assertFalse(ci_green.full_digest(digest[:16]))
        self.assertFalse(ci_green.full_digest(digest.upper()))
        self.assertFalse(ci_green.full_digest(None))
        self.assertEqual(
            ci_green.job_green(tested, head, tested, head, checks, {}),
            "artifact digests are missing",
        )


if __name__ == "__main__":
    unittest.main()
