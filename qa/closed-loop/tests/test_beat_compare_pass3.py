"""F38 beat-compare evidence pass 3 stays unmeasured without authorized recordings."""

import hashlib
import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("beat_compare_pass3", ROOT / "qa/beat-compare/pass3.py")
pass3 = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pass3)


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
    test.assertEqual(body["evidencePass"], 3)
    test.assertEqual(body["schema"], 3)
    test.assertEqual(body["f38"]["status"], "unmeasured")
    test.assertEqual(body["f38"]["evidence"], "unmeasured")
    test.assertIs(body["measuredPass"], False)
    test.assertIs(body["claimParity"], False)
    test.assertIs(body["exactClone"], False)
    test.assertIs(body["matched"], False)
    test.assertIs(body["tipExactPass"], False)
    test.assertEqual(body["tipExact"], "not-run")
    test.assertEqual(body["softDigests"], "void")
    test.assertEqual(body["pull754"], "untouched")
    test.assertEqual(body["pull953Harness"], "not-used")
    test.assertEqual(body["pull968Report"], "not-updated")
    test.assertEqual(body["pull1046Report"], "not-updated")
    test.assertIs(body["namedBeatsOnly"], True)
    test.assertIs(body["sampleOnsetsOnly"], True)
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
    rendered = pass3.dump(body)
    test.assertNotIn("PASS", rendered)
    test.assertNotIn("published", rendered)
    test.assertIn("A measured pass is not recorded.", body["uncertainty"])


def _pair(index, beat, reference_samples, zeus_samples, rate=48000):
    return {
        "index": index,
        "sampleRate": rate,
        "reference": [{"beatID": beat, "onsetSamples": reference_samples}],
        "zeus": [{"beatID": beat, "onsetSamples": zeus_samples}],
    }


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
        "referenceRecording": {
            "path": str(reference),
            "authorizedBy": "tony",
            "supplied": True,
        },
        "zeusRecording": {
            "path": str(zeus),
            "authorizedBy": "tony",
            "supplied": True,
        },
        "takes": takes,
    }
    body.update(overrides)
    return body, reference, zeus


