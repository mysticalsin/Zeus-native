"""F38 authorized parity capture and beat-compare evidence, pass 3.

This module does not capture the screen, the microphone, or system audio.
It does not prompt for permission and it does not start a recording.
A consent flag is not a recording. A digest without the bytes it names is void.
Onsets are subtracted only when the caller already supplied two files and a
manifest that names a person, grants comparison, and lists the beat ids.

The F38 status of every report is unmeasured. A delta is not a measured pass
and not reference parity. Soft digests stay void. Pull 754 is not this path.
"""

from __future__ import annotations

import hashlib
import stat
from pathlib import Path


EVIDENCE_PASS = 3
F38_STATUS = "unmeasured"
MAX_TAKES = 32
CHANNELS = ("microphone", "screen", "systemAudio")
CAPTURE_ACTIONS = frozenset({"capture", "begin", "record", "screencapture", "start"})
VERDICT_KEYS = frozenset({
    "status",
    "measuredPass",
    "matched",
    "matchScore",
    "claimParity",
    "exactClone",
    "pass",
    "verdict",
    "studyVerdict",
    "f38Status",
    "parity",
    "measured",
})
DIGEST_KEYS = ("zeusSha256", "referenceSha256", "digest")


def _repo_root():
    return Path(__file__).resolve().parents[2]


def _blank(reasons):
    return {
        "capturePerformed": False,
        "channels": {name: "not-authorized" for name in CHANNELS},
        "claimParity": False,
        "completeTakes": 0,
        "deltaSeconds": [],
        "deviceConditions": "not-a-device",
        "devicePercentile": False,
        "deviceProven": False,
        "distribution": None,
        "evidencePass": EVIDENCE_PASS,
        "exactClone": False,
        "f38Status": F38_STATUS,
        "matched": False,
        "measuredPass": False,
        "preliminary": True,
        "reasons": sorted(set(reasons)),
        "referenceSha256": None,
        "rejectedBeatIDs": [],
        "softDigest": "void",
        "studyVerdict": "unmeasured",
        "takeCount": 0,
        "takeHashes": [],
        "tipExact": "not-run",
        "uncertaintySeconds": None,
        "zeusSha256": None,
    }


def _finite(value):
    return type(value) in (int, float) and value == value and value not in (float("inf"), float("-inf"))


def _verdict_present(record):
    return isinstance(record, dict) and any(key in record for key in VERDICT_KEYS)


def _capture_requested(request):
    if request.get("captureRequested") is True or request.get("beginCapture") is True:
        return True
    if request.get("capture") is True:
        return True
    action = request.get("action")
    if isinstance(action, str) and action.strip().lower() in CAPTURE_ACTIONS:
        return True
    channels = request.get("channels")
    if isinstance(channels, dict):
        for value in channels.values():
            if isinstance(value, str) and value.strip().lower() in CAPTURE_ACTIONS:
                return True
    return False


def _digest_named(record):
    if not isinstance(record, dict):
        return False
    for key in DIGEST_KEYS:
        value = record.get(key)
        if isinstance(value, str) and value.strip():
            return True
    soft = record.get("softDigest")
    return isinstance(soft, str) and soft.strip().lower() not in ("", "void")


def _person(manifest):
    name = manifest.get("authorizedBy") if isinstance(manifest, dict) else None
    if not isinstance(name, str):
        return ""
    return name.strip()


def _hash_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _symlink_component(path):
    probe = Path(path.anchor)
    for part in path.parts[1:]:
        probe = probe / part
        if probe.is_symlink():
            return True
    return False


def _classify(raw, repo_root):
    if not isinstance(raw, str) or not raw or raw != raw.strip():
        return "path-not-a-file"
    path = Path(raw)
    if not path.is_absolute():
        return "path-not-absolute"
    if _symlink_component(path):
        return "symlink"
    try:
        info = path.stat()
    except OSError:
        return "path-not-a-file"
    if not stat.S_ISREG(info.st_mode):
        return "path-not-a-file"
    if info.st_size <= 0:
        return "empty-file"
    try:
        path.resolve().relative_to(repo_root.resolve())
    except ValueError:
        return None
    return "inside-checkout"


