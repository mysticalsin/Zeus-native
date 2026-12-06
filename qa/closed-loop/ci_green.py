"""Tip-exact helpers for a green CI job receipt.

A job is green only when its tested SHA is this checkout, its recorded head is
the head under test, every required check succeeded, and every artifact digest
is 64 lowercase hex digits. A shorter digest is void and is never a lock.
"""

import re

_SHA = re.compile(r"[0-9a-f]{40}\Z")
_DIGEST = re.compile(r"[0-9a-f]{64}\Z")


def full_digest(value):
    return isinstance(value, str) and _DIGEST.fullmatch(value) is not None


def _sha(value):
    return isinstance(value, str) and _SHA.fullmatch(value) is not None


def checkout_matches(actual_sha, tested_sha):
    return _sha(actual_sha) and actual_sha == tested_sha


def tip_exact(tested_sha, recorded_head, expected_sha, head_sha, actual_sha=None):
    if not _sha(expected_sha) or not _sha(head_sha):
        return False
    if tested_sha != expected_sha or recorded_head != head_sha:
        return False
    if actual_sha is not None and not checkout_matches(actual_sha, expected_sha):
        return False
    return True


def job_green(tested_sha, recorded_head, expected_sha, head_sha, checks, digests, actual_sha=None):
    if not tip_exact(tested_sha, recorded_head, expected_sha, head_sha, actual_sha):
        return "receipt is not tip-exact"
    if not isinstance(checks, dict) or not checks or any(value != "success" for value in checks.values()):
        return "job checks are not green"
    if not isinstance(digests, dict) or not digests:
        return "artifact digests are missing"
    for name, value in digests.items():
        if not full_digest(value):
            return f"soft digest is void: {name}"
    return None