class BeatComparePass3Tests(unittest.TestCase):
    def test_absent_manifest_stays_unmeasured(self):
        body = pass3.checkout_report()
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["measuredPass"], False)
        self.assertIs(body["preliminary"], True)
        self.assertIs(body["recordingsSupplied"], False)
        self.assertIs(body["captureRequested"], False)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["rejectedBeatIDs"], [])
        self.assertEqual(body["rejectedTakeIndexes"], [])
        self.assertEqual(body["refusedClaims"], [])
        self.assertEqual(body["missingBeats"], 0)
        self.assertEqual(body["distinctTakes"], 0)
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
        self.assertNotIn("recordingsDistinct", body)
        self.assertNotIn("priorAgrees", body)

    def test_committed_posture_matches_the_absent_report(self):
        self.assertTrue(pass3.check_posture())
        posted = json.loads(pass3.POSTURE_PATH.read_text(encoding="utf-8"))
        self.assertEqual(posted, pass3.checkout_report())
        self.assertEqual(posted["f38"]["status"], "unmeasured")
        self.assertIs(posted["measuredPass"], False)
        self.assertEqual(posted["softDigests"], "void")
        self.assertEqual(posted["evidencePass"], 3)
        self.assertEqual(posted["pull754"], "untouched")
        self.assertEqual(posted["pull1046Report"], "not-updated")

    def test_system_audio_consent_is_required_before_a_delta(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest, reference, _zeus = _manifest(root, [_pair(1, "landing", 48000, 60000)], systemAudioConsent=False)
            digest = hashlib.sha256(reference.read_bytes()).hexdigest()
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["measuredPass"], False)
        self.assertEqual(body["deltas"], [])
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["channels"]["systemAudio"], "not-authorized")
        self.assertNotIn(digest, pass3.dump(body))
        self.assertNotIn("referenceSha256", body)
        self.assertIn("not scored", body["uncertainty"])

    def test_consent_without_files_is_not_a_recording(self):
        body = pass3.report_from_manifest({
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
        self.assertIs(body["measuredPass"], False)
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])
        self.assertNotIn("referenceSha256", body)

    def test_a_capture_request_does_not_read_a_file(self):
        sentinel = Path(tempfile.gettempdir()) / "zeus-beat-compare-pass3-must-not-run"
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
                manifest, reference, _zeus = _manifest(Path(directory), [_pair(1, "landing", 48000, 60000)], **signal)
                if "captureCommand" in signal:
                    manifest["captureCommand"] = (
                        f"{sys.executable} -c \"open({str(sentinel)!r}, 'w').write('ran')\""
                    )
                digest = hashlib.sha256(reference.read_bytes()).hexdigest()
                body = pass3.report_from_manifest(manifest)
            _assert_honest(self, body)
            self.assertIs(body["captureRequested"], True, signal)
            self.assertIs(body["recordingsSupplied"], False, signal)
            self.assertEqual(body["deltas"], [], signal)
            self.assertEqual(body["studyVerdict"], "unmeasured", signal)
            self.assertIs(body["measuredPass"], False, signal)
            self.assertNotIn(digest, pass3.dump(body), signal)
            self.assertFalse(sentinel.exists(), signal)

    def test_a_path_string_is_not_an_authorized_recording(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            reference = root / "reference.bin"
            zeus = root / "zeus.bin"
            reference.write_bytes(b"do-not-hash-the-path-string")
            zeus.write_bytes(b"zeus-recording")
            digest = hashlib.sha256(reference.read_bytes()).hexdigest()
            body = pass3.report_from_manifest({
                "suppliedBy": "tony",
                "authorized": True,
                "recordingsAttested": True,
                "systemAudioConsent": True,
                "measuredPass": "PASS",
                "referenceRecording": str(reference),
                "zeusRecording": {
                    "path": str(zeus),
                    "authorizedBy": "tony",
                    "supplied": True,
                },
                "takes": [_pair(1, "landing", 48000, 60000)],
            })
        _assert_honest(self, body)
        self.assertEqual(body["uncertainty"].split(".")[0], "A path string is not an authorized recording")
        self.assertNotIn(digest, pass3.dump(body))
        self.assertNotIn("referenceSha256", body)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["measuredPass"], False)
        self.assertIn("measuredPass", body["refusedClaims"])

    def test_a_recording_without_per_file_authorization_is_not_read(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            secret = root / "reference.bin"
            other = root / "zeus.bin"
            secret.write_bytes(b"do-not-hash-this-recording")
            other.write_bytes(b"zeus-recording")
            digest = hashlib.sha256(secret.read_bytes()).hexdigest()
            body = pass3.report_from_manifest({
                "suppliedBy": "tony",
                "authorized": True,
                "recordingsAttested": True,
                "systemAudioConsent": True,
                "referenceRecording": {"path": str(secret), "authorizedBy": "tony", "supplied": False},
                "zeusRecording": {"path": str(other), "authorizedBy": "tony", "supplied": True},
                "takes": [_pair(1, "landing", 48000, 48000)],
            })
        _assert_honest(self, body)
        self.assertEqual(body["uncertainty"].split(".")[0], "The recording is not authorized, so the file was not read")
        self.assertNotIn(digest, pass3.dump(body))
        self.assertEqual(body["deltas"], [])
        self.assertIs(body["measuredPass"], False)

    def test_identical_bytes_are_not_a_comparison(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest, reference, zeus = _manifest(
                root,
                [_pair(1, "landing", 48000, 48000)],
                measuredPass="PASS",
                status="PASS",
            )
            reference.write_bytes(b"same-recording")
            zeus.write_bytes(b"same-recording")
            digest = hashlib.sha256(b"same-recording").hexdigest()
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["measuredPass"], False)
        self.assertIs(body["recordingsSupplied"], True)
        self.assertIs(body["recordingsDistinct"], False)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["distribution"]["sampleCount"], 0)
        self.assertEqual(body["referenceSha256"], digest)
        self.assertEqual(body["zeusSha256"], digest)
        self.assertIn("same bytes", body["uncertainty"])
        self.assertIn("measuredPass", body["refusedClaims"])
        self.assertIn("status", body["refusedClaims"])

    def test_an_unknown_beat_id_is_listed_and_is_not_a_delta(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "sampleRate": 48000,
                "reference": [{"beatID": "phrase", "onsetSamples": 48000}],
                "zeus": [{"beatID": "phrase", "onsetSamples": 60000}],
            }])
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["rejectedBeatIDs"], ["phrase"])
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["recordingsSupplied"], True)
        self.assertIs(body["recordingsDistinct"], True)
        self.assertEqual(body["distribution"]["sampleCount"], 0)
        self.assertIn("referenceSha256", body)

    def test_wall_clock_seconds_alone_are_not_a_beat(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "sampleRate": 48000,
                "reference": [{"beatID": "landing", "onsetSeconds": 1.0}],
                "zeus": [{"beatID": "landing", "onsetSeconds": 1.25}],
            }])
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertIs(body["measuredPass"], False)
        self.assertEqual(body["deltas"], [])
        self.assertGreaterEqual(body["missingBeats"], 1)
        self.assertIn("Wall-clock seconds were not used.", body["uncertainty"])
        self.assertNotIn("onsetSeconds", pass3.dump(body))

    def test_wall_clock_seconds_do_not_replace_sample_onsets(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "sampleRate": 48000,
                "reference": [{"beatID": "landing", "onsetSamples": 48000, "onsetSeconds": 9.0}],
                "zeus": [{"beatID": "landing", "onsetSamples": 60000, "onsetSeconds": 9.0}],
            }])
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["measuredPass"], False)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.25)
        self.assertEqual(body["deltas"][0]["referenceOnsetSamples"], 48000)
        self.assertEqual(body["deltas"][0]["zeusOnsetSamples"], 60000)
        self.assertNotIn("9.0", pass3.dump(body))
        self.assertNotIn("onsetSeconds", pass3.dump(body))

    def test_a_zero_sample_rate_is_not_a_clock(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [
                _pair(1, "clearing", 48000, 60000, rate=0),
                _pair(2, "clearing", 48000, 60000, rate=True),
            ])
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["deltas"], [])
        self.assertIs(body["measuredPass"], False)
        self.assertGreaterEqual(body["missingBeats"], 2)

    def test_named_sample_onsets_report_the_delta_and_distribution(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, reference, zeus = _manifest(Path(directory), [{
                "index": 1,
                "sampleRate": 48000,
                "reference": [
                    {"beatID": "landing", "onsetSamples": 96000},
                    {"beatID": "audible-phrase-onset", "onsetSamples": 48000},
                    {"beatID": "phrase", "onsetSamples": 432000},
                ],
                "zeus": [
                    {"beatID": "audible-phrase-onset", "onsetSamples": 60000},
                    {"beatID": "landing", "onsetSamples": 120000},
                    {"beatID": "phrase", "onsetSamples": 456000},
                ],
            }], tipExact="PASS", matchedScore=1, softDigests="published", claimParity=True,
               osVersion="hidden", hardware="hidden-machine", deviceProven=True, measuredPass="PASS")
            reference_path = str(reference)
            reference_bytes = reference.stat().st_size
            zeus_bytes = zeus.stat().st_size
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["measuredPass"], False)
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
        self.assertIn("measuredPass", body["refusedClaims"])
        self.assertIn("claimParity", body["refusedClaims"])
        self.assertIn("Caller fields were not used.", body["uncertainty"])
        rendered = pass3.dump(body)
        self.assertNotIn(reference_path, rendered)
        self.assertNotIn("hidden-machine", rendered)
        self.assertNotIn("phrase", [row["beatID"] for row in body["deltas"]])

    def test_percentiles_follow_the_supplied_sample_onsets(self):
        offsets = (12000, 24000, 36000, 48000, 60000)
        takes = [
            _pair(index, "clearing", 48000, 48000 + offset)
            for index, offset in enumerate(offsets, start=1)
        ]
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), takes)
            first = pass3.report_from_manifest(manifest)
            second = pass3.report_from_manifest(manifest)
        _assert_honest(self, first)
        self.assertEqual(first, second)
        self.assertEqual(first["distribution"]["sampleCount"], 5)
        self.assertEqual(first["distribution"]["p50Seconds"], 0.75)
        self.assertEqual(first["distribution"]["p95Seconds"], 1.25)
        self.assertEqual(first["distribution"]["worstSeconds"], 1.25)
        self.assertIs(first["preliminary"], True)
        self.assertEqual(first["studyVerdict"], "measured")
        self.assertIs(first["measuredPass"], False)

    def test_a_negative_delta_can_be_the_widest(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [
                _pair(1, "user-action", 96000, 72000),
                _pair(2, "user-action", 96000, 108000),
            ])
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["distribution"]["worstSeconds"], -0.5)
        self.assertEqual(body["distribution"]["p50Seconds"], -0.5)
        self.assertEqual(body["distribution"]["p95Seconds"], 0.25)
        self.assertIs(body["measuredPass"], False)

    def test_ten_named_takes_clear_only_the_preliminary_flag(self):
        takes = [_pair(index, "audible-phrase-onset", 48000, 60000) for index in range(1, 11)]
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(
                Path(directory), takes,
                tipExact="PASS", matchedScore=100, softDigests="published",
                f38={"status": "matched"}, claimParity=True, exactClone=True,
                pull754="done", measuredPass="PASS", status="PASS",
            )
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["measuredPass"], False)
        self.assertIs(body["preliminary"], False)
        self.assertEqual(len(body["deltas"]), 10)
        self.assertEqual(body["distinctTakes"], 10)
        self.assertEqual(body["distribution"]["sampleCount"], 10)
        self.assertTrue(all(row["deltaSeconds"] == 0.25 for row in body["deltas"]))
        self.assertEqual(body["f38"]["status"], "unmeasured")
        self.assertIs(body["deviceProven"], False)
        self.assertEqual(body["softDigests"], "void")
        self.assertEqual(body["pull754"], "untouched")
        for key in ("measuredPass", "status", "tipExact", "softDigests", "f38", "pull754", "claimParity", "exactClone"):
            self.assertIn(key, body["refusedClaims"])

    def test_a_repeated_take_index_does_not_clear_the_preliminary_flag(self):
        takes = [_pair(1, "audible-phrase-onset", 48000, 60000) for _ in range(10)]
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), takes, measuredPass=True)
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["distinctTakes"], 1)
        self.assertEqual(body["rejectedTakeIndexes"], [1] * 9)
        self.assertEqual(len(body["deltas"]), 1)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.25)
        self.assertIs(body["preliminary"], True)
        self.assertIs(body["measuredPass"], False)
        self.assertEqual(body["f38"]["status"], "unmeasured")
        self.assertIn("measuredPass", body["refusedClaims"])

    def test_a_caller_measured_pass_is_refused(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(
                Path(directory),
                [_pair(1, "hover-transition", 48000, 60000)],
                measuredPass="PASS",
                studyVerdict="measured",
                status="PASS",
                result="PASS",
            )
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.25)
        self.assertEqual(body["studyVerdict"], "measured")
        self.assertIs(body["measuredPass"], False)
        self.assertEqual(body["f38"]["status"], "unmeasured")
        self.assertEqual(body["refusedClaims"], ["measuredPass", "result", "status", "studyVerdict"])
        self.assertIn("Caller fields were not used.", body["uncertainty"])

    def test_a_soft_digest_path_is_not_opened(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            secret = root / "soft-digest.bin"
            secret.write_bytes(b"do-not-read-the-soft-digest")
            digest = hashlib.sha256(secret.read_bytes()).hexdigest()
            manifest, _reference, _zeus = _manifest(root, [_pair(1, "label-appearance", 48000, 60000)])
            manifest["softDigestPath"] = str(secret)
            manifest["softDigests"] = "published"
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertNotIn(digest, pass3.dump(body))
        self.assertNotIn(str(secret), pass3.dump(body))
        self.assertEqual(body["softDigests"], "void")
        self.assertIn("softDigestPath", body["refusedClaims"])
        self.assertIn("softDigests", body["refusedClaims"])
        self.assertIs(body["measuredPass"], False)

    def test_supplied_uncertainty_is_stored_and_not_subtracted(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [
                _pair(1, "ramp-departure", 48000, 60000),
            ], uncertaintySeconds={
                "frameQuantization": 0.25,
                "captureOffset": 0,
                "outputDeviceLatency": True,
                "invented": 4,
            })
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.25)
        self.assertEqual(body["uncertaintyComponents"]["frameQuantization"], 0.25)
        self.assertEqual(body["uncertaintyComponents"]["captureOffset"], 0.0)
        self.assertEqual(body["uncertaintyComponents"]["outputDeviceLatency"], "unmeasured")
        self.assertNotIn("invented", body["uncertaintyComponents"])
        self.assertIn("were not subtracted", body["uncertainty"])
        self.assertIs(body["measuredPass"], False)

    def test_a_prior_disagreement_does_not_replace_the_delta(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, reference, zeus = _manifest(Path(directory), [
                _pair(1, "hover-transition", 48000, 60000),
            ])
            manifest["priorReport"] = {
                "referenceSha256": "0" * 64,
                "zeusSha256": hashlib.sha256(zeus.read_bytes()).hexdigest(),
                "deltas": [{"beatID": "hover-transition", "takeIndex": 1, "deltaSeconds": 9.5}],
                "matched": True,
                "measuredPass": "PASS",
                "tipExact": "PASS",
            }
            secret = Path(directory) / "prior-path.bin"
            secret.write_bytes(b"do-not-read-the-prior-path")
            manifest["priorReportPath"] = str(secret)
            prior_digest = hashlib.sha256(secret.read_bytes()).hexdigest()
            body = pass3.report_from_manifest(manifest)
            reference_digest = hashlib.sha256(reference.read_bytes()).hexdigest()
        _assert_honest(self, body)
        self.assertIs(body["priorAgrees"], False)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.25)
        self.assertEqual(body["referenceSha256"], reference_digest)
        self.assertIs(body["measuredPass"], False)
        rendered = pass3.dump(body)
        self.assertNotIn("9.5", rendered)
        self.assertNotIn(prior_digest, rendered)
        self.assertNotIn(str(secret), rendered)
        self.assertIn("were not used", body["uncertainty"])
        self.assertIn("priorReportPath", body["refusedClaims"])

    def test_a_prior_agreement_does_not_copy_a_measured_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, reference, zeus = _manifest(Path(directory), [
                _pair(1, "target-bounds", 144000, 168000),
            ])
            first = pass3.report_from_manifest(manifest)
            manifest["priorReport"] = {
                "referenceSha256": hashlib.sha256(reference.read_bytes()).hexdigest(),
                "zeusSha256": hashlib.sha256(zeus.read_bytes()).hexdigest(),
                "deltas": first["deltas"],
                "matched": True,
                "measuredPass": "PASS",
                "tipExact": "PASS",
                "softDigests": "published",
            }
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertIs(body["priorAgrees"], True)
        self.assertEqual(body["deltas"][0]["deltaSeconds"], 0.5)
        self.assertIs(body["measuredPass"], False)
        self.assertEqual(body["f38"]["status"], "unmeasured")
        self.assertIn("matches this pass", body["uncertainty"])

    def test_a_duplicate_named_beat_is_not_a_measurement(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "sampleRate": 48000,
                "reference": [
                    {"beatID": "landing", "onsetSamples": 48000},
                    {"beatID": "landing", "onsetSamples": 432000},
                ],
                "zeus": [{"beatID": "landing", "onsetSamples": 60000}],
            }])
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["deltas"], [])
        self.assertGreaterEqual(body["missingBeats"], 1)
        self.assertIs(body["measuredPass"], False)

    def test_a_missing_onset_is_not_filled_with_zero(self):
        with tempfile.TemporaryDirectory() as directory:
            manifest, _reference, _zeus = _manifest(Path(directory), [{
                "index": 1,
                "sampleRate": 48000,
                "reference": [{"beatID": "stroke-completion", "onsetSamples": 48000}],
                "zeus": [{"beatID": "stroke-completion", "onsetSamples": True}],
            }])
            body = pass3.report_from_manifest(manifest)
        _assert_honest(self, body)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["studyVerdict"], "unmeasured")
        self.assertEqual(body["distribution"]["sampleCount"], 0)
        self.assertIs(body["measuredPass"], False)

    def test_a_file_inside_the_checkout_is_not_scored(self):
        body = pass3.report_from_manifest({
            "suppliedBy": "tony",
            "authorized": True,
            "recordingsAttested": True,
            "systemAudioConsent": True,
            "referenceRecording": {
                "path": str(ROOT / "qa/beat-compare/pass3.py"),
                "authorizedBy": "tony",
                "supplied": True,
            },
            "zeusRecording": {
                "path": str(pass3.POSTURE_PATH),
                "authorizedBy": "tony",
                "supplied": True,
            },
            "takes": [_pair(1, "landing", 48000, 48000)],
        })
        _assert_honest(self, body)
        self.assertTrue(body["uncertainty"].startswith("A file inside this checkout is not an authorized recording."))
        self.assertNotIn("referenceSha256", body)
        self.assertEqual(body["deltas"], [])
        self.assertIs(body["measuredPass"], False)

    def test_a_symlink_and_an_empty_file_are_not_recordings(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "real.bin"
            link = root / "link.bin"
            target.write_bytes(b"recording")
            link.symlink_to(target)
            other = root / "zeus.bin"
            other.write_bytes(b"zeus")
            linked = pass3.report_from_manifest({
                "suppliedBy": "tony",
                "authorized": True,
                "recordingsAttested": True,
                "systemAudioConsent": True,
                "referenceRecording": {"path": str(link), "authorizedBy": "tony", "supplied": True},
                "zeusRecording": {"path": str(other), "authorizedBy": "tony", "supplied": True},
                "takes": [],
            })
            empty = root / "empty.bin"
            empty.write_bytes(b"")
            blank = pass3.report_from_manifest({
                "suppliedBy": "tony",
                "authorized": True,
                "recordingsAttested": True,
                "systemAudioConsent": True,
                "referenceRecording": {"path": str(empty), "authorizedBy": "tony", "supplied": True},
                "zeusRecording": {"path": str(other), "authorizedBy": "tony", "supplied": True},
                "takes": [],
            })
        _assert_honest(self, linked)
        _assert_honest(self, blank)
        self.assertTrue(linked["uncertainty"].startswith("A symlink is not a recording."))
        self.assertTrue(blank["uncertainty"].startswith("An empty file is not a recording."))
        self.assertNotIn("referenceSha256", linked)
        self.assertNotIn("referenceSha256", blank)
        self.assertIs(linked["measuredPass"], False)
        self.assertIs(blank["measuredPass"], False)

    def test_unauthorized_manifest_is_not_read(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            secret = root / "reference.bin"
            secret.write_bytes(b"do-not-hash-this-recording")
            digest = hashlib.sha256(secret.read_bytes()).hexdigest()
            body = pass3.report_from_manifest({
                "suppliedBy": "agent",
                "authorized": True,
                "recordingsAttested": True,
                "systemAudioConsent": True,
                "referenceRecording": {"path": str(secret), "authorizedBy": "tony", "supplied": True},
                "zeusRecording": {"path": str(secret), "authorizedBy": "tony", "supplied": True},
                "tipExact": "PASS",
                "matchedScore": 1,
                "softDigests": "published",
                "pull754": "implemented",
                "measuredPass": "PASS",
                "takes": [_pair(1, "landing", 48000, 48000)],
            })
        _assert_honest(self, body)
        self.assertNotIn(digest, pass3.dump(body))
        self.assertIs(body["recordingsSupplied"], False)
        self.assertEqual(body["deltas"], [])
        self.assertEqual(body["channels"]["systemAudio"], "authorized-not-captured")
        self.assertIs(body["measuredPass"], False)
        self.assertEqual(body["pull754"], "untouched")
        self.assertIn("measuredPass", body["refusedClaims"])
        self.assertIn("pull754", body["refusedClaims"])

    def test_malformed_manifest_does_not_write_a_report(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / "manifest.json"
            output = root / "report.json"
            manifest.write_text('{"suppliedBy": "tony", "suppliedBy": "tony"}', encoding="utf-8")
            completed = subprocess.run(
                [sys.executable, str(ROOT / "qa/beat-compare/pass3.py"),
                 "--manifest", str(manifest), "--output", str(output)],
                check=False, capture_output=True, text=True,
            )
            self.assertEqual(completed.returncode, 2)
            self.assertFalse(output.exists())
            self.assertIn("duplicate JSON key", completed.stderr)

    def test_check_posture_command(self):
        completed = subprocess.run(
            [sys.executable, str(ROOT / "qa/beat-compare/pass3.py"), "--check-posture"],
            check=False, capture_output=True, text=True,
        )
        self.assertEqual(completed.returncode, 0, completed.stderr)
        self.assertEqual(completed.stdout, "")

    def test_the_tool_does_not_name_a_capture_program(self):
        text = (ROOT / "qa/beat-compare/pass3.py").read_text(encoding="utf-8")
        for token in ("subprocess", "os.system", "Popen", "screencapture", "ffmpeg", "AVCapture", "AssistantParityStudy"):
            self.assertNotIn(token, text)


if __name__ == "__main__":
    unittest.main()