def _nearest_rank(values, percent):
    ordered = sorted(values)
    count = len(ordered)
    rank = (percent * count + 99) // 100
    if rank < 1:
        rank = 1
    if rank > count:
        rank = count
    return ordered[rank - 1]


def _distribution(deltas):
    if not deltas:
        return None
    return {
        "p50": _nearest_rank(deltas, 50),
        "p95": _nearest_rank(deltas, 95),
        "sampleCount": len(deltas),
        "widest": max(deltas, key=lambda item: (abs(item), item)),
    }


def _beat_ids(manifest):
    raw = manifest.get("beatIDs") if isinstance(manifest, dict) else None
    if not isinstance(raw, list) or not raw:
        return None
    if not all(isinstance(item, str) and item.strip() for item in raw):
        return None
    return [item.strip() for item in raw]


def _take_records(request):
    if "takes" in request:
        takes = request.get("takes")
        if not isinstance(takes, list):
            return None
        return takes
    if request.get("zeusPath") or request.get("referencePath") or request.get("onsets"):
        return [{
            "zeusPath": request.get("zeusPath"),
            "referencePath": request.get("referencePath"),
            "onsets": request.get("onsets"),
            "uncertaintySeconds": request.get("uncertaintySeconds"),
            "zeusSha256": request.get("zeusSha256"),
            "referenceSha256": request.get("referenceSha256"),
        }]
    return []


def _expected_digest(take, manifest, key):
    if isinstance(take, dict) and isinstance(take.get(key), str) and take.get(key).strip():
        return take[key].strip().lower()
    if isinstance(manifest, dict) and isinstance(manifest.get(key), str) and manifest.get(key).strip():
        return manifest[key].strip().lower()
    return None


def _score_take(take, manifest, allowed, repo_root):
    """Hash one supplied pair and return deltas. Never opens a capture device."""
    if not isinstance(take, dict):
        return {"reasons": ["take-not-a-record"], "deltas": [], "rejected": [], "hashed": False}
    reasons = []
    zeus_reason = _classify(take.get("zeusPath"), repo_root)
    ref_reason = _classify(take.get("referencePath"), repo_root)
    if zeus_reason or ref_reason:
        reasons.append(zeus_reason or ref_reason)
        return {"reasons": reasons, "deltas": [], "rejected": [], "hashed": False}
    zeus_path = Path(take["zeusPath"])
    ref_path = Path(take["referencePath"])
    try:
        same = zeus_path.samefile(ref_path)
    except OSError:
        same = zeus_path.resolve() == ref_path.resolve()
    if same:
        return {"reasons": ["recordings-not-distinct"], "deltas": [], "rejected": [], "hashed": False}
    uncertainty = take.get("uncertaintySeconds")
    if uncertainty is not None and (not _finite(uncertainty) or uncertainty < 0):
        return {"reasons": ["uncertainty-refused"], "deltas": [], "rejected": [], "hashed": False}
    zeus_hash = _hash_file(zeus_path)
    ref_hash = _hash_file(ref_path)
    expected_zeus = _expected_digest(take, manifest, "zeusSha256")
    expected_ref = _expected_digest(take, manifest, "referenceSha256")
    if (expected_zeus is not None and expected_zeus != zeus_hash) or (
        expected_ref is not None and expected_ref != ref_hash
    ):
        return {
            "reasons": ["digest-mismatch"],
            "deltas": [],
            "rejected": [],
            "hashed": True,
            "zeusSha256": zeus_hash,
            "referenceSha256": ref_hash,
        }
    onsets = take.get("onsets")
    if onsets is None:
        onsets = []
    if not isinstance(onsets, list):
        return {
            "reasons": ["onsets-not-a-list"],
            "deltas": [],
            "rejected": [],
            "hashed": True,
            "zeusSha256": zeus_hash,
            "referenceSha256": ref_hash,
        }
    deltas = []
    rejected = []
    seen = set()
    reasons = []
    allowed_set = set(allowed)
    for onset in onsets:
        if not isinstance(onset, dict):
            reasons.append("onset-not-a-record")
            continue
        beat_id = onset.get("id")
        if not isinstance(beat_id, str) or not beat_id.strip():
            reasons.append("onset-missing-id")
            continue
        beat_id = beat_id.strip()
        if beat_id not in allowed_set:
            rejected.append(beat_id)
            continue
        if beat_id in seen:
            rejected.append(beat_id)
            reasons.append("duplicate-beat")
            continue
        zeus_seconds = onset.get("zeusSeconds")
        ref_seconds = onset.get("referenceSeconds")
        if not _finite(zeus_seconds) or not _finite(ref_seconds):
            rejected.append(beat_id)
            reasons.append("onset-not-finite")
            continue
        seen.add(beat_id)
        deltas.append(zeus_seconds - ref_seconds)
    if not deltas:
        reasons.append("no-shared-beat")
    return {
        "reasons": reasons,
        "deltas": deltas,
        "rejected": rejected,
        "hashed": True,
        "uncertainty": uncertainty,
        "zeusSha256": zeus_hash,
        "referenceSha256": ref_hash,
    }


