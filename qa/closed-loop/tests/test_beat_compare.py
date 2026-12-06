"""Beat-compare reports stay unmeasured until Tony supplies authorized recordings."""

import hashlib
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("beat_compare", ROOT / "qa/beat-compare/report.py")
report = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(report)


def _keys(value):
    found = []
    if isinstance(value, dict):
        for key, item in value.items():
            found.append(key)
            found.extend(_keys(item))
    elif isinstance(value, list):
        for item in value:
            found.extend(_keys(item))
    return found


def _assert_honest(test, body):
    test.assertEqual(body["f38"]["status"], "unmeasured")
    test.assertEqual(body["f38"]["evidence"], "unmeasured")
    test.assertIs(body["claimParity"], False)
    test.assertIs(body["exactClone"], False)
    test.assertIs(body["matched"], False)
    test.assertIs(body["tipExactPass"], False)
    test.assertEqual(body["tipExact"], "not-run")
    test.assertEqual(body["softDigests"], "void")
    test.assertEqual(body["pull754"], "untouched")
    test.assertEqual(body["pull953Harness"], "not-used")
    test.assertFalse(any("score" in key.lower() for key in _keys(body)))
    test.assertNotIn("PASS", report.dump(body))


def _manifest(directory, takes, **overrides):
    reference = directory / "reference.bin"
    zeus = directory / "zeus.bin"
    reference.write_bytes(b"reference-recording")
    zeus.write_bytes(b"zeus-recording")
    body = {
        "suppliedBy": "tony",
        "authorized": True,
        "recordingsAttested": True,
        "referenceRecording": str(reference),
        "zeusRecording": str(zeus),
        "takes": takes,
    }
    body.update(overrides)
    return body, reference, zeus


