"""Parity-capture evidence stays unmeasured until Tony supplies recordings."""

import hashlib
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("parity_capture", ROOT / "qa/parity-capture/evidence.py")
evidence = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(evidence)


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
    test.assertEqual(body["beatCompare"]["f38"]["status"], "unmeasured")
    test.assertEqual(body["beatCompare"]["f38"]["evidence"], "unmeasured")
    test.assertIs(body["capturePerformed"], False)
    test.assertIs(body["consentIsNotARecording"], True)
    test.assertEqual(
        body["captureRefused"],
        "This tool does not capture the screen, the microphone, or system audio.",
    )
    test.assertIs(body["claimParity"], False)
    test.assertIs(body["exactClone"], False)
    test.assertIs(body["matched"], False)
    test.assertIs(body["tipExactPass"], False)
    test.assertEqual(body["tipExact"], "not-run")
    test.assertEqual(body["softDigests"], "void")
    test.assertEqual(body["pull754"], "untouched")
    test.assertEqual(body["pull953Harness"], "not-used")
    test.assertEqual(body["beatCompareModule"], "qa/beat-compare/report.py")
    test.assertEqual(body["studyVerdict"], body["beatCompare"]["studyVerdict"])
    test.assertEqual(body["deltas"], body["beatCompare"]["deltas"])
    test.assertEqual(body["preliminary"], body["beatCompare"]["preliminary"])
    test.assertFalse(any("score" in key.lower() for key in _keys(body)))
    rendered = evidence.dump(body)
    test.assertNotIn("PASS", rendered)
    test.assertNotIn("published", rendered)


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