def _prior_disagrees(prior, deltas):
    if not isinstance(prior, dict):
        return True
    if prior.get("measuredPass") is True or prior.get("matched") is True:
        return True
    if prior.get("f38Status") not in (None, "unmeasured"):
        return True
    if prior.get("claimParity") is True or prior.get("exactClone") is True:
        return True
    return prior.get("deltaSeconds") != deltas


def report(request=None, repo_root=None):
    """Build one evidence report. F38 stays unmeasured on every result."""
    root = Path(repo_root) if repo_root is not None else _repo_root()
    if request is None:
        request = {}
    if not isinstance(request, dict):
        return _blank(["request-not-a-record"])
    manifest = request.get("manifest") if isinstance(request.get("manifest"), dict) else {}
    if _verdict_present(request) or _verdict_present(manifest):
        return _blank(["verdict-field-refused"])
    if _capture_requested(request):
        return _blank(["capture-refused"])

    takes = _take_records(request)
    if takes is None:
        return _blank(["takes-not-a-list"])
    if len(takes) > MAX_TAKES:
        return _blank(["too-many-takes"])
    named = _digest_named(request) or _digest_named(manifest) or any(
        _digest_named(take) for take in takes if isinstance(take, dict)
    )
    if not takes:
        return _blank(["soft-digest-void"] if named else ["no-recording"])

    if not _person(manifest):
        result = _blank(["person-not-named"])
        result["takeCount"] = len(takes)
        return result
    if manifest.get("comparisonGranted") is not True:
        result = _blank(["comparison-not-granted"])
        result["takeCount"] = len(takes)
        return result
    if manifest.get("systemAudioConsent") is not True:
        result = _blank(["system-audio-consent-withheld"])
        result["takeCount"] = len(takes)
        return result
    allowed = _beat_ids(manifest)
    if allowed is None:
        result = _blank(["empty-beat-list"])
        result["takeCount"] = len(takes)
        return result

    reasons = []
    deltas = []
    rejected = []
    hashes = []
    uncertainties = []
    complete = 0
    for take in takes:
        scored = _score_take(take, manifest, allowed, root)
        reasons.extend(scored["reasons"])
        rejected.extend(scored["rejected"])
        if scored.get("hashed"):
            hashes.append({
                "referenceSha256": scored["referenceSha256"],
                "zeusSha256": scored["zeusSha256"],
            })
        if scored["deltas"]:
            complete += 1
            deltas.extend(scored["deltas"])
            uncertainties.append(scored.get("uncertainty"))
    if "priorReport" in request and _prior_disagrees(request.get("priorReport"), deltas):
        reasons.append("prior-report-ignored")
    result = _blank(reasons)
    result["takeCount"] = len(takes)
    result["completeTakes"] = complete
    result["deltaSeconds"] = deltas
    result["rejectedBeatIDs"] = rejected
    result["takeHashes"] = hashes
    result["distribution"] = _distribution(deltas)
    result["preliminary"] = complete < 10
    if deltas:
        result["studyVerdict"] = "measured"
    if len(uncertainties) == 1:
        result["uncertaintySeconds"] = uncertainties[0]
    elif uncertainties:
        result["uncertaintySeconds"] = uncertainties
    if len(hashes) == 1:
        result["zeusSha256"] = hashes[0]["zeusSha256"]
        result["referenceSha256"] = hashes[0]["referenceSha256"]
    return result


def checkout_posture(repo_root=None):
    """The report for this checkout: no authorized recording is present."""
    return report({}, repo_root=repo_root)
