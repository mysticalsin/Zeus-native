import importlib.util
import unittest
from pathlib import Path


SPEC = importlib.util.spec_from_file_location(
    "zeus_ci_green", Path(__file__).resolve().parents[1] / "ci_green.py")
ci_green = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ci_green)


class CiGreenHelpers(unittest.TestCase):
    def test_tip_exact_full_digests_do_not_invent_pass(self):
        tested = "a" * 40
        head = "b" * 40
        digest = "c" * 64
        self.assertTrue(ci_green.full_digest(digest))
        self.assertTrue(ci_green.checkout_matches(tested, tested))
        self.assertTrue(ci_green.tip_exact(tested, head, tested, head, tested))
        verdict = ci_green.receipt_block(
            tested, head, tested, head,
            {"build": "success", "test": "success"},
            {"build.log": digest, "test.log": "d" * 64},
            actual_sha=tested,
        )
        self.assertIsNone(verdict)
        self.assertNotEqual(verdict, "PASS")
        self.assertNotEqual(verdict, "passed")
        self.assertIsNone(ci_green.void_digest("test.log", digest))

    def test_a_short_digest_on_a_tip_exact_receipt_is_void(self):
        tested = "a" * 40
        head = "b" * 40
        digest = "c" * 64
        checks = {"test": "success"}
        self.assertEqual(
            ci_green.receipt_block(tested, head, tested, head, checks, {"test.log": digest[:16]}),
            "soft digest is void: test.log",
        )
        self.assertEqual(ci_green.void_digest("test.log", digest[:16]), "soft digest is void: test.log")
        self.assertFalse(ci_green.full_digest(digest[:16]))
        self.assertFalse(ci_green.full_digest(digest.upper()))
        self.assertFalse(ci_green.full_digest(None))
        self.assertFalse(ci_green.full_digest(digest + "0"))
        self.assertEqual(ci_green.void_digest("test.log", digest.upper()), "soft digest is void: test.log")

    def test_a_different_tip_or_a_failed_check_is_not_a_pass(self):
        tested = "a" * 40
        head = "b" * 40
        other = "e" * 40
        digest = "c" * 64
        checks = {"test": "success"}
        files = {"test.log": digest}
        for verdict in (
            ci_green.receipt_block(other, head, tested, head, checks, files),
            ci_green.receipt_block(tested, other, tested, head, checks, files),
            ci_green.receipt_block(tested, head, tested, head, checks, files, actual_sha=other),
            ci_green.receipt_block(tested, head, tested, head, {"test": "failure"}, files),
            ci_green.receipt_block(tested, head, tested, head, {}, files),
            ci_green.receipt_block(tested, head, tested, head, checks, {}),
            ci_green.receipt_block("a" * 16, head, "a" * 16, head, checks, files),
        ):
            self.assertIsInstance(verdict, str)
            self.assertNotIn(verdict, ("PASS", "passed", "pass", True, None))
            self.assertNotIn("PASS", verdict)
        self.assertFalse(ci_green.checkout_matches(other, tested))
        self.assertFalse(ci_green.checkout_matches(tested[:16], tested[:16]))
        self.assertFalse(ci_green.tip_exact(tested, head, tested[:16], head))
        self.assertEqual(
            ci_green.receipt_block(other, head, tested, head, checks, {"test.log": digest[:16]}),
            "receipt is not tip-exact",
        )


if __name__ == "__main__":
    unittest.main()
