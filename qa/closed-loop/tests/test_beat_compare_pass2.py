"""F38 beat-compare evidence pass 2 stays unmeasured without authorized recordings."""

import hashlib
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("beat_compare_pass2", ROOT / "qa/beat-compare/pass2.py")
pass2 = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pass2)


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
    test.assertEqual(body["evidencePass"], 2)
    test.assertEqual(body["schema"], 2)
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
    test.assertEqual(body["pull968Report"], "not-updated")
    test.assertIs(body["namedBeatsOnly"], True)
    test.assertIs(body["capturePerformed"], False)
    test.assertIs(body["consentIsNotARecording"], True)
    test.assertIs(body["deviceProven"], False)
    test.assertEqual(body["deviceConditions"], "not-a-device")
    test.assertIs(body["distribution"]["devicePercentile"], False)
    test.assertEqual(
        body["captureRefused"],
        "This tool does not capture the screen, the microphone, or system audio.",
    )
    test.assertFalse(any("score" in key.lower() for key in _keys(body)))
    rendered = pass2.dump(body)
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
        "systemAudioConsent": True,
        "referenceRecording": str(reference),
        "zeusRecording": str(zeus),
        "takes": takes,
    }
    body.update(overrides)
    return body, reference, zeus


class BeatComparePass2Tests(unittest.TestCase):
    def test_absent_manifest_stays_unmeasured(self):
        body = pass2.checkout_report()
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["preliminary"], True)
        self.assertIs(body["recordingsSupplied"], False)
        self.assertIs(body["captureRequested"], False)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["rejectedBeatIDs"], [])
        self.assertEqual(body["missingBeats"], 0)
        self.assertEqual(body["distribution"]["sampleCount"], 0)
        self.assertIsNone(body["distribution"]["p50Seconds"])
        self.assertIsNone(body["distribution"]["p95Seconds"])
        self.assertIsNone(body["distribution"]["worstSeconds"])
        self.assertEqual(body["channels"]["screen"], "not-authorized")
        self.assertEqual(body["channels"]["microphone"], "not-authorized")
        self.assertEqual(body["channels"]["systemAudio"], "not-authorized")
        self.assertEqual(body["uncertaintyComponents"]["frameQuantization"], "unmeasured")
        self.assertEqual(body["uncertaintyComponents"]["captureOffset"], "unmeasured")
        self.assertEqual(body["uncertaintyComponents"]["outputDeviceLatency"], "unmeasured")
        self.assertNotIn("referenceSha256", body)
        self.assertNotIn("priorAgrees", body)

    def test_committed_posture_matches_the_absent_report(self):
        self.assertTrue(pass2.check_posture())
        posted = json.loads(pass2.POSTURE_PATH.read_text(encoding="utf-8"))
        self.assertEqual(posted, pass2.checkout_report())
        self.assertEqual(posted["f38"]["status"], "unmeasured")
        self.assertEqual(posted["softDigests"], "void")
        self.assertEqual(posted["evidencePass"], 2)
        self.assertEqual(posted["pull754"], "untouched")

    def test_system_audio_consent_is_required_before_a_delta(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest, reference, _zeus = _manifest(root, [{
                "index": 1,
                "reference": [{"beatID": "landing", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "landing", "onsetSeconds": 1.25}],
            }], systemAudioConsent=False)
            digest = hashlib.sha256(reference.read_bytes()).hexdigest()
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["deltas"], [])
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["channels"]["systemAudio"], "not-authorized")
        self.assertNotIn(digest, pass2.dump(body))
        self.assertNotIn("referenceSha256", body)
        self.assertIn("not scored", body["uncertainty"])

    def test_consent_without_files_is_not_a_recording(self):
        body = pass2.report_from_manifest({
            "suppliedBy": "tony",
            "authorized": True,
            "recordingsAttested": True,
            "systemAudioConsent": True,
            "screenConsent": True,
            "takes": [],
        })
        _assert_honest(self, body)
        self.assertEqual(body["channels"]["systemAudio"], "authorized-not-captured")
        self.assertEqual(body["channels"]["screen"], "authorized-not-captured")
        self.assertEqual(body["channels"]["microphone"], "not-authorized")
        self.assertIs(body["capturePerformed"], False)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])
        self.assertNotIn("referenceSha256", body)

    def test_a_capture_request_does_not_read_a_file(self):
        sentinel = Path(tempfile.gettempdir()) / "zeus-beat-compare-pass2-must-not-run"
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
                manifest, reference, _zeus = _manifest(Path(directory), [{
                    "index": 1,
                    "reference": [{"beatID": "landing", "onsetSeconds": 1.0}],
                    "zeus": [{"beatID": "landing", "onsetSeconds": 1.25}],
                }], **signal)
                if "captureCommand" in signal:
                    manifest["captureCommand"] = (
                        f"{sys.executable} -c \"open({str(sentinel)!r}, 'w').write('ran')\""
                    )
                digest = hashlib.sha256(reference.read_bytes()).hexdigest()
                body = pass2.report_from_manifest(manifest)
            _assert_honest(self, body)
            self.assertIs(body["captureRequested"], True, signal)
            self.assertIs(body["recordingsSupplied"], False, signal)
            self.assertEqual(body["deltas"], [], signal)
            self.assertEqual(body["studyVerdict"], "unmeasured", signal)
            self.assertNotIn(digest, pass2.dump(body), signal)
            self.assertFalse(sentinel.exists(), signal)

    def test_an_unknown_beat_id_is_listed_and_is_not_a_delta(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "phrase", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "phrase", "onsetSeconds": 1.25}],
            }])
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["rejectedBeatIDs"], ["phrase"])
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["recordingsSupplied"], True)
        self.assertEqual(body["distribution"]["sampleCount"], 0)
        self.assertIn("referenceSha256", body)

    def test_named_beats_report_the_onset_delta_and_distribution(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, reference, zeus = _manifest(Path(directory), [{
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
            }], tipExact="PASS", matchedScore=1, softDigests="published", claimParity=True,
               osVersion="hidden", hardware="hidden-machine", deviceProven=True)
            reference_path = str(reference)
            reference_bytes = reference.stat().st_size
            zeus_bytes = zeus.stat().st_size
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["preliminary"], True)
        self.assertEqual(body["rejectedBeatIDs"], ["phrase"])
        self.assertEqual([row["beatID"] for row in body["deltas"]], ["landing", "audible-phrase-onset"])
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.5)
        self.assertEqual(body["deltas"][1]["deltaSeconds"], 0.25)
        self.assertEqual(body["distribution"]["sampleCount"], 2)
        self.assertEqual(body["distribution"]["p50Seconds"], 0.25)
        self.assertEqual(body["distribution"]["p95Seconds"], 0.5)
        self.assertEqual(body["distribution"]["worstSeconds"], 0.5)
        self.assertEqual(body["referenceBytes"], reference_bytes)
        self.assertEqual(body["zeusBytes"], zeus_bytes)
        rendered = pass2.dump(body)
        self.assertNotIn(reference_path, rendered)
        self.assertNotIn("hidden-machine", rendered)
        self.assertNotIn("phrase", [row["beatID"] for row in body["deltas"]])

    def test_percentiles_follow_the_supplied_onsets(self):
        onsets = (0.25, 0.5, 0.75, 1.0, 1.25)
        takes = [{
            "index": index,
            "reference": [{"beatID": "clearing", "onsetSeconds": 1.0}],
            "zeus": [{"beatID": "clearing", "onsetSeconds": 1.0 + onset}],
        } for index, onset in enumerate(onsets, start=1)]
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), takes)
            first = pass2.report_from_manifest(manifest)
            second = pass2.report_from_manifest(manifest)
        _assert_honest(self, first)
        self.assertEqual(first, second)
        self.assertEqual(first["distribution"]["sampleCount"], 5)
        self.assertEqual(first["distribution"]["p50Seconds"], 0.75)
        self.assertEqual(first["distribution"]["p95Seconds"], 1.25)
        self.assertEqual(first["distribution"]["worstSeconds"], 1.25)
        self.assertIs(first["preliminary"], True)
        self.assertEqual(first["studyVerdict"], "measured")

    def test_a_negative_delta_can_be_the_widest(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [
                {
                    "index": 1,
                    "reference": [{"beatID": "user-action", "onsetSeconds": 2.0}],
                    "zeus": [{"beatID": "user-action", "onsetSeconds": 1.5}],
                },
                {
                    "index": 2,
                    "reference": [{"beatID": "user-action", "onsetSeconds": 2.0}],
                    "zeus": [{"beatID": "user-action", "onsetSeconds": 2.25}],
                },
            ])
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["distribution"]["worstSeconds"], -0.5)
        self.assertEqual(body["distribution"]["p50Seconds"], -0.5)
        self.assertEqual(body["distribution"]["p95Seconds"], 0.25)

    def test_ten_named_takes_clear_only_the_preliminary_flag(self):
        takes = [{
            "index": index,
            "reference": [{"beatID": "audible-phrase-onset", "onsetSeconds": 1.0}],
            "zeus": [{"beatID": "audible-phrase-onset", "onsetSeconds": 1.25}],
        } for index in range(1, 11)]
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(
                Path(directory), takes,
                tipExact="PASS", matchedScore=100, softDigests="published",
                f38={"status": "matched"}, claimParity=True, exactClone=True,
                pull754="done",
            )
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["preliminary"], False)
        self.assertEqual(len(body["deltas"]), 10)
        self.assertEqual(body["distribution"]["sampleCount"], 10)
        self.assertTrue(all(row["deltaSeconds"] == 0.25 for row in body["deltas"]))
        self.assertEqual(body["f38"]["status"], "unmeasured")
        self.assertIs(body["deviceProven"], False)

    def test_supplied_uncertainty_is_stored_and_not_subtracted(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "ramp-departure", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "ramp-departure", "onsetSeconds": 1.25}],
            }], uncertaintySeconds={
                "frameQuantization": 0.25,
                "captureOffset": 0,
                "outputDeviceLatency": True,
                "invented": 4,
            })
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.25)
        self.assertEqual(body["uncertaintyComponents"]["frameQuantization"], 0.25)
        self.assertEqual(body["uncertaintyComponents"]["captureOffset"], 0.0)
        self.assertEqual(body["uncertaintyComponents"]["outputDeviceLatency"], "unmeasured")
        self.assertNotIn("invented", body["uncertaintyComponents"])
        self.assertIn("were not subtracted", body["uncertainty"])

    def test_a_prior_disagreement_does_not_replace_the_delta(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, reference, zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "hover-transition", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "hover-transition", "onsetSeconds": 1.25}],
            }])
            manifest["priorReport"] = {
                "referenceSha256": "0" * 64,
                "zeusSha256": hashlib.sha256(zeus.read_bytes()).hexdigest(),
                "deltas": [{"beatID": "hover-transition", "takeIndex": 1, "deltaSeconds": 9.5}],
                "matched": True,
                "tipExact": "PASS",
            }
            secret = Path(directory) / "prior-path.bin"
            secret.write_bytes(b"do-not-read-the-prior-path")
            manifest["priorReportPath"] = str(secret)
            prior_digest = hashlib.sha256(secret.read_bytes()).hexdigest()
            body = pass2.report_from_manifest(manifest)
            reference_digest = hashlib.sha256(reference.read_bytes()).hexdigest()
        _assert_honest(self, body)
        self.assertIs(body["priorAgrees"], False)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.25)
        self.assertEqual(body["referenceSha256"], reference_digest)
        rendered = pass2.dump(body)
        self.assertNotIn("9.5", rendered)
        self.assertNotIn(prior_digest, rendered)
        self.assertIn("were not used", body["uncertainty"])

    def test_a_prior_agreement_is_recorded_without_copying_its_claims(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, reference, zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "target-bounds", "onsetSeconds": 3.0}],
                "zeus": [{"beatID": "target-bounds", "onsetSeconds": 3.5}],
            }])
            first = pass2.report_from_manifest(manifest)
            manifest["priorReport"] = {
                "referenceSha256": hashlib.sha256(reference.read_bytes()).hexdigest(),
                "zeusSha256": hashlib.sha256(zeus.read_bytes()).hexdigest(),
                "deltas": first["deltas"],
                "matched": True,
                "tipExact": "PASS",
                "softDigests": "published",
            }
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertIs(body["priorAgrees"], True)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.5)
        self.assertIn("matches this pass", body["uncertainty"])

    def test_a_duplicate_named_beat_is_not_a_measurement(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [
                    {"beatID": "landing", "onsetSeconds": 1.0},
                    {"beatID": "landing", "onsetSeconds": 9.0},
                ],
                "zeus": [{"beatID": "landing", "onsetSeconds": 1.25}],
            }])
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["deltas"], [])
        self.assertGreaterEqual(body["missingBeats"], 1)

    def test_a_missing_onset_is_not_filled_with_zero(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "reference": [{"beatID": "stroke-completion", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "stroke-completion", "onsetSeconds": True}],
            }])
            body = pass2.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["distribution"]["sampleCount"], 0)

    def test_a_file_inside_the_checkout_is_not_scored(self):
        body = pass2.report_from_manifest({
            "suppliedBy": "tony",
            "authorized": True,
            "recordingsAttested": True,
            "systemAudioConsent": True,
            "referenceRecording": str(ROOT / "qa/beat-compare/pass2.py"),
            "zeusRecording": str(pass2.POSTURE_PATH),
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

    def test_a_symlink_and_an_empty_file_are_not_recordings(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "real.bin"
            link = root / "link.bin"
            target.write_bytes(b"recording")
            link.symlink_to(target)
            other = root / "zeus.bin"
            other.write_bytes(b"zeus")
            linked = pass2.report_from_manifest({
                "suppliedBy": "tony",
                "authorized": True,
                "recordingsAttested": True,
                "systemAudioConsent": True,
                "referenceRecording": str(link),
                "zeusRecording": str(other),
                "takes": [],
            })
            empty = root / "empty.bin"
            empty.write_bytes(b"")
            blank = pass2.report_from_manifest({
                "suppliedBy": "tony",
                "authorized": True,
                "recordingsAttested": True,
                "systemAudioConsent": True,
                "referenceRecording": str(empty),
                "zeusRecording": str(other),
                "takes": [],
            })
        _assert_honest(self, linked)
        _assert_honest(self, blank)
        self.assertEqual(linked["uncertainty"], "A symlink is not a recording.")
        self.assertEqual(blank["uncertainty"], "An empty file is not a recording.")
        self.assertNotIn("referenceSha256", linked)
        self.assertNotIn("referenceSha256", blank)

    def test_unauthorized_manifest_is_not_read(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            secret = root / "reference.bin"
            secret.write_bytes(b"do-not-hash-this-recording")
            digest = hashlib.sha256(secret.read_bytes()).hexdigest()
            body = pass2.report_from_manifest({
                "suppliedBy": "agent",
                "authorized": True,
                "recordingsAttested": True,
                "systemAudioConsent": True,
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
        self.assertNotIn(digest, pass2.dump(body))
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["channels"]["systemAudio"], "authorized-not-captured")

    def test_malformed_manifest_does_not_write_a_report(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest.json"
            output = root / "report.json"
            manifest.write_text('{"suppliedBy": "tony", "suppliedBy": "tony"}', encoding="utf-8")
            completed = subprocess.run(
                [sys.executable, str(ROOT / "qa/beat-compare/pass2.py"),
                 "--manifest", str(manifest), "--output", str(output)],
                check=False, capture_output=True, text=True,
            )
            self.assertEqual(completed.returncode, 2)
            self.assertFalse(output.exists())
            self.assertIn("duplicate JSON key", completed.stderr)

    def test_check_posture_command(self):
        completed = subprocess.run(
            [sys.executable, str(ROOT / "qa/beat-compare/pass2.py"), "--check-posture"],
            check=False, capture_output=True, text=True,
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertEqual(completed.stdout, "")

    def test_the_tool_does_not_name_a_capture_program(self):
        text = (ROOT / "qa/beat-compare/pass2.py").read_text(encoding="utf-8")
        for token in ("subprocess", "os.system", "Popen", "screencapture", "ffmpeg", "AVCapture", "AssistantParityStudy"):
            self.assertNotIn(token, text)


if __name__ == "__main__":
    unittest.main()
