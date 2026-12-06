#!/usr/bin/env python3
"""Beat-compare report for authorized Zeus and reference recordings.

The tool reads a manifest only when one is supplied. It hashes the two
recording files and subtracts onsets that share a beat id. It does not
capture the screen, the microphone, or system audio, and it does not
watch the pictures to invent onsets.

F38 stays ``unmeasured`` on every report this tool writes. A delta list
is not reference parity. ``matched`` stays false. There is no match
score, no exact-clone claim, and no tip-exact PASS.

Soft Digests stay void. Pull #754 is not read or written.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

SCHEMA = 1
POSTURE_PATH = Path(__file__).resolve().parent / "f38-posture.json"
REPO_ROOT = Path(__file__).resolve().parents[2]
MINIMUM_TAKES = 10

UNMEASURED = "unmeasured"
MEASURED = "measured"
SUPPLIED_BY = "tony"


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
    """The report for this checkout, which has no authorized recordings."""
    return _report(
        study_verdict=UNMEASURED,
        recordings_supplied=False,
        preliminary=True,
        deltas=[],
        missing_beats=0,
        uncertainty=(
            "No authorized Zeus or reference recording was supplied. "
            "This checkout does not score reference parity."
        ),
    )


def report_from_manifest(manifest: dict) -> dict:
    if not isinstance(manifest, dict):
        raise ManifestError("manifest must be a JSON object")
    if not _is_authorized(manifest):
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            uncertainty="The manifest is not an authorized recording from Tony, so the files were not read.",
        )
    reference, zeus, problem = _recordings(manifest)
    if problem:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=False,
            preliminary=True,
            deltas=[],
            missing_beats=0,
            uncertainty=problem,
        )
    deltas, missing = _deltas(manifest.get("takes"))
    paired = [row for row in deltas if row["deltaSeconds"] is not None]
    if not paired:
        return _report(
            study_verdict=UNMEASURED,
            recordings_supplied=True,
            preliminary=True,
            deltas=[],
            missing_beats=max(missing, _take_count(manifest.get("takes"))),
            uncertainty="No paired semantic beat was annotated.",
            reference=reference,
            zeus=zeus,
        )
    takes = _take_count(manifest.get("takes"))
    preliminary = takes < MINIMUM_TAKES or missing != 0
    return _report(
        study_verdict=MEASURED,
        recordings_supplied=True,
        preliminary=preliminary,
        deltas=deltas,
        missing_beats=missing,
        uncertainty=(
            "Onsets were subtracted by beat id. One-frame quantization, capture offset, "
            "and output-device latency remain. This report does not claim parity, an exact clone, "
            "or a matched score. F38 stays unmeasured."
        ),
        reference=reference,
        zeus=zeus,
    )


def _is_authorized(manifest: dict) -> bool:
    return (
        manifest.get("suppliedBy") == SUPPLIED_BY
        and manifest.get("authorized") is True
        and manifest.get("recordingsAttested") is True
    )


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
    if not isinstance(value, str) or not value:
        return "A path string is not a recording."
    path = Path(value)
    if not path.is_absolute():
        return "A path string is not a recording."
    try:
        if path.is_symlink():
            return "A symlink is not a recording."
        resolved = path.resolve(strict=True)
    except OSError:
        return "A path string is not a recording."
    if _inside_repo(resolved):
        return "A file inside this checkout is not an authorized recording."
    if not resolved.is_file():
        return "A path string is not a recording."
    try:
        digest, size = _hash_file(resolved)
    except OSError:
        return "The recording could not be read."
    if size <= 0:
        return "An empty file is not a recording."
    return {"path": resolved, "sha256": digest, "bytes": size}


def _inside_repo(path: Path) -> bool:
    try:
        path.relative_to(REPO_ROOT)
    except ValueError:
        return False
    return True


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


def _deltas(takes) -> tuple[list[dict], int]:
    if not isinstance(takes, list):
        return [], 0
    rows: list[dict] = []
    missing = 0
    for take in takes:
        if not isinstance(take, dict) or not isinstance(take.get("index"), int) or isinstance(take.get("index"), bool):
            missing += 1
            continue
        reference = _annotations(take.get("reference"))
        zeus = _annotations(take.get("zeus"))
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
    return rows, missing


def _annotations(value) -> list[dict]:
    if not isinstance(value, list):
        return []
    annotations = []
    for item in value:
        if not isinstance(item, dict):
            continue
        beat_id = item.get("beatID")
        if not isinstance(beat_id, str) or not beat_id:
            continue
        annotations.append({"beatID": beat_id, "onsetSeconds": item.get("onsetSeconds")})
    return annotations


def _unique_onset(annotations: list[dict], beat_id: str) -> float | None:
    matches = [item for item in annotations if item["beatID"] == beat_id]
    if len(matches) != 1:
        return None
    onset = matches[0]["onsetSeconds"]
    if isinstance(onset, bool) or not isinstance(onset, (int, float)):
        return None
    if not math.isfinite(onset):
        return None
    return float(onset)


def _report(*, study_verdict: str, recordings_supplied: bool, preliminary: bool,
            deltas: list[dict], missing_beats: int, uncertainty: str,
            reference: dict | None = None, zeus: dict | None = None) -> dict:
    report = {
        "schema": SCHEMA,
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
        "recordingsSupplied": recordings_supplied,
        "deltas": deltas,
        "missingBeats": missing_beats,
        "uncertainty": uncertainty,
    }
    if reference is not None and zeus is not None:
        report["referenceSha256"] = reference["sha256"]
        report["referenceBytes"] = reference["bytes"]
        report["zeusSha256"] = zeus["sha256"]
        report["zeusBytes"] = zeus["bytes"]
    return report


def _posture_text() -> str:
    return POSTURE_PATH.read_text(encoding="utf-8")


def check_posture() -> bool:
    return _posture_text() == dump(checkout_report())


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Write a beat-compare report. F38 stays unmeasured. Soft Digests stay void."
    )
    parser.add_argument("--manifest", type=Path, help="Authorized recording manifest. Omit for the checkout posture.")
    parser.add_argument("--output", type=Path, help="Where to write the report. Defaults to stdout.")
    parser.add_argument("--check-posture", action="store_true",
                        help="Exit 0 when qa/beat-compare/f38-posture.json matches the no-recording report.")
    args = parser.parse_args(argv)
    if args.check_posture and args.manifest is not None:
        print("Pass either --check-posture or --manifest.", file=sys.stderr)
        return 2
    if args.check_posture:
        if check_posture():
            return 0
        print("f38-posture.json does not match the no-recording report.", file=sys.stderr)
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
