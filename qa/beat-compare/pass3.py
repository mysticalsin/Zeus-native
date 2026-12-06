#!/usr/bin/env python3
"""F38 beat-compare evidence, pass 3.

Pass 3 hashes two recordings Tony already supplied and subtracts sample onsets
that share a named beat id. It does not capture the screen, the microphone, or
system audio. A path string is not an authorized recording. Two files with the
same bytes are not a Zeus and reference pair. Wall-clock seconds are not a beat.
A repeated take index is not a new take.

F38 stays unmeasured on every report. measuredPass stays false. A delta, a
percentile, a cleared preliminary flag, or a caller field is not a measured
pass and not reference parity. matched stays false. There is no match score,
no exact-clone claim, and no tip-exact result.

Soft Digests stay void. Pull #754 is not read or written. The open #953
harness is not imported. Pull #968 and pull #1046 are not updated.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

SCHEMA = 3
EVIDENCE_PASS = 3
POSTURE_PATH = Path(__file__).resolve().parent / "f38-pass3-posture.json"
REPO_ROOT = Path(__file__).resolve().parents[2]
MINIMUM_TAKES = 10

UNMEASURED = "unmeasured"
MEASURED = "measured"
SUPPLIED_BY = "tony"
NOT_AUTHORIZED = "not-authorized"
AUTHORIZED_NOT_CAPTURED = "authorized-not-captured"
NOT_A_DEVICE = "not-a-device"
IDENTICAL = "identical-bytes"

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

CLAIM_KEYS = frozenset({
    "measuredPass",
    "status",
    "verdict",
    "studyVerdict",
    "f38",
    "matched",
    "claimParity",
    "exactClone",
    "tipExact",
    "tipExactPass",
    "parity",
    "pass",
    "result",
    "softDigests",
    "softDigest",
    "softDigestPath",
    "pull754",
    "distribution",
    "deltas",
    "p50Seconds",
    "p95Seconds",
    "worstSeconds",
    "sampleCount",
    "devicePercentile",
    "deviceProven",
    "deviceConditions",
    "osVersion",
    "hardware",
    "priorReportPath",
})
SKIP_WALK = frozenset({"priorReport", "priorReportPath"})

CAPTURE_REFUSED = "This tool does not capture the screen, the microphone, or system audio."
MEASURED_PASS_NOTE = "A measured pass is not recorded."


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
    """The pass-3 report for this checkout, which has no authorized recordings."""
    return _report(
        study_verdict=UNMEASURED,
        recordings_supplied=False,
        preliminary=True,
        deltas=[],
        missing_beats=0,
        rejected=[],
        rejected_takes=[],
        distinct_takes=0,
        channels=_channels(None),
        uncertainty=(
            "No authorized Zeus or reference recording was supplied. "
            "Evidence pass 3 does not score reference parity. "
            + CAPTURE_REFUSED
        ),
        capture_requested=False,
    )


def report_from_manifest(manifest: dict) -> dict:
    if not isinstance(manifest, dict):
        raise ManifestError("manifest must be a JSON object")
    channels = _channels(manifest)
    prior = manifest.get("priorReport") if "priorReport" in manifest else None
    refused, hidden_caller = _refused_claims(manifest)
    if not _is_authorized(manifest):
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            rejected_takes=[],
            distinct_takes=0,
            channels=channels,
            uncertainty="The manifest is not an authorized recording from Tony, so the files were not read.",
            capture_requested=False,
            prior=prior,
            refused=refused,
            hidden_caller=hidden_caller,
        )
    if _is_capture_attempt(manifest):
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            rejected_takes=[],
            distinct_takes=0,
            channels=channels,
            uncertainty="A capture request was refused. The files were not read. Consent is not a recording.",
            capture_requested=True,
            prior=prior,
            refused=refused,
            hidden_caller=hidden_caller,
        )
    if manifest.get("systemAudioConsent") is not True:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            rejected_takes=[],
            distinct_takes=0,
            channels=channels,
            uncertainty="System audio consent was not set, so the takes were not scored. Consent does not start a capture.",
            capture_requested=False,
            prior=prior,
            refused=refused,
            hidden_caller=hidden_caller,
        )
    reference, zeus, problem = _recordings(manifest)
    if problem == IDENTICAL:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=True,
            recordings_distinct=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            rejected_takes=[],
            distinct_takes=0,
            channels=channels,
            uncertainty="The two files have the same bytes, so they are not a Zeus and reference pair. No onset was subtracted.",
            capture_requested=False,
            reference=reference,
            zeus=zeus,
            prior=prior,
            refused=refused,
            hidden_caller=hidden_caller,
        )
    if problem:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            rejected=[],
            rejected_takes=[],
            distinct_takes=0,
            channels=channels,
            uncertainty=problem,
            capture_requested=False,
            prior=prior,
            refused=refused,
            hidden_caller=hidden_caller,
        )
    deltas, missing, rejected, rejected_takes, distinct = _deltas(manifest.get("takes"))
    components, supplied = _uncertainty(manifest)
    paired = [row for row in deltas if row["deltaSeconds"] is not None]
    if not paired:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=True,
            recordings_distinct=True,
            preliminary=True,
            deltas=[],
            missing_beats=max(missing, distinct),
            rejected=rejected,
            rejected_takes=rejected_takes,
            distinct_takes=distinct,
            channels=channels,
            uncertainty=_supplied_note(
                "No paired named beat had a sample onset on both recordings. Wall-clock seconds were not used.",
                supplied,
            ),
            capture_requested=False,
            reference=reference,
            zeus=zeus,
            components=components,
            prior=prior,
            refused=refused,
            hidden_caller=hidden_caller,
        )
    preliminary = distinct < MINIMUM_TAKES or missing != 0
    return _report(
        study_verdict=MEASURED,
        recordings_supplied=True,
        recordings_distinct=True,
        preliminary=preliminary,
        deltas=deltas,
        missing_beats=missing,
        rejected=rejected,
        rejected_takes=rejected_takes,
        distinct_takes=distinct,
        channels=channels,
        uncertainty=_supplied_note(
            "Sample onsets were subtracted by named beat id on evidence pass 3. "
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
        refused=refused,
        hidden_caller=hidden_caller,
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


def _refused_claims(manifest: dict) -> tuple[list[str], bool]:
    named: list[str] = []
    hidden = False

    def walk(value) -> None:
        nonlocal hidden
        if isinstance(value, dict):
            for key, item in value.items():
                if not isinstance(key, str):
                    hidden = True
                    continue
                if "PASS" in key or "score" in key.lower():
                    hidden = True
                elif key in CLAIM_KEYS and key not in named:
                    named.append(key)
                if key in SKIP_WALK:
                    continue
                walk(item)
        elif isinstance(value, list):
            for item in value:
                walk(item)

    walk(manifest)
    return sorted(named), hidden


def _recordings(manifest: dict) -> tuple[dict | None, dict | None, str | None]:
    reference_path, reference_error = _recording_path(manifest.get("referenceRecording"))
    zeus_path, zeus_error = _recording_path(manifest.get("zeusRecording"))
    if reference_error:
        return None, None, reference_error
    if zeus_error:
        return None, None, zeus_error
    if reference_path == zeus_path:
        return None, None, "The reference and Zeus recordings must be two different files."
    reference = _hash_recording(reference_path)
    zeus = _hash_recording(zeus_path)
    if isinstance(reference, str):
        return None, None, reference
    if isinstance(zeus, str):
        return None, None, zeus
    if reference["sha256"] == zeus["sha256"]:
        return reference, zeus, IDENTICAL
    return reference, zeus, None


def _recording_path(value) -> tuple[Path | None, str | None]:
    if not isinstance(value, dict):
        return None, "A path string is not an authorized recording."
    if value.get("authorizedBy") != SUPPLIED_BY or value.get("supplied") is not True:
        return None, "The recording is not authorized, so the file was not read."
    raw = value.get("path")
    if not isinstance(raw, str) or not raw or not Path(raw).is_absolute():
        return None, "A path string is not an authorized recording."
    path = Path(raw)
    try:
        if path.is_symlink():
            return None, "A symlink is not a recording."
        resolved = path.resolve(strict=True)
    except OSError:
        return None, "A path string is not a recording."
    try:
        resolved.relative_to(REPO_ROOT)
        return None, "A file inside this checkout is not an authorized recording."
    except ValueError:
        pass
    if not resolved.is_file():
        return None, "A path string is not a recording."
    return resolved, None


def _hash_recording(path: Path) -> dict | str:
    try:
        digest, size = _hash_file(path)
    except OSError:
        return "The recording could not be read."
    if size <= 0:
        return "An empty file is not a recording."
    return {"sha256": digest, "bytes": size}


def _hash_file(path: Path) -> tuple[str, int]:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
            size += len(block)
    return digest.hexdigest(), size


def _deltas(takes) -> tuple[list[dict], int, list[str], list[int], int]:
    if not isinstance(takes, list):
        return [], 0, [], [], 0
    rows: list[dict] = []
    missing = 0
    rejected: list[str] = []
    rejected_takes: list[int] = []
    seen: set[int] = set()
    for take in takes:
        if not isinstance(take, dict) or not isinstance(take.get("index"), int) or isinstance(take.get("index"), bool):
            missing += 1
            continue
        index = take["index"]
        if index in seen:
            rejected_takes.append(index)
            continue
        seen.add(index)
        rate = _sample_rate(take.get("sampleRate"))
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
            reference_samples = _unique_samples(reference, beat_id)
            zeus_samples = _unique_samples(zeus, beat_id)
            if rate is None or reference_samples is None or zeus_samples is None:
                missing += 1
                rows.append({
                    "beatID": beat_id,
                    "takeIndex": index,
                    "deltaSeconds": None,
                })
            else:
                rows.append({
                    "beatID": beat_id,
                    "takeIndex": index,
                    "deltaSeconds": (zeus_samples - reference_samples) / rate,
                    "referenceOnsetSamples": reference_samples,
                    "zeusOnsetSamples": zeus_samples,
                    "sampleRate": rate,
                })
    return rows, missing, rejected, rejected_takes, len(seen)


def _sample_rate(value) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    if not math.isfinite(value) or value <= 0:
        return None
    return float(value)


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
        annotations.append({"beatID": beat_id, "onsetSamples": item.get("onsetSamples")})
    return annotations


def _unique_samples(annotations: list[dict], beat_id: str) -> int | None:
    matches = [item for item in annotations if item["beatID"] == beat_id]
    if len(matches) != 1:
        return None
    samples = matches[0]["onsetSamples"]
    if isinstance(samples, bool) or not isinstance(samples, int) or samples < 0:
        return None
    return samples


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
            deltas: list[dict], missing_beats: int, rejected: list[str], rejected_takes: list[int],
            distinct_takes: int, channels: dict, uncertainty: str, capture_requested: bool,
            recordings_distinct: bool | None = None,
            reference: dict | None = None, zeus: dict | None = None,
            components: dict | None = None, prior=None,
            refused: list[str] | None = None, hidden_caller: bool = False) -> dict:
    if components is None:
        components = {name: UNMEASURED for name in UNCERTAINTY_NAMES}
    if refused is None:
        refused = []
    report = {
        "schema": SCHEMA,
        "evidencePass": EVIDENCE_PASS,
        "f38": {"id": "F38", "status": UNMEASURED, "evidence": UNMEASURED},
        "studyVerdict": study_verdict,
        "measuredPass": False,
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
        "pull1046Report": "not-updated",
        "namedBeatsOnly": True,
        "sampleOnsetsOnly": True,
        "capturePerformed": False,
        "captureRequested": capture_requested,
        "captureRefused": CAPTURE_REFUSED,
        "consentIsNotARecording": True,
        "channels": channels,
        "systemAudioConsent": channels["systemAudio"],
        "deviceConditions": NOT_A_DEVICE,
        "deviceProven": False,
        "recordingsSupplied": recordings_supplied,
        "distinctTakes": distinct_takes,
        "deltas": deltas,
        "distribution": _distribution(deltas),
        "missingBeats": missing_beats,
        "rejectedBeatIDs": rejected,
        "rejectedTakeIndexes": rejected_takes,
        "refusedClaims": refused,
        "uncertaintyComponents": components,
        "uncertainty": uncertainty,
    }
    if recordings_distinct is not None:
        report["recordingsDistinct"] = recordings_distinct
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
    if refused or hidden_caller:
        report["uncertainty"] += " Caller fields were not used."
    report["uncertainty"] += " " + MEASURED_PASS_NOTE
    return report


def check_posture() -> bool:
    return POSTURE_PATH.read_text(encoding="utf-8") == dump(checkout_report())


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Write F38 beat-compare evidence pass 3. F38 stays unmeasured. This tool does not capture."
    )
    parser.add_argument("--manifest", type=Path, help="Authorized recording manifest. Omit for the checkout posture.")
    parser.add_argument("--output", type=Path, help="Where to write the report. Defaults to stdout.")
    parser.add_argument("--check-posture", action="store_true",
                        help="Exit 0 when qa/beat-compare/f38-pass3-posture.json matches the no-recording report.")
    args = parser.parse_args(argv)
    if args.check_posture and args.manifest is not None:
        print("Pass either --check-posture or --manifest.", file=sys.stderr)
        return 2
    if args.check_posture:
        if check_posture():
            return 0
        print("f38-pass3-posture.json does not match the no-recording report.", file=sys.stderr)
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