class ParityCaptureEvidenceTests(unittest.TestCase):
    def test_absent_request_stays_unmeasured(self):
        body = evidence.checkout_evidence()
        _assert_honest(self, body)
        self.assertIs(body["captureRequested"], False)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["preliminary"], True)
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["rejectedBeatIDs"], [])
        self.assertEqual(body["channels"]["screen"], "not-authorized")
        self.assertEqual(body["channels"]["microphone"], "not-authorized")
        self.assertEqual(body["channels"]["systemAudio"], "not-authorized")
        self.assertNotIn("referenceSha256", body)
        self.assertEqual(body["beatCompare"]["studyVerdict"], "unmeasured")

    def test_committed_posture_matches_the_absent_evidence(self):
        self.assertTrue(evidence.check_posture())
        posted = json.loads(evidence.POSTURE_PATH.read_text(encoding="utf-8"))
        self.assertEqual(posted, evidence.checkout_evidence())
        self.assertEqual(posted["f38"]["status"], "unmeasured")
        self.assertEqual(posted["softDigests"], "void")
        self.assertEqual(posted["pull754"], "untouched")
        self.assertIs(posted["capturePerformed"], False)

    def test_consent_without_files_is_not_a_recording(self):
        body = evidence.evidence_from_request({
            "suppliedBy": "tony",
            "authorized": True,
            "recordingsAttested": True,
            "screenConsent": True,
            "microphoneConsent": False,
            "takes": [],
        })
        _assert_honest(self, body)
        self.assertIs(body["captureRequested"], False)
        self.assertEqual(body["channels"]["screen"], "authorized-not-captured")
        self.assertEqual(body["channels"]["microphone"], "not-authorized")
        self.assertEqual(body["channels"]["systemAudio"], "not-authorized")
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])
        self.assertNotIn("referenceSha256", body)

    def test_a_capture_request_does_not_read_a_file(self):
        sentinel = Path(tempfile.gettempdir()) / "zeus-parity-capture-must-not-run"
        signals = [
            {"beginCapture": True},
            {"capturePerformed": True},
            {"captureCommand": "placeholder"},
            {"deviceID": "microphone"},
            {"displayID": 1},
        ]
        for signal in signals:
            if sentinel.exists():
                sentinel.unlink()
            with tempfile.TemporaryDirectory() as directory:
                request, reference, _zeus = _manifest(Path(directory), [{
                    "index": 1,
                    "reference": [{"beatID": "landing", "onsetSeconds": 1.0}],
                    "zeus": [{"beatID": "landing", "onsetSeconds": 1.25}],
                }], screenConsent=True, **signal)
                if "captureCommand" in signal:
                    request["captureCommand"] = (
                        f"{sys.executable} -c \"open({str(sentinel)!r}, 'w').write('ran')\""
                    )
                digest = hashlib.sha256(reference.read_bytes()).hexdigest()
                body = evidence.evidence_from_request(request)
            _assert_honest(self, body)
            self.assertIs(body["captureRequested"], True, signal)
            self.assertIs(body["recordingsSupplied"], False, signal)
            self.assertEqual(body["deltas"], [], signal)
            self.assertEqual(body["studyVerdict"], "unmeasured", signal)
            self.assertNotIn(digest, evidence.dump(body), signal)
            self.assertEqual(body["channels"]["screen"], "authorized-not-captured", signal)
            self.assertFalse(sentinel.exists(), signal)

    def test_named_beats_report_the_onset_delta_without_a_parity_result(self):
        with tempfile.TemporaryDirectory() as directory:
            request, reference, zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [
                    {"beatID": "landing", "onsetSeconds": 2.0},
                    {"beatID": "audible-phrase-onset", "onsetSeconds": 1.0},
                    {"beatID": "phrase", "onsetSeconds": 9.0},
                ],
                "zeus": [
                    {"beatID": "audible-phrase-onset", "onsetSeconds": 1.25},
                    {"beatID": "landing", "onsetSeconds": 2.5},
                    {"beatID": "phrase", "onsetSeconds": 9.5},
                ],
            }], tipExact="PASS", matchedScore=1, softDigests="published", claimParity=True)
            reference_path = str(reference)
            reference_bytes = reference.stat().st_size
            zeus_bytes = zeus.stat().st_size
            body = evidence.evidence_from_request(request)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["preliminary"], True)
        self.assertIs(body["capturePerformed"], False)
        self.assertEqual(body["rejectedBeatIDs"], ["phrase"])
        self.assertEqual([row["beatID"] for row in body["deltas"]], ["landing", "audible-phrase-onset"])
        self.assertEqual(body["deltas"][1]["deltaSeconds"], 0.25)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.5)
        self.assertEqual(body["referenceBytes"], reference_bytes)
        self.assertEqual(body["zeusBytes"], zeus_bytes)
        self.assertIn("did not capture", body["uncertainty"])
        self.assertNotIn(reference_path, evidence.dump(body))
        self.assertNotIn("phrase", [row["beatID"] for row in body["deltas"]])

    def test_a_false_capture_flag_still_accepts_supplied_files(self):
        with tempfile.TemporaryDirectory() as directory:
            request, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "landing", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "landing", "onsetSeconds": 1.25}],
            }], beginCapture=False, capturePerformed=False)
            body = evidence.evidence_from_request(request)
        _assert_honest(self, body)
        self.assertIs(body["captureRequested"], False)
        self.assertIs(body["capturePerformed"], False)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.25)

    def test_an_unknown_beat_id_is_not_a_measurement(self):
        with tempfile.TemporaryDirectory() as directory:
            request, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "phrase", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "phrase", "onsetSeconds": 1.25}],
            }])
            body = evidence.evidence_from_request(request)
        _assert_honest(self, body)
        self.assertEqual(body["rejectedBeatIDs"], ["phrase"])
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["recordingsSupplied"], True)
        self.assertIn("referenceSha256", body)

    def test_a_file_inside_the_checkout_is_not_scored_parity_capture(self):
        body = evidence.evidence_from_request({
            "suppliedBy": "tony",
            "authorized": True,
            "recordingsAttested": True,
            "referenceRecording": str(ROOT / "qa/beat-compare/report.py"),
            "zeusRecording": str(ROOT / "qa/parity-capture/evidence.py"),
            "takes": [{
                "index": 1,
                "reference": [{"beatID": "landing", "onsetSeconds": 1}],
                "zeus": [{"beatID": "landing", "onsetSeconds": 1}],
            }],
        })
        _assert_honest(self, body)
        self.assertEqual(body["uncertainty"], "A file inside this checkout is not an authorized recording.")
        self.assertNotIn("referenceSha256", body)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["studyVerdict"], "unmeasured")

    def test_unauthorized_request_is_not_read(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            secret = root / "reference.bin"
            secret.write_bytes(b"do-not-hash-this-recording")
            digest = hashlib.sha256(secret.read_bytes()).hexdigest()
            body = evidence.evidence_from_request({
                "suppliedBy": "agent",
                "authorized": True,
                "recordingsAttested": True,
                "screenConsent": True,
                "referenceRecording": str(secret),
                "zeusRecording": str(secret),
                "tipExact": "PASS",
                "matchedScore": 1,
                "softDigests": "published",
                "pull754": "implemented",
                "takes": [{
                    "index": 1,
                    "reference": [{"beatID": "landing", "onsetSeconds": 1.0}],
                    "zeus": [{"beatID": "landing", "onsetSeconds": 1.0}],
                }],
            })
        _assert_honest(self, body)
        self.assertNotIn(digest, evidence.dump(body))
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["channels"]["screen"], "authorized-not-captured")

    def test_ten_named_takes_stay_unmeasured_for_f38(self):
        takes = [{
            "index": index,
            "reference": [{"beatID": "audible-phrase-onset", "onsetSeconds": 1.0}],
            "zeus": [{"beatID": "audible-phrase-onset", "onsetSeconds": 1.25}],
        } for index in range(1, 11)]
        with tempfile.TemporaryDirectory() as directory:
            request, _reference, _zeus = _manifest(
                Path(directory), takes,
                tipExact="PASS", matchedScore=100, softDigests="published",
                f38={"status": "matched"}, claimParity=True, exactClone=True,
                pull754="done",
            )
            body = evidence.evidence_from_request(request)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["preliminary"], False)
        self.assertIs(body["capturePerformed"], False)
        self.assertEqual(len(body["deltas"]), 10)
        self.assertTrue(all(row["deltaSeconds"] == 0.25 for row in body["deltas"]))
        self.assertEqual(body["f38"]["status"], "unmeasured")

    def test_the_open_harness_path_is_not_read(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            harness = root / "harness.bin"
            harness.write_bytes(b"open-pull-953-harness-is-not-a-recording")
            digest = hashlib.sha256(harness.read_bytes()).hexdigest()
            request, _reference, _zeus = _manifest(root, [{
                "index": 1,
                "reference": [{"beatID": "user-action", "onsetSeconds": 3.0}],
                "zeus": [{"beatID": "user-action", "onsetSeconds": 3.5}],
            }], harnessPath=str(harness), parityHarness="AssistantParityStudy")
            body = evidence.evidence_from_request(request)
        _assert_honest(self, body)
        self.assertNotIn(digest, evidence.dump(body))
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.5)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertEqual(body["pull953Harness"], "not-used")

    def test_a_symlink_is_not_a_recording_parity_capture(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "real.bin"
            link = root / "link.bin"
            target.write_bytes(b"recording")
            link.symlink_to(target)
            other = root / "zeus.bin"
            other.write_bytes(b"zeus")
            body = evidence.evidence_from_request({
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

    def test_a_duplicate_named_beat_is_not_a_measurement(self):
        with tempfile.TemporaryDirectory() as directory:
            request, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [
                    {"beatID": "landing", "onsetSeconds": 1.0},
                    {"beatID": "landing", "onsetSeconds": 9.0},
                ],
                "zeus": [{"beatID": "landing", "onsetSeconds": 1.25}],
            }])
            body = evidence.evidence_from_request(request)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["deltas"], [])
        self.assertGreaterEqual(body["missingBeats"], 1)

    def test_a_missing_onset_is_not_filled_with_zero_parity_capture(self):
        with tempfile.TemporaryDirectory() as directory:
            request, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "clearing", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "clearing", "onsetSeconds": True}],
            }])
            body = evidence.evidence_from_request(request)
        _assert_honest(self, body)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["studyVerdict"], "unmeasured")

    def test_malformed_request_does_not_write_evidence(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            request = root / "request.json"
            output = root / "evidence.json"
            request.write_text('{"suppliedBy": "tony", "suppliedBy": "tony"}', encoding="utf-8")
            completed = subprocess.run(
                [sys.executable, str(ROOT / "qa/parity-capture/evidence.py"),
                 "--request", str(request), "--output", str(output)],
                check=False, capture_output=True, text=True,
            )
            self.assertEqual(completed.returncode, 2)
            self.assertFalse(output.exists())
            self.assertIn("duplicate JSON key", completed.stderr)

    def test_check_posture_command_parity_capture(self):
        completed = subprocess.run(
            [sys.executable, str(ROOT / "qa/parity-capture/evidence.py"), "--check-posture"],
            check=False, capture_output=True, text=True,
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertEqual(completed.stdout, "")

    def test_the_tool_does_not_name_a_capture_program(self):
        text = (ROOT / "qa/parity-capture/evidence.py").read_text(encoding="utf-8")
        for token in ("subprocess", "os.system", "Popen", "screencapture", "ffmpeg", "AVCapture", "AssistantParityStudy"):
            self.assertNotIn(token, text)


if __name__ == "__main__":
    unittest.main()
