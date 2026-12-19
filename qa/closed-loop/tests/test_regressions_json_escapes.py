"""qa/regressions.json keeps the \\u escapes both merge parents wrote.

A merge that rewrites the file with json.dumps(..., ensure_ascii=False) turns them into raw characters and
makes a noisy diff for every later reader of those two entries.
"""
import unittest
from pathlib import Path

REGRESSIONS = Path(__file__).resolve().parents[2] / "regressions.json"


class RegressionsJsonEscapes(unittest.TestCase):
    def setUp(self):
        self.text = REGRESSIONS.read_text(encoding="utf-8")

    def test_the_two_escaped_sequences_are_kept(self):
        self.assertIn("another conversation\\u2019s private history", self.text)
        self.assertIn("at or above 95\\u00b0C still accepted", self.text)

    def test_no_raw_non_ascii_character_replaced_an_escape(self):
        raw = sorted({c for c in self.text if ord(c) > 127})
        self.assertEqual(raw, [], "regressions.json holds raw non-ASCII characters: %r" % raw)


if __name__ == "__main__":
    unittest.main()
