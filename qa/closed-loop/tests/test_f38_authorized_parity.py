"""F38 capture stays refused and beat-compare stays unmeasured without recordings."""

import hashlib
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location(
    "f38_authorized_parity", ROOT / "qa/f38/authorized_parity.py")
parity = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(parity)


def _manifest(beat_ids=("beat",)):
    return {
        "authorizedBy": "Tony",
        "comparisonGranted": True,
        "systemAudioConsent": True,
        "beatIDs": list(beat_ids),
    }


def _onset(beat_id, zeus_seconds, reference_seconds):
    return {
        "id": beat_id,
        "zeusSeconds": zeus_seconds,
        "referenceSeconds": reference_seconds,
    }


class AuthorizedParityTests(unittest.TestCase):
    def test_checkout_without_a_recording_stays_unmeasured(self):
        posture = json.loads((ROOT / "qa/f38/f38-posture.json").read_text(encoding="utf-8"))
        fresh = parity.checkout_posture(ROOT)
        self.assertEqual(posture, fresh)
        self.assertEqual(posture["f38Status"], "unmeasured")
        self.assertFalse(posture["measuredPass"])
        self.assertFalse(posture["matched"])
        self.assertNotIn("matchScore", posture)
        self.assertFalse(posture["claimParity"])
        self.assertFalse(posture["exactClone"])
        self.assertEqual(posture["tipExact"], "not-run")
        self.assertFalse(posture["deviceProven"])
        self.assertEqual(posture["deviceConditions"], "not-a-device")
        self.assertFalse(posture["devicePercentile"])
        self.assertFalse(posture["capturePerformed"])
        self.assertEqual(set(posture["channels"].values()), {"not-authorized"})
        self.assertEqual(posture["softDigest"], "void")
        self.assertEqual(posture["evidencePass"], 3)
        self.assertEqual(posture["studyVerdict"], "unmeasured")
        self.assertEqual(posture["deltaSeconds"], [])
        self.assertIsNone(posture["zeusSha256"])
        self.assertIsNone(posture["referenceSha256"])
        self.assertTrue(posture["preliminary"])
        matrix = json.loads((ROOT / "qa/assistant-guidance-matrix.json").read_text(encoding="utf-8"))
        self.assertEqual(matrix["held"], [
            "Soft Digests were not added.",
            "Cap3 was not restored.",
            "Invent remasure was not performed.",
            "Metis was not changed.",
            "Menu-bar toolkit item 754 was not implemented.",
            "REG-944 and REG-946 were not modified.",
        ])
        row = next(item for item in matrix["rows"] if item["id"] == "F38")
        self.assertEqual(row["status"], "unmeasured")
        self.assertEqual(row["evidence"], "unmeasured")
        registry = json.loads((ROOT / "qa/regressions.json").read_text(encoding="utf-8"))
        guards = {item["id"]: item["guard"]["function"] for item in registry["regressions"]}
        self.assertEqual(guards["REG-944"], "theRouteLineNamesTheUltronEffectOnlyWhenItIsOn")
        self.assertEqual(guards["REG-946"], "safeLinksTeamsMeetupJoinIsUnwrapped")
        source = (ROOT / "qa/f38/authorized_parity.py").read_text(encoding="utf-8")
        for banned in ("AVCapture", "CGDisplayStream", "subprocess", "os.system", "import os"):
            self.assertNotIn(banned, source)
        self.assertEqual(source.count("screencapture"), 1)
        self.assertIn('"screencapture"', source)

    def test_a_capture_request_does_not_read_the_named_files(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            request = {
                "captureRequested": True,
                "screenConsent": True,
                "microphoneConsent": True,
                "manifest": {**_manifest(), "systemAudioConsent": True},
                "zeusPath": str(zeus),
                "referencePath": str(reference),
                "onsets": [_onset("beat", 1.0, 1.25)],
            }
            with patch.object(parity, "_hash_file", side_effect=AssertionError("read")):
                result = parity.report(request, repo_root=ROOT)
        self.assertEqual(result["reasons"], ["capture-refused"])
        self.assertFalse(result["capturePerformed"])
        self.assertEqual(set(result["channels"].values()), {"not-authorized"})
        self.assertEqual(result["f38Status"], "unmeasured")
        self.assertFalse(result["measuredPass"])
        self.assertEqual(result["deltaSeconds"], [])
        self.assertIsNone(result["zeusSha256"])

    def test_consent_without_files_is_not_a_recording(self):
        result = parity.report({
            "screenConsent": True,
            "microphoneConsent": True,
            "manifest": _manifest(),
        }, repo_root=ROOT)
        self.assertEqual(result["reasons"], ["no-recording"])
        self.assertFalse(result["capturePerformed"])
        self.assertEqual(result["f38Status"], "unmeasured")
        self.assertFalse(result["measuredPass"])
        self.assertEqual(set(result["channels"].values()), {"not-authorized"})

    def test_a_digest_without_bytes_is_void(self):
        digest = "ab" * 32
        result = parity.report({
            "manifest": {**_manifest(), "zeusSha256": digest, "referenceSha256": digest},
        }, repo_root=ROOT)
        self.assertEqual(result["reasons"], ["soft-digest-void"])
        self.assertEqual(result["softDigest"], "void")
        self.assertIsNone(result["zeusSha256"])
        self.assertIsNone(result["referenceSha256"])
        self.assertEqual(result["deltaSeconds"], [])
        self.assertEqual(result["f38Status"], "unmeasured")
        self.assertFalse(result["measuredPass"])
        self.assertEqual(result["studyVerdict"], "unmeasured")

    def test_a_digest_that_disagrees_with_the_bytes_is_not_scored(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            result = parity.report({
                "manifest": _manifest(),
                "zeusPath": str(zeus),
                "referencePath": str(reference),
                "zeusSha256": "ab" * 32,
                "referenceSha256": hashlib.sha256(b"reference-bytes").hexdigest(),
                "onsets": [_onset("beat", 1.0, 1.25)],
            }, repo_root=ROOT)
        self.assertIn("digest-mismatch", result["reasons"])
        self.assertEqual(result["deltaSeconds"], [])
        self.assertEqual(result["studyVerdict"], "unmeasured")
        self.assertEqual(result["zeusSha256"], hashlib.sha256(b"zeus-bytes").hexdigest())
        self.assertNotEqual(result["zeusSha256"], "ab" * 32)
        self.assertEqual(result["f38Status"], "unmeasured")
        self.assertFalse(result["measuredPass"])

    def test_a_symlink_an_empty_file_a_checkout_file_and_a_relative_path_stay_unscored(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            zeus, reference = _write_pair(root, b"zeus-bytes", b"reference-bytes")
            empty = root / "empty.bin"
            empty.write_bytes(b"")
            link = root / "linked.bin"
            link.symlink_to(reference)
            cases = [
                {"zeusPath": str(link), "referencePath": str(zeus), "reason": "symlink"},
                {"zeusPath": str(empty), "referencePath": str(reference), "reason": "empty-file"},
                {
                    "zeusPath": str(ROOT / "qa/assistant-guidance-matrix.json"),
                    "referencePath": str(reference),
                    "reason": "inside-checkout",
                },
                {"zeusPath": "recordings/zeus.bin", "referencePath": str(reference), "reason": "path-not-absolute"},
            ]
            for case in cases:
                with self.subTest(reason=case["reason"]):
                    with patch.object(parity, "_hash_file", side_effect=AssertionError("read")):
                        result = parity.report({
                            "manifest": _manifest(),
                            "zeusPath": case["zeusPath"],
                            "referencePath": case["referencePath"],
                            "onsets": [_onset("beat", 1.0, 1.0)],
                        }, repo_root=ROOT)
                    self.assertIn(case["reason"], result["reasons"])
                    self.assertEqual(result["deltaSeconds"], [])
                    self.assertEqual(result["f38Status"], "unmeasured")
                    self.assertFalse(result["measuredPass"])

    def test_a_missing_person_grant_or_system_audio_consent_does_not_read(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            variants = [
                ({"authorizedBy": "  "}, "person-not-named"),
                ({"comparisonGranted": False}, "comparison-not-granted"),
                ({"systemAudioConsent": False}, "system-audio-consent-withheld"),
            ]
            for override, reason in variants:
                manifest = _manifest()
                manifest.update(override)
                with self.subTest(reason=reason):
                    with patch.object(parity, "_hash_file", side_effect=AssertionError("read")):
                        result = parity.report({
                            "manifest": manifest,
                            "zeusPath": str(zeus),
                            "referencePath": str(reference),
                            "onsets": [_onset("beat", 1.0, 1.0)],
                        }, repo_root=ROOT)
                    self.assertEqual(result["reasons"], [reason])
                    self.assertFalse(result["capturePerformed"])
                    self.assertEqual(set(result["channels"].values()), {"not-authorized"})
                    self.assertEqual(result["deltaSeconds"], [])

    def test_an_unknown_beat_is_not_a_delta_and_a_duplicate_does_not_add_another(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            result = parity.report({
                "manifest": _manifest(),
                "zeusPath": str(zeus),
                "referencePath": str(reference),
                "onsets": [
                    _onset("beat", 1.0, 1.25),
                    _onset("beat", 9.0, 1.0),
                    _onset("other", 2.0, 2.0),
                ],
            }, repo_root=ROOT)
        self.assertEqual(result["deltaSeconds"], [-0.25])
        self.assertEqual(result["rejectedBeatIDs"], ["beat", "other"])
        self.assertIn("duplicate-beat", result["reasons"])
        self.assertEqual(result["studyVerdict"], "measured")
        self.assertEqual(result["f38Status"], "unmeasured")
        self.assertFalse(result["measuredPass"])
        self.assertFalse(result["matched"])

    def test_uncertainty_is_stored_and_not_subtracted(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            result = parity.report({
                "manifest": _manifest(),
                "zeusPath": str(zeus),
                "referencePath": str(reference),
                "uncertaintySeconds": 0.5,
                "onsets": [_onset("beat", 1.5, 1.25)],
            }, repo_root=ROOT)
        self.assertEqual(result["deltaSeconds"], [0.25])
        self.assertEqual(result["uncertaintySeconds"], 0.5)
        self.assertEqual(result["studyVerdict"], "measured")
        self.assertEqual(result["f38Status"], "unmeasured")
        self.assertFalse(result["measuredPass"])
        self.assertTrue(result["preliminary"])
        self.assertFalse(result["capturePerformed"])
        self.assertEqual(result["softDigest"], "void")
        self.assertEqual(result["zeusSha256"], hashlib.sha256(b"zeus-bytes").hexdigest())
        self.assertEqual(result["referenceSha256"], hashlib.sha256(b"reference-bytes").hexdigest())

    def test_distribution_uses_nearest_rank_and_is_not_a_device_percentile(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            result = parity.report({
                "manifest": _manifest(("a", "b", "c")),
                "zeusPath": str(zeus),
                "referencePath": str(reference),
                "onsets": [
                    _onset("a", 1.0, 1.0),
                    _onset("b", 1.5, 1.25),
                    _onset("c", 2.0, 1.5),
                ],
            }, repo_root=ROOT)
        self.assertEqual(result["deltaSeconds"], [0.0, 0.25, 0.5])
        self.assertEqual(result["distribution"], {
            "sampleCount": 3,
            "p50": 0.25,
            "p95": 0.5,
            "widest": 0.5,
        })
        self.assertFalse(result["devicePercentile"])
        self.assertFalse(result["deviceProven"])
        self.assertEqual(result["f38Status"], "unmeasured")

    def test_a_prior_report_that_disagrees_does_not_replace_the_deltas(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            result = parity.report({
                "manifest": _manifest(),
                "zeusPath": str(zeus),
                "referencePath": str(reference),
                "onsets": [_onset("beat", 1.5, 1.25)],
                "priorReport": {
                    "deltaSeconds": [9.0],
                    "measuredPass": True,
                    "f38Status": "pass",
                    "matched": True,
                },
            }, repo_root=ROOT)
        self.assertEqual(result["deltaSeconds"], [0.25])
        self.assertIn("prior-report-ignored", result["reasons"])
        self.assertFalse(result["measuredPass"])
        self.assertFalse(result["matched"])
        self.assertEqual(result["f38Status"], "unmeasured")
        self.assertEqual(result["studyVerdict"], "measured")

    def test_a_verdict_field_cannot_measure_a_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            request = {
                "measuredPass": True,
                "status": "pass",
                "matched": True,
                "claimParity": True,
                "manifest": _manifest(),
                "zeusPath": str(zeus),
                "referencePath": str(reference),
                "onsets": [_onset("beat", 1.0, 1.0)],
            }
            with patch.object(parity, "_hash_file", side_effect=AssertionError("read")):
                result = parity.report(request, repo_root=ROOT)
        self.assertEqual(result["reasons"], ["verdict-field-refused"])
        self.assertEqual(result["deltaSeconds"], [])
        self.assertEqual(result["studyVerdict"], "unmeasured")
        self.assertEqual(result["f38Status"], "unmeasured")
        self.assertFalse(result["measuredPass"])
        self.assertFalse(result["matched"])
        self.assertFalse(result["claimParity"])
        self.assertNotIn("matchScore", result)

    def test_the_same_file_cannot_be_both_recordings(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, _reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            with patch.object(parity, "_hash_file", side_effect=AssertionError("read")):
                result = parity.report({
                    "manifest": _manifest(),
                    "zeusPath": str(zeus),
                    "referencePath": str(zeus),
                    "onsets": [_onset("beat", 1.0, 1.0)],
                }, repo_root=ROOT)
        self.assertIn("recordings-not-distinct", result["reasons"])
        self.assertEqual(result["deltaSeconds"], [])
        self.assertEqual(result["f38Status"], "unmeasured")

    def test_ten_complete_takes_clear_only_the_preliminary_flag(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            takes = []
            for index in range(10):
                zeus, reference = _write_pair(root, f"z{index}".encode(), f"r{index}".encode(), name=str(index))
                takes.append({
                    "zeusPath": str(zeus),
                    "referencePath": str(reference),
                    "onsets": [_onset("beat", 1.0, 1.0)],
                })
            ten = parity.report({"manifest": _manifest(), "takes": takes}, repo_root=ROOT)
            nine = parity.report({"manifest": _manifest(), "takes": takes[:9]}, repo_root=ROOT)
        self.assertEqual(ten["completeTakes"], 10)
        self.assertFalse(ten["preliminary"])
        self.assertEqual(ten["f38Status"], "unmeasured")
        self.assertFalse(ten["measuredPass"])
        self.assertFalse(ten["matched"])
        self.assertFalse(ten["claimParity"])
        self.assertEqual(ten["studyVerdict"], "measured")
        self.assertEqual(ten["tipExact"], "not-run")
        self.assertTrue(nine["preliminary"])
        self.assertEqual(nine["f38Status"], "unmeasured")
        self.assertFalse(nine["measuredPass"])

    def test_a_negative_uncertainty_is_refused_and_does_not_score(self):
        with tempfile.TemporaryDirectory() as directory:
            zeus, reference = _write_pair(Path(directory), b"zeus-bytes", b"reference-bytes")
            with patch.object(parity, "_hash_file", side_effect=AssertionError("read")):
                result = parity.report({
                    "manifest": _manifest(),
                    "zeusPath": str(zeus),
                    "referencePath": str(reference),
                    "uncertaintySeconds": -0.01,
                    "onsets": [_onset("beat", 1.0, 1.0)],
                }, repo_root=ROOT)
        self.assertEqual(result["reasons"], ["uncertainty-refused"])
        self.assertIsNone(result["uncertaintySeconds"])
        self.assertEqual(result["deltaSeconds"], [])
        self.assertEqual(result["studyVerdict"], "unmeasured")


def _write_pair(directory, zeus_bytes, reference_bytes, name="take"):
    zeus = directory / f"{name}-zeus.bin"
    reference = directory / f"{name}-reference.bin"
    zeus.write_bytes(zeus_bytes)
    reference.write_bytes(reference_bytes)
    return zeus, reference


if __name__ == "__main__":
    unittest.main()