class BeatCompareReportTests(unittest.TestCase):
    def test_absent_manifest_stays_unmeasured(self):
        body = report.checkout_report()
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["preliminary"], True)
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["missingBeats"], 0)
        self.assertNotIn("referenceSha256", body)
        self.assertNotIn("zeusSha256", body)

    def test_committed_posture_matches_the_absent_report(self):
        self.assertTrue(report.check_posture())
        posted = json.loads(report.POSTURE_PATH.read_text(encoding="utf-8"))
        self.assertEqual(posted, report.checkout_report())
        self.assertEqual(posted["f38"]["status"], "unmeasured")
        self.assertEqual(posted["softDigests"], "void")

    def test_path_without_a_file_is_not_a_recording(self):
        missing = Path(tempfile.gettempdir()) / "zeus-beat-compare-missing-recording.bin"
        if missing.exists():
            missing.unlink()
        body = report.report_from_manifest({
            "suppliedBy": "tony",
            "authorized": True,
            "recordingsAttested": True,
            "referenceRecording": str(missing),
            "zeusRecording": str(missing),
            "takes": [{"index": 1, "reference": [{"beatID": "phrase", "onsetSeconds": 1.0}],
                       "zeus": [{"beatID": "phrase", "onsetSeconds": 1.25}]}],
        })
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["deltas"], [])
        self.assertIs(body["recordingsSupplied"], False)
        self.assertNotIn("referenceSha256", body)

    def test_empty_file_is_not_a_recording(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            empty = root / "empty.bin"
            other = root / "other.bin"
            empty.write_bytes(b"")
            other.write_bytes(b"zeus")
            body = report.report_from_manifest({
                "suppliedBy": "tony",
                "authorized": True,
                "recordingsAttested": True,
                "referenceRecording": str(empty),
                "zeusRecording": str(other),
                "takes": [],
            })
        _assert_honest(self, body)
        self.assertEqual(body["uncertainty"], "An empty file is not a recording.")
        self.assertEqual(body["deltas"], [])

    def test_a_file_inside_the_checkout_is_not_scored(self):
        body = report.report_from_manifest({
            "suppliedBy": "tony",
            "authorized": True,
            "recordingsAttested": True,
            "referenceRecording": str(report.POSTURE_PATH),
            "zeusRecording": str(ROOT / "qa/beat-compare/report.py"),
            "takes": [{"index": 1, "reference": [{"beatID": "phrase", "onsetSeconds": 1}],
                       "zeus": [{"beatID": "phrase", "onsetSeconds": 1}]}],
        })
        _assert_honest(self, body)
        self.assertEqual(body["uncertainty"], "A file inside this checkout is not an authorized recording.")
        self.assertNotIn("referenceSha256", body)
        self.assertEqual(body["deltas"], [])

    def test_unauthorized_manifest_is_not_read(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            secret = root / "reference.bin"
            secret.write_bytes(b"do-not-hash-this-recording")
            digest = hashlib.sha256(secret.read_bytes()).hexdigest()
            body = report.report_from_manifest({
                "suppliedBy": "agent",
                "authorized": True,
                "recordingsAttested": True,
                "referenceRecording": str(secret),
                "zeusRecording": str(secret),
                "tipExact": "PASS",
                "matchedScore": 1,
                "softDigests": "published",
                "takes": [{"index": 1, "reference": [{"beatID": "phrase", "onsetSeconds": 1.0}],
                           "zeus": [{"beatID": "phrase", "onsetSeconds": 1.0}]}],
            })
        _assert_honest(self, body)
        rendered = report.dump(body)
        self.assertNotIn(digest, rendered)
        self.assertNotIn("published", rendered)
        self.assertNotIn("matchedScore", rendered)
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])

    def test_attested_takes_without_a_paired_beat_stay_unmeasured(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [
                {"index": index, "reference": [], "zeus": []} for index in range(1, 11)
            ])
            body = report.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["recordingsSupplied"], True)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["missingBeats"], 10)
        self.assertIn("referenceSha256", body)
        self.assertIn("zeusSha256", body)

    def test_paired_beats_report_the_onset_delta_without_a_matched_score(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, reference, zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [
                    {"beatID": "landing", "onsetSeconds": 2.0},
                    {"beatID": "phrase", "onsetSeconds": 1.0},
                ],
                "zeus": [
                    {"beatID": "phrase", "onsetSeconds": 1.25},
                    {"beatID": "landing", "onsetSeconds": 2.5},
                    {"beatID": "extra", "onsetSeconds": 3.0},
                ],
            }])
            reference_bytes = reference.stat().st_size
            zeus_bytes = zeus.stat().st_size
            reference_path = str(reference)
            body = report.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["preliminary"], True)
        self.assertEqual([row["beatID"] for row in body["deltas"]], ["landing", "phrase", "extra"])
        self.assertEqual(body["deltas"][1]["deltaSeconds"], 0.25)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.5)
        self.assertIsNone(body["deltas"][2]["deltaSeconds"])
        self.assertEqual(body["missingBeats"], 1)
        self.assertEqual(body["referenceBytes"], reference_bytes)
        self.assertEqual(body["zeusBytes"], zeus_bytes)
        self.assertNotIn(reference_path, report.dump(body))

    def test_a_duplicate_beat_id_is_not_a_measurement(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [
                    {"beatID": "phrase", "onsetSeconds": 1.0},
                    {"beatID": "phrase", "onsetSeconds": 9.0},
                ],
                "zeus": [{"beatID": "phrase", "onsetSeconds": 1.25}],
            }])
            body = report.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["deltas"], [])
        self.assertGreaterEqual(body["missingBeats"], 1)

    def test_a_missing_onset_is_not_filled_with_zero(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "phrase", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "phrase", "onsetSeconds": True}],
            }])
            body = report.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["deltas"], [])
        self.assertNotIn(0, body["deltas"])
        self.assertEqual(body["studyVerdict"], "unmeasured")

    def test_ten_complete_takes_stay_unmeasured_and_do_not_pass_tip_exact(self):
        takes = [{
            "index": index,
            "reference": [{"beatID": "phrase", "onsetSeconds": 1.0}],
            "zeus": [{"beatID": "phrase", "onsetSeconds": 1.25}],
        } for index in range(1, 11)]
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), takes, tipExact="PASS", matchedScore=100,
                                                    softDigests="published", f38={"status": "matched"})
            body = report.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["preliminary"], False)
        self.assertEqual(len(body["deltas"]), 10)
        self.assertTrue(all(row["deltaSeconds"] == 0.25 for row in body["deltas"]))
        rendered = report.dump(body)
        self.assertNotIn("published", rendered)
        self.assertNotIn("matchedScore", rendered)
        self.assertNotIn("PASS", rendered)

    def test_a_symlink_is_not_a_recording(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "real.bin"
            link = root / "link.bin"
            target.write_bytes(b"recording")
            link.symlink_to(target)
            other = root / "zeus.bin"
            other.write_bytes(b"zeus")
            body = report.report_from_manifest({
                "suppliedBy": "tony",
                "authorized": True,
                "recordingsAttested": True,
                "referenceRecording": str(link),
                "zeusRecording": str(other),
                "takes": [],
            })
        _assert_honest(self, body)
        self.assertEqual(body["uncertainty"], "A symlink is not a recording.")
        self.assertNotIn("referenceSha256", body)

    def test_malformed_manifest_does_not_write_a_report(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest.json"
            output = root / "report.json"
            manifest.write_text('{"suppliedBy": "tony", "suppliedBy": "tony"}', encoding="utf-8")
            completed = subprocess.run(
                [sys.executable, str(ROOT / "qa/beat-compare/report.py"),
                 "--manifest", str(manifest), "--output", str(output)],
                check=False, capture_output=True, text=True,
            )
            self.assertEqual(completed.returncode, 2)
            self.assertFalse(output.exists())
            self.assertIn("duplicate JSON key", completed.stderr)

    def test_check_posture_command(self):
        completed = subprocess.run(
            [sys.executable, str(ROOT / "qa/beat-compare/report.py"), "--check-posture"],
            check=False, capture_output=True, text=True,
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertEqual(completed.stdout, "")


if __name__ == "__main__":
    unittest.main()
