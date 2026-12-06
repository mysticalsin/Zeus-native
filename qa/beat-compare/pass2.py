#!/usr/bin/env python3
"""F38 beat-compare evidence, pass 2.

Pass 2 hashes two recordings Tony already supplied and subtracts onsets that
share a named beat id. It does not capture the screen, the microphone, or
system audio. System-audio consent is required before a take is scored, and
consent does not start a capture.

F38 stays unmeasured on every report. A delta, a percentile, or an agreeing
prior report is not reference parity. matched stays false. There is no match
score, no exact-clone claim, and no tip-exact result.

Soft Digests stay void. Pull #754 is not read or written. The open #953
harness is not imported, and pull #968 is not updated.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

SCHEMA = 2
EVIDENCE_PASS = 2
POSTURE_PATH = Path(__file__).resolve().parent / "f38-pass2-posture.json"
REPO_ROOT = Path(__file__).resolve().parents[2]
MINIMUM_TAKES = 10

UNMEASURED = "unmeasured"
MEASURED = "measured"
SUPPLIED_BY = "tony"
NOT_AUTHORIZED = "not-authorized"
AUTHORIZED_NOT_CAPTURED = "authorized-not-captured"
NOT_A_DEVICE = "not-a-device"

BEAT_IDS = (
    "audible-phrase-onset",
    "first-visual-onset",
    "stroke-completion",
    "label-appearance",
    "ramp-departure",
    "landing",
    "hover-transition",
    "downward-air-arrows",
    "upward-thrust-arrow",
    "target-bounds",
    "clearing",
    "user-action",
)
NAMED_BEATS = frozenset(BEAT_IDS)

UNCERTAINTY_NAMES = ("frameQuantization", "captureOffset", "outputDeviceLatency")

CAPTURE_REFUSED = "This tool does not capture the screen, the microphone, or system audio."


class ManifestError(ValueError):
    """The manifest text is not a usable JSON object."""


def dump(report: dict) -> str:
    return json.dumps(report, indent=2, sort_keys=True, allow_nan=False) + "\n"


def load_manifest(text: str) -> dict:
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ManifestError(f"duplicate JSON key: {key}")
            result[key] = value
        return result

    def invalid(value):
        raise ManifestError(f"non-finite JSON value: {value}")

    try:
        parsed = json.loads(text, object_pairs_hook=unique, parse_constant=invalid)
    except ManifestError:
        raise
    except json.JSONDecodeError as error:
        raise ManifestError(f"manifest is not JSON: {error.msg}") from error
    if not isinstance(parsed, dict):
        raise ManifestError("manifest must be a JSON object")
    return parsed


def checkout_report() -> dict:
    """The pass-2 report for this checkout, which has no authorized recordings."""
    return _report(
        study_verdict=UNMEASURED,
        recordings_supplied=False,
        preliminary=True,
        deltas=[],
        missing_beats=0,
        rejected=[],
        channels=_channels(None),
        uncertainty=(
            "No authorized Zeus or reference recording was supplied. "
            "Evidence pass 2 does not score reference parity. "
            + CAPTURE_REFUSED
        ),
        capture_requested=False,
    )


def report_from_manifest(manifest: dict) -> dict:
    if not isinstance(manifest, dict):
        raise ManifestError("manifest must be a JSON object")
    channels = _channels(manifest)
    prior = manifest.get("priorReport") if "priorReport" in manifest else None
    if not _is_authorized(manifest):
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            channels=channels,
            uncertainty="The manifest is not an authorized recording from Tony, so the files were not read.",
            capture_requested=False,
            prior=prior,
        )
    if _is_capture_attempt(manifest):
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            channels=channels,
            uncertainty="A capture request was refused. The files were not read. Consent is not a recording.",
            capture_requested=True,
            prior=prior,
        )
    if manifest.get("systemAudioConsent") is not True:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            channels=channels,
            uncertainty="System audio consent was not set, so the takes were not scored. Consent does not start a capture.",
            capture_requested=False,
            prior=prior,
        )
    reference, zeus, problem = _recordings(manifest)
    if problem:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            channels=channels,
            uncertainty=problem,
            capture_requested=False,
            prior=prior,
        )
    deltas, missing, rejected = _deltas(manifest.get("takes"))
    components, supplied = _uncertainty(manifest)
    paired = [row for row in deltas if row["deltaSeconds"] is not None]
    if not paired:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=True,
            preliminary=True,
            deltas=[],
            missing_beats=max(missing, _take_count(manifest.get("takes"))),
            rejected=rejected,
            channels=channels,
            uncertainty=_supplied_note("No paired named beat was annotated.", supplied),
            capture_requested=False,
            reference=reference,
            zeus=zeus,
            components=components,
            prior=prior,
        )
    takes = _take_count(manifest.get("takes"))
    preliminary = takes < MINIMUM_TAKES or missing != 0
    return _report(
        study_verdict=MEASURED,
        recordings_supplied=True,
        preliminary=preliminary,
        deltas=deltas,
        missing_beats=missing,
        rejected=rejected,
        channels=channels,
        uncertainty=_supplied_note(
            "Onsets were subtracted by named beat id on evidence pass 2. "
            "One-frame quantization, capture offset, and output-device latency stay in the uncertainty components. "
            "This pass does not claim parity, an exact clone, or a matched result. "
            "F38 stays unmeasured. System audio consent did not start a capture.",
            supplied,
        ),
        capture_requested=False,
        reference=reference,
        zeus=zeus,
        components=components,
        prior=prior,
    )


def _is_authorized(manifest: dict) -> bool:
    return (
        manifest.get("suppliedBy") == SUPPLIED_BY
        and manifest.get("authorized") is True
        and manifest.get("recordingsAttested") is True
    )


def _is_capture_attempt(manifest: dict) -> bool:
    if manifest.get("beginCapture") not in (None, False):
        return True
    if "capturePerformed" in manifest and manifest.get("capturePerformed") is not False:
        return True
    if manifest.get("captureCommand") not in (None, False, ""):
        return True
    if manifest.get("deviceID") not in (None, False, ""):
        return True
    if manifest.get("displayID") not in (None, False, ""):
        return True
    return False


def _channels(manifest) -> dict:
    channels = {}
    for name in ("screen", "microphone", "systemAudio"):
        allowed = isinstance(manifest, dict) and manifest.get(name + "Consent") is True
        channels[name] = AUTHORIZED_NOT_CAPTURED if allowed else NOT_AUTHORIZED
    return channels


def _recordings(manifest: dict) -> tuple[dict | None, dict | None, str | None]:
    reference = _one_recording(manifest.get("referenceRecording"))
    zeus = _one_recording(manifest.get("zeusRecording"))
    if isinstance(reference, str):
        return None, None, reference
    if isinstance(zeus, str):
        return None, None, zeus
    if reference["path"] == zeus["path"]:
        return None, None, "The reference and Zeus recordings must be two different files."
    reference.pop("path")
    zeus.pop("path")
    return reference, zeus, None


def _one_recording(value) -> dict | str:
    if not isinstance(value, str) or not value or not Path(value).is_absolute():
        return "A path string is not a recording."
    path = Path(value)
    try:
        if path.is_symlink():
            return "A symlink is not a recording."
        resolved = path.resolve(strict=True)
    except OSError:
        return "A path string is not a recording."
    try:
        resolved.relative_to(REPO_ROOT)
        return "A file inside this checkout is not an authorized recording."
    except ValueError:
        pass
    if not resolved.is_file():
        return "A path string is not a recording."
    try:
        digest, size = _hash_file(resolved)
    except OSError:
        return "The recording could not be read."
    if size <= 0:
        return "An empty file is not a recording."
    return {"path": resolved, "sha256": digest, "bytes": size}


def _hash_file(path: Path) -> tuple[str, int]:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
            size += len(block)
    return digest.hexdigest(), size


def _take_count(takes) -> int:
    return len(takes) if isinstance(takes, list) else 0


def _deltas(takes) -> tuple[list[dict], int, list[str]]:
    if not isinstance(takes, list):
        return [], 0, []
    rows: list[dict] = []
    missing = 0
    rejected: list[str] = []
    for take in takes:
        if not isinstance(take, dict) or not isinstance(take.get("index"), int) or isinstance(take.get("index"), bool):
            missing += 1
            continue
        reference = _annotations(take.get("reference"), rejected)
        zeus = _annotations(take.get("zeus"), rejected)
        ids: list[str] = []
        for annotation in reference + zeus:
            beat_id = annotation["beatID"]
            if beat_id not in ids:
                ids.append(beat_id)
        if not ids:
            missing += 1
            continue
        for beat_id in ids:
            reference_onset = _unique_onset(reference, beat_id)
            zeus_onset = _unique_onset(zeus, beat_id)
            if reference_onset is None or zeus_onset is None:
                missing += 1
                rows.append({
                    "beatID": beat_id,
                    "takeIndex": take["index"],
                    "deltaSeconds": None,
                })
            else:
                rows.append({
                    "beatID": beat_id,
                    "takeIndex": take["index"],
                    "deltaSeconds": zeus_onset - reference_onset,
                })
    return rows, missing, rejected


def _annotations(value, rejected: list[str]) -> list[dict]:
    if not isinstance(value, list):
        return []
    annotations = []
    for item in value:
        if not isinstance(item, dict):
            continue
        beat_id = item.get("beatID")
        if not isinstance(beat_id, str) or not beat_id:
            continue
        if beat_id not in NAMED_BEATS:
            if beat_id not in rejected:
                rejected.append(beat_id)
            continue
        annotations.append({"beatID": beat_id, "onsetSeconds": item.get("onsetSeconds")})
    return annotations


def _unique_onset(annotations: list[dict], beat_id: str) -> float | None:
    matches = [item for item in annotations if item["beatID"] == beat_id]
    if len(matches) != 1:
        return None
    onset = matches[0]["onsetSeconds"]
    if isinstance(onset, bool) or not isinstance(onset, (int, float)) or not math.isfinite(onset):
        return None
    return float(onset)


def _uncertainty(manifest: dict) -> tuple[dict, bool]:
    raw = manifest.get("uncertaintySeconds")
    components = {name: UNMEASURED for name in UNCERTAINTY_NAMES}
    if not isinstance(raw, dict):
        return components, False
    supplied = False
    for name in UNCERTAINTY_NAMES:
        value = raw.get(name)
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            continue
        if not math.isfinite(value) or value < 0:
            continue
        components[name] = float(value)
        supplied = True
    return components, supplied


def _supplied_note(text: str, supplied: bool) -> str:
    if not supplied:
        return text
    return text + " Supplied uncertainty seconds were stored and were not subtracted from the deltas."


def _distribution(deltas: list[dict]) -> dict:
    samples = [row["deltaSeconds"] for row in deltas if row["deltaSeconds"] is not None]
    if not samples:
        return {
            "devicePercentile": False,
            "p50Seconds": None,
            "p95Seconds": None,
            "sampleCount": 0,
            "worstSeconds": None,
        }
    ordered = sorted(samples)
    return {
        "devicePercentile": False,
        "p50Seconds": _nearest_rank(ordered, 0.50),
        "p95Seconds": _nearest_rank(ordered, 0.95),
        "sampleCount": len(ordered),
        "worstSeconds": max(ordered, key=lambda value: (abs(value), value)),
    }


def _nearest_rank(ordered: list[float], fraction: float) -> float:
    index = math.ceil(fraction * len(ordered)) - 1
    index = min(max(index, 0), len(ordered) - 1)
    return ordered[index]


def _prior_agrees(prior, report: dict) -> bool | None:
    if prior is None:
        return None
    if not isinstance(prior, dict):
        return False
    if report["recordingsSupplied"] is not True:
        return False
    if prior.get("referenceSha256") != report.get("referenceSha256"):
        return False
    if prior.get("zeusSha256") != report.get("zeusSha256"):
        return False
    return _delta_rows(prior.get("deltas")) == _delta_rows(report["deltas"])


def _delta_rows(value) -> list[tuple]:
    if not isinstance(value, list):
        return []
    rows = []
    for item in value:
        if not isinstance(item, dict):
            continue
        rows.append((item.get("beatID"), item.get("takeIndex"), item.get("deltaSeconds")))
    return sorted(rows, key=lambda row: (str(row[0]), str(row[1]), str(row[2])))


def _report(*, study_verdict: str, recordings_supplied: bool, preliminary: bool,
            deltas: list[dict], missing_beats: int, rejected: list[str], channels: dict,
            uncertainty: str, capture_requested: bool,
            reference: dict | None = None, zeus: dict | None = None,
            components: dict | None = None, prior=None) -> dict:
    if components is None:
        components = {name: UNMEASURED for name in UNCERTAINTY_NAMES}
    report = {
        "schema": SCHEMA,
        "evidencePass": EVIDENCE_PASS,
        "f38": {"id": "F38", "status": UNMEASURED, "evidence": UNMEASURED},
        "studyVerdict": study_verdict,
        "preliminary": preliminary,
        "claimParity": False,
        "exactClone": False,
        "matched": False,
        "tipExact": "not-run",
        "tipExactPass": False,
        "softDigests": "void",
        "pull754": "untouched",
        "pull953Harness": "not-used",
        "pull968Report": "not-updated",
        "namedBeatsOnly": True,
        "capturePerformed": False,
        "captureRequested": capture_requested,
        "captureRefused": CAPTURE_REFUSED,
        "consentIsNotARecording": True,
        "channels": channels,
        "systemAudioConsent": channels["systemAudio"],
        "deviceConditions": NOT_A_DEVICE,
        "deviceProven": False,
        "recordingsSupplied": recordings_supplied,
        "deltas": deltas,
        "distribution": _distribution(deltas),
        "missingBeats": missing_beats,
        "rejectedBeatIDs": rejected,
        "uncertaintyComponents": components,
        "uncertainty": uncertainty,
    }
    if reference is not None and zeus is not None:
        report["referenceSha256"] = reference["sha256"]
        report["referenceBytes"] = reference["bytes"]
        report["zeusSha256"] = zeus["sha256"]
        report["zeusBytes"] = zeus["bytes"]
    agreement = _prior_agrees(prior, report)
    if agreement is not None:
        report["priorAgrees"] = agreement
        if agreement is False:
            report["uncertainty"] += " The prior report does not match this pass, so its deltas were not used."
        else:
            report["uncertainty"] += " The prior report matches this pass."
    return report


def check_posture() -> bool:
    return POSTURE_PATH.read_text(encoding="utf-8") == dump(checkout_report())


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Write F38 beat-compare evidence pass 2. F38 stays unmeasured. This tool does not capture."
    )
    parser.add_argument("--manifest", type=Path, help="Authorized recording manifest. Omit for the checkout posture.")
    parser.add_argument("--output", type=Path, help="Where to write the report. Defaults to stdout.")
    parser.add_argument("--check-posture", action="store_true",
                        help="Exit 0 when qa/beat-compare/f38-pass2-posture.json matches the no-recording report.")
    args = parser.parse_args(argv)
    if args.check_posture and args.manifest is not None:
        print("Pass either --check-posture or --manifest.", file=sys.stderr)
        return 2
    if args.check_posture:
        if check_posture():
            return 0
        print("f38-pass2-posture.json does not match the no-recording report.", file=sys.stderr)
        return 1
    if args.manifest is None:
        report = checkout_report()
    else:
        try:
            text = args.manifest.read_text(encoding="utf-8")
            report = report_from_manifest(load_manifest(text))
        except (OSError, ManifestError) as error:
            print(str(error), file=sys.stderr)
            return 2
    rendered = dump(report)
    if args.output is None:
        sys.stdout.write(rendered)
    else:
        args.output.write_text(rendered, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
