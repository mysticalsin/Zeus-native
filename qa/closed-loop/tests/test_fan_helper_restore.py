"""The privileged fan helper must match FanControlPolicy's restore contract.

Automatic restore has to clear both the mode byte and that fan's force bit.
A failed force-mask read must not write a zero mask. A proximity reading at or
above the Swift backstop turns set-rpm into that restore.
"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
HELPER = ROOT / "Sources/Zeus/TopBar/FanControlController.swift"
POLICY = ROOT / "Sources/ZeusCore/TopBar/FanControlPolicy.swift"


class FanHelperRestore(unittest.TestCase):
    def setUp(self):
        self.helper = HELPER.read_text(encoding="utf-8")
        self.policy = POLICY.read_text(encoding="utf-8")

    def test_policy_backstop_is_95_and_the_helper_uses_that_cutoff(self):
        self.assertRegex(self.policy, r"helperHeatBackstopC:\s*Double\s*=\s*95\b")
        self.assertIn("val >= 95.0", self.helper)
        self.assertIn('static const char *keys[] = {"TC0P", "TC0D", "TG0P"};', self.helper)

    def test_automatic_restore_attempts_mode_and_force_bit(self):
        self.assertIn("static int release_auto(", self.helper)
        release = self._function("release_auto")
        self.assertIn('smc_write_bytes(conn, mdKey, &zero, 1)', release)
        self.assertIn("smc_update_force_mask(conn, fan, 0)", release)
        main = self._function("main")
        self.assertIn("rc = release_auto(conn, fan, mdKey);", main)
        self.assertNotIn("if (smc_write_bytes(conn, mdKey, &zero, 1) != 0)", self.helper)

    def test_failed_force_mask_read_does_not_write_zeros(self):
        mask = self._function("smc_update_force_mask")
        self.assertLess(
            mask.find('smc_read_bytes(conn, "FS! "'),
            mask.find("return -1"),
        )
        self.assertLess(mask.find("return -1"), mask.find("smc_write_bytes"))

    def test_heat_turns_set_rpm_into_automatic_restore(self):
        main = self._function("main")
        self.assertIn("if (heat_at_or_above_backstop(conn))", main)
        heat_at = main.find("if (heat_at_or_above_backstop(conn))")
        release_at = main.find("rc = release_auto(conn, fan, mdKey);", heat_at)
        target_at = main.find("smc_write_rpm", heat_at)
        self.assertGreater(release_at, heat_at)
        self.assertGreater(target_at, release_at)

    def test_manual_engage_sets_mode_and_force_bit_before_the_target(self):
        engage = self._function("engage_manual")
        self.assertIn('smc_write_bytes(conn, mdKey, &one, 1)', engage)
        self.assertIn("smc_update_force_mask(conn, fan, 1)", engage)
        main = self._function("main")
        self.assertIn("engage_manual(conn, fan, mdKey) == 0", main)

    def test_a_successful_manual_target_leaves_a_watcher(self):
        main = self._function("main")
        self.assertIn("if (engaged) start_watchdog(app);", main)

    def _function(self, name):
        match = re.search(rf"static int {name}\(|int {name}\(", self.helper)
        self.assertIsNotNone(match, name)
        start = match.start()
        brace = self.helper.find("{", start)
        depth = 0
        for index in range(brace, len(self.helper)):
            char = self.helper[index]
            if char == "{":
                depth += 1
            elif char == "}":
                depth -= 1
                if depth == 0:
                    return self.helper[start:index + 1]
        self.fail(f"unclosed {name}")


if __name__ == "__main__":
    unittest.main()
