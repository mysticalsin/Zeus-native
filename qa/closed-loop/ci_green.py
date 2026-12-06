"""Tip-exact helpers for a CI job receipt.

A receipt is tip-exact when its tested SHA is the checkout under test and its
recorded head is the head under test. Those two SHAs may differ on a pull
request, because the tested revision is the synthetic merge commit.

A digest locks an artifact only at 64 lowercase hex digits. A 16-digit screen
digest is void. These helpers return a block reason, or None when they found
no block. None is not a pass. Callers still have to read the artifacts.
"""

import re

_SHA = re.compile(r"[0-9a-f]{40}\Z")
_DIGEST = re.compile(r"[0-9a-f]{64}\Z")
_PASS_VERDICTS = {"pass", "passed"}


def full_digest(value):
    return isinstance(value, str) and _DIGEST.fullmatch(value) is not None


def _sha(value):
    return isinstance(value, str) and _SHA.fullmatch(value) is not None


def checkout_matches(actual_sha, tested_sha):
    """True only when both sides are full commit ids and they are the same id."""
    return _sha(actual_sha) and actual_sha == tested_sha


def tip_exact(tested_sha, recorded_head, expected_sha, head_sha, actual_sha=None):
    """True when the receipt names this tested revision and this head.

    A short or uppercase id is not this tip, even when both sides share it.
    """
    if not _sha(expected_sha) or not _sha(head_sha):
        return False
    if tested_sha != expected_sha or recorded_head != head_sha:
        return False
    if actual_sha is not None and not checkout_matches(actual_sha, expected_sha):
        return False
    return True


def _block(text):
    # A block reason names what failed. The words pass and passed are not reasons.
    if not isinstance(text, str) or text.strip().lower() in _PASS_VERDICTS or not text.strip():
        raise RuntimeError("tip-exact helper must not invent PASS")
    return text


def void_digest(name, value):
    """A void-digest block, or None when the digest is a full SHA-256."""
    if full_digest(value):
        return None
    return _block(f"soft digest is void: {name}")


def receipt_block(tested_sha, recorded_head, expected_sha, head_sha, checks, digests, actual_sha=None):
    """One block reason, or None when this helper found none.

    None means the helper did not block. It does not mean the job passed.
    """
    if not tip_exact(tested_sha, recorded_head, expected_sha, head_sha, actual_sha):
        return _block("receipt is not tip-exact")
    if not isinstance(checks, dict) or not checks or any(value != "success" for value in checks.values()):
        return _block("job checks are not green")
    if not isinstance(digests, dict) or not digests:
        return _block("artifact digests are missing")
    for name, value in digests.items():
        void = void_digest(name, value)
        if void is not None:
            return void
    return None
