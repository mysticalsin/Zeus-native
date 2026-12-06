#!/usr/bin/env python3
"""Authorized parity-capture evidence in front of the beat-compare report.

This tool does not capture the screen, the microphone, or system audio.
A consent flag is not a recording. A request to begin capture is refused
and the named files are not read.

When Tony supplies two recordings and does not ask this tool to capture,
annotations are limited to the named beats and qa/beat-compare/report.py
hashes the files and subtracts onsets. F38 stays unmeasured. Soft Digests
stay void. Pull #754 is not read or written. The open #953 harness is not
imported.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import sys
from pathlib import Path

SCHEMA = 1
POSTURE_PATH = Path(__file__).resolve().parent / "f38-capture-posture.json"
REPORT_PATH = Path(__file__).resolve().parents[1] / "beat-compare" / "report.py"
BEAT_COMPARE_MODULE = "qa/beat-compare/report.py"

BEAT_IDS = frozenset({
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
})

CAPTURE_REFUSED = "This tool does not capture the screen, the microphone, or system audio."
CHECKOUT_UNCERTAINTY = (
    "No authorized capture was performed and no recording was supplied. "
    "This checkout does not score reference parity."
)
REFUSAL_UNCERTAINTY = (
    "A capture request was refused. Consent is not a recording, and the files were not read."
)


def _load_report():
    spec = importlib.util.spec_from_file_location("beat_compare_report", REPORT_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


report = _load_report()


def dump(evidence: dict) -> str:
    return json.dumps(evidence, indent=2, sort_keys=True, allow_nan=False) + "\n"


def _channels(request) -> dict:
    channels = {}
    for name in ("screen", "microphone", "systemAudio"):
        allowed = isinstance(request, dict) and request.get(name + "Consent") is True
        channels[name] = "authorized-not-captured" if allowed else "not-authorized"
    return channels


def _is_capture_attempt(request: dict) -> bool:
    if request.get("beginCapture") not in (None, False):
        return True
    if "capturePerformed" in request and request.get("capturePerformed") is not False:
        return True
    if request.get("captureCommand") not in (None, False, ""):
        return True
    if request.get("deviceID") not in (None, False, ""):
        return True
    if request.get("displayID") not in (None, False, ""):
        return True
    return False


def _filter_takes(takes):
    rejected = []
    if not isinstance(takes, list):
        return takes, rejected
    filtered = []
    for take in takes:
        if not isinstance(take, dict):
            filtered.append(take)
            continue
        updated = dict(take)
        for side in ("reference", "zeus"):
            annotations = take.get(side)
            if not isinstance(annotations, list):
                continue
            kept = []
            for item in annotations:
                beat_id = item.get("beatID") if isinstance(item, dict) else None
                if isinstance(beat_id, str) and beat_id and beat_id not in BEAT_IDS:
                    if beat_id not in rejected:
                        rejected.append(beat_id)
                    continue
                kept.append(item)
            updated[side] = kept
        filtered.append(updated)
    return filtered, rejected


def _evidence(*, channels, beat_compare, rejected, uncertainty, capture_requested) -> dict:
    body = {
        "schema": SCHEMA,
        "f38": {"id": "F38", "status": "unmeasured", "evidence": "unmeasured"},
        "capturePerformed": False,
        "captureRequested": capture_requested,
        "captureRefused": CAPTURE_REFUSED,
        "channels": channels,
        "consentIsNotARecording": True,
        "studyVerdict": beat_compare["studyVerdict"],
        "preliminary": beat_compare["preliminary"],
        "recordingsSupplied": beat_compare["recordingsSupplied"],
        "deltas": beat_compare["deltas"],
        "missingBeats": beat_compare["missingBeats"],
        "claimParity": False,
        "exactClone": False,
        "matched": False,
        "tipExact": "not-run",
        "tipExactPass": False,
        "softDigests": "void",
        "pull754": "untouched",
        "pull953Harness": "not-used",
        "beatCompareModule": BEAT_COMPARE_MODULE,
        "rejectedBeatIDs": rejected,
        "beatCompare": beat_compare,
        "uncertainty": uncertainty,
    }
    for key in ("referenceSha256", "referenceBytes", "zeusSha256", "zeusBytes"):
        if key in beat_compare:
            body[key] = beat_compare[key]
    return body


def checkout_evidence() -> dict:
    """The evidence for this checkout, which has no capture and no recording."""
    return _evidence(
        channels=_channels(None),
        beat_compare=report.checkout_report(),
        rejected=[],
        uncertainty=CHECKOUT_UNCERTAINTY,
        capture_requested=False,
    )


def evidence_from_request(request: dict) -> dict:
    if not isinstance(request, dict):
        raise report.ManifestError("request must be a JSON object")
    channels = _channels(request)
    if _is_capture_attempt(request):
        compared = report.checkout_report()
        compared["uncertainty"] = REFUSAL_UNCERTAINTY
        return _evidence(
            channels=channels,
            beat_compare=compared,
            rejected=[],
            uncertainty=REFUSAL_UNCERTAINTY,
            capture_requested=True,
        )
    filtered = {
        "suppliedBy": request.get("suppliedBy"),
        "authorized": request.get("authorized"),
        "recordingsAttested": request.get("recordingsAttested"),
        "referenceRecording": request.get("referenceRecording"),
        "zeusRecording": request.get("zeusRecording"),
    }
    takes, rejected = _filter_takes(request.get("takes"))
    if "takes" in request:
        filtered["takes"] = takes
    compared = report.report_from_manifest(filtered)
    uncertainty = compared["uncertainty"]
    if compared["recordingsSupplied"]:
        uncertainty = uncertainty + " The files were supplied. This tool did not capture them."
    return _evidence(
        channels=channels,
        beat_compare=compared,
        rejected=rejected,
        uncertainty=uncertainty,
        capture_requested=False,
    )


def check_posture() -> bool:
    return POSTURE_PATH.read_text(encoding="utf-8") == dump(checkout_evidence())


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Write parity-capture evidence. F38 stays unmeasured. This tool does not capture."
    )
    parser.add_argument("--request", type=Path, help="Authorized capture or recording request. Omit for the checkout evidence.")
    parser.add_argument("--output", type=Path, help="Where to write the evidence. Defaults to stdout.")
    parser.add_argument("--check-posture", action="store_true",
                        help="Exit 0 when qa/parity-capture/f38-capture-posture.json matches the no-capture evidence.")
    args = parser.parse_args(argv)
    if args.check_posture and args.request is not None:
        print("Pass either --check-posture or --request.", file=sys.stderr)
        return 2
    if args.check_posture:
        if check_posture():
            return 0
        print("f38-capture-posture.json does not match the no-capture evidence.", file=sys.stderr)
        return 1
    if args.request is None:
        body = checkout_evidence()
    else:
        try:
            text = args.request.read_text(encoding="utf-8")
            body = evidence_from_request(report.load_manifest(text))
        except (OSError, report.ManifestError) as error:
            print(str(error), file=sys.stderr)
            return 2
    rendered = dump(body)
    if args.output is None:
        sys.stdout.write(rendered)
    else:
        args.output.write_text(rendered, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
