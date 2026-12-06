#!/usr/bin/env python3
"""Tip-exact Canopy and HeyClicky feature-proof lane.

Compiles the production sources with a small twin, runs them, and writes a matrix.
A Linux pass is an executed case with evidence. A Mac-only row stays pending.
A full SHA-256 digest locks the canonical body. A 16-digit screen digest is not a lock.

    python3 qa/feature-proof/runner.py --output /tmp/zeus-feature-proof-NEW

Exit 0 when every Linux case passed. Exit 1 when a case, the digest, or a twin failed.
Exit 2 when the tree is dirty, the output path already exists, or git cannot name the tip.
"""

import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = 1
HEX40 = set("0123456789abcdef")
SECRET = ("sk-", "api_key", "api-key", "bearer ")

LINUX_CASES = (
    "canopy.connect-over-clear",
    "canopy.connect-refused-over-protected",
    "canopy.levels-then-disconnect-blocks-levels",
    "canopy.levels-same-id-only",
    "canopy.blank-id-refused",
    "canopy.empty-session-keeps-levels",
    "canopy.zero-width-id-kept",
    "canopy.presence-cue-maps-levels",
    "heyclicky.hold-begins-listening",
    "heyclicky.release-processes-then-speaks",
    "heyclicky.spoil-cancels-without-submit",
    "heyclicky.second-keydown-does-not-start-another-generation",
    "heyclicky.late-generation-dropped",
    "heyclicky.escape-interrupts-speech",
    "heyclicky.hold-timeout-finishes-listening",
    "heyclicky.barge-in-stops-output",
)

PENDING_MAC = (
    ("canopy.notch.pixels", "canopy", "TopBar and Notch do not call CanopySlot.offer, so no pixel was checked."),
    ("canopy.bluetooth.live", "canopy", "No Bluetooth radio, permission prompt, or live earbud was used."),
    ("heyclicky.overlay.ring", "heyclicky", "The ink overlay and ring placement run in scripts/pointing-selftest.sh on a Mac."),
    ("heyclicky.capture", "heyclicky", "Screen capture stays on the Mac self-test. This lane does not capture."),
    ("heyclicky.ax-target", "heyclicky", "The Accessibility probe runs in the Mac self-test, not here."),
    ("heyclicky.device-receipt", "heyclicky", "scripts/pointing-selftest.sh writes the device receipt. It is pending on Toto."),
)

NOT_EXECUTED = (
    ("other.dictation", "other", "This lane does not run dictation insertion."),
    ("other.scribe", "other", "This lane does not run Scribe mute or meeting capture."),
    ("other.polyglot", "other", "This lane does not run live or portable captions."),
    ("other.recordly", "other", "This lane does not run Recordly capture or export."),
)

TWINS = {
    "canopy": [
        "Sources/ZeusCore/Earbuds/EarbudsBattery.swift",
        "Sources/ZeusCore/Earbuds/EarbudsCuePolicy.swift",
        "Sources/ZeusCore/Earbuds/EarbudsCuePolicyBox.swift",
        "Sources/ZeusCore/Earbuds/EarbudsPresence.swift",
        "Sources/ZeusCore/Earbuds/CanopySlot.swift",
        "Sources/Zeus/TopBar/CanopyNotchOffer.swift",
        "qa/feature-proof/twins/CanopyTwin.swift",
    ],
    # PointingSession admits a PointerGuidePlan. That file names CompanionFlight,
    # CompanionPointingLabel, and HitRect, so the twin compiles those production
    # sources too. Linux has no CoreGraphics module; compile_and_run supplies the
    # same Foundation reexport the portable harness uses, and does not vendor one.
    "heyclicky": [
        "Sources/ZeusCore/Shortcut.swift",
        "Sources/ZeusCore/KeyFacts.swift",
        "Sources/ZeusCore/BuddyVisibility.swift",
        "Sources/ZeusCore/Present/CompanionMotionBox.swift",
        "Sources/ZeusCore/Present/CoordinateMapper.swift",
        "Sources/ZeusCore/Present/CompanionMotion.swift",
        "Sources/ZeusCore/Present/CompanionPointing.swift",
        "Sources/ZeusCore/Pointing/PointerGuidePlan.swift",
        "Sources/ZeusCore/Pointing/PointingKeyGesture.swift",
        "Sources/ZeusCore/Pointing/PointingSession.swift",
        "qa/feature-proof/twins/HeyClickyTwin.swift",
    ],
}


class ProofError(Exception):
    def __init__(self, code, message):
        self.code = code
        super().__init__(message)


def canonical(body):
    return json.dumps(body, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def lock(body):
    document = dict(body)
    document["digest"] = hashlib.sha256(canonical(body)).hexdigest()
    return document


def verify(document):
    if not isinstance(document, dict):
        return False
    digest = document.get("digest")
    if not isinstance(digest, str) or len(digest) != 64 or any(char not in HEX40 for char in digest):
        return False
    body = {key: value for key, value in document.items() if key != "digest"}
    return hashlib.sha256(canonical(body)).hexdigest() == digest


def notch_wired(root=ROOT):
    roots = [root / "Sources/Zeus/TopBar", root / "Sources/Zeus/Notch"]
    for directory in roots:
        if not directory.is_dir():
            continue
        for path in directory.rglob("*.swift"):
            if "CanopySlot.offer" in path.read_text(encoding="utf-8"):
                return True
    return False


def ensure_new_output(path):
    if path.exists() or path.is_symlink():
        raise ProofError(2, f"output already exists: {path}")
    if path.parent.exists() and not path.parent.is_dir():
        raise ProofError(2, f"output parent is not a directory: {path.parent}")


def require_clean(porcelain):
    if porcelain.strip():
        raise ProofError(2, "working tree is dirty; a tip-exact proof needs a clean checkout")


def require_sha(name, value):
    if not isinstance(value, str) or len(value) != 40 or any(char not in HEX40 for char in value):
        raise ProofError(2, f"{name} is not a 40-digit git id")


def _problem(problems, text):
    problems.append(text)


def _case_map(payload, problems, surface):
    if not isinstance(payload, dict):
        _problem(problems, f"{surface}: twin output is not an object")
        return {}
    if payload.get("surface") != surface:
        _problem(problems, f"{surface}: twin named {payload.get('surface')!r}")
    cases = payload.get("cases")
    if not isinstance(cases, list):
        _problem(problems, f"{surface}: cases missing")
        return {}
    found = {}
    for case in cases:
        if not isinstance(case, dict) or not isinstance(case.get("id"), str):
            _problem(problems, f"{surface}: a case has no id")
            continue
        if case["id"] in found:
            _problem(problems, f"{case['id']}: listed twice")
        found[case["id"]] = case
    return found


def judge(payloads, exits, *, notch_wired_now):
    """Return (rows, problems). Rows are sorted by id. Problems empty means the Linux cases passed."""
    problems = []
    rows = []
    pending_ids = {item[0] for item in PENDING_MAC}
    idle_ids = {item[0] for item in NOT_EXECUTED}
    by_surface = {}
    for surface in ("canopy", "heyclicky"):
        payload = payloads.get(surface)
        by_surface[surface] = _case_map(payload, problems, surface)
        if exits.get(surface) not in (0, None) and isinstance(payload, dict) and payload.get("ok") is True:
            _problem(problems, f"{surface}: process exit {exits.get(surface)} disagreed with ok")
        if payload is None:
            _problem(problems, f"{surface}: twin did not run")

    for case_id in LINUX_CASES:
        surface = case_id.split(".", 1)[0]
        case = by_surface.get(surface, {}).get(case_id)
        if case is None:
            rows.append({"id": case_id, "surface": surface, "status": "fail", "evidence": "missing"})
            _problem(problems, f"{case_id}: missing")
            continue
        evidence = case.get("evidence")
        ok = case.get("ok") is True
        if not isinstance(evidence, str) or not evidence.strip():
            rows.append({"id": case_id, "surface": surface, "status": "fail", "evidence": "no evidence"})
            _problem(problems, f"{case_id}: passed with no evidence" if ok else f"{case_id}: failed with no evidence")
            continue
        if len(evidence) > 200:
            rows.append({"id": case_id, "surface": surface, "status": "fail", "evidence": "evidence too long"})
            _problem(problems, f"{case_id}: evidence longer than 200 characters")
            continue
        lowered = evidence.lower()
        if any(token in lowered for token in SECRET):
            rows.append({"id": case_id, "surface": surface, "status": "fail", "evidence": "secret-shaped evidence"})
            _problem(problems, f"{case_id}: evidence looks like a credential")
            continue
        if ok:
            rows.append({"id": case_id, "surface": surface, "status": "pass", "evidence": evidence})
        else:
            rows.append({"id": case_id, "surface": surface, "status": "fail", "evidence": evidence})
            _problem(problems, f"{case_id}: failed ({evidence})")

    for surface, found in by_surface.items():
        for case_id in found:
            if case_id in LINUX_CASES:
                continue
            if case_id in pending_ids or case_id in idle_ids:
                _problem(problems, f"{case_id}: a Linux twin certified a held-out row")
            else:
                _problem(problems, f"{case_id}: unknown case")

    if notch_wired_now:
        pixels = (
            "canopy.notch.pixels",
            "canopy",
            "A notch call to CanopySlot.offer exists. This lane still has no pixel receipt, so the row is not a pass.",
        )
        pending = tuple(pixels if item[0] == "canopy.notch.pixels" else item for item in PENDING_MAC)
    else:
        pending = PENDING_MAC
    for case_id, surface, evidence in pending:
        rows.append({"id": case_id, "surface": surface, "status": "pending-mac", "evidence": evidence})
    for case_id, surface, evidence in NOT_EXECUTED:
        rows.append({"id": case_id, "surface": surface, "status": "not-executed", "evidence": evidence})

    rows.sort(key=lambda row: row["id"])
    return rows, problems


def git_text(root, *args):
    try:
        return subprocess.check_output(["git", "-C", str(root), *args], text=True).strip()
    except (subprocess.CalledProcessError, FileNotFoundError) as error:
        raise ProofError(2, f"git {' '.join(args)} failed: {error}") from error


# Linux Foundation already provides CGPoint, CGSize, and CGRect. This text only
# supplies the CoreGraphics import name. It is not Apple's CoreGraphics.
LINUX_COREGRAPHICS_SOURCE = "@_exported import Foundation\n"


def linux_coregraphics_flags(destination):
    """Compile a Linux-only CoreGraphics import shim. Darwin uses the system module."""
    if not sys.platform.startswith("linux"):
        return []
    module_dir = destination / "linux-coregraphics"
    module_dir.mkdir()
    source = module_dir / "FoundationGeometry.swift"
    source.write_text(LINUX_COREGRAPHICS_SOURCE, encoding="utf-8")
    log_path = destination / "linux-coregraphics-swiftc.log"
    command = [
        "swiftc", "-parse-as-library", "-emit-module", "-module-name", "CoreGraphics",
        "-emit-module-path", str(module_dir / "CoreGraphics.swiftmodule"), str(source),
    ]
    with log_path.open("w", encoding="utf-8") as handle:
        completed = subprocess.run(command, cwd=destination, stdout=handle, stderr=subprocess.STDOUT, text=True)
    if completed.returncode != 0:
        raise ProofError(1, "linux CoreGraphics import shim failed to compile")
    return ["-I", str(module_dir)]


def compile_and_run(surface, sources, destination, root=ROOT, extra_flags=()):
    binary = destination / surface
    log_path = destination / f"{surface}-swiftc.log"
    command = ["swiftc", *extra_flags, "-o", str(binary), *[str(root / path) for path in sources]]
    with log_path.open("w", encoding="utf-8") as handle:
        completed = subprocess.run(command, cwd=root, stdout=handle, stderr=subprocess.STDOUT, text=True)
    if completed.returncode != 0:
        return None, completed.returncode
    ran = subprocess.run([str(binary)], cwd=root, capture_output=True, text=True)
    (destination / f"{surface}-stdout.json").write_text(ran.stdout, encoding="utf-8")
    if ran.stderr:
        (destination / f"{surface}-stderr.txt").write_text(ran.stderr, encoding="utf-8")
    try:
        payload = json.loads(ran.stdout) if ran.stdout else None
    except json.JSONDecodeError:
        payload = None
    return payload, ran.returncode


def render_markdown(document, problems):
    lines = [
        "# Canopy and HeyClicky feature-proof matrix",
        "",
        f"Tip `{document['tip']}`",
        f"Tree `{document['tree']}`",
        f"Digest `{document['digest']}`",
        "",
        "| id | status | evidence |",
        "| --- | --- | --- |",
    ]
    for row in document["rows"]:
        lines.append(f"| `{row['id']}` | {row['status']} | {row['evidence']} |")
    lines.append("")
    if problems:
        lines.append("Problems:")
        lines.extend(f"- {problem}" for problem in problems)
    else:
        lines.append("Linux cases passed. Pending Mac rows are not passes. Not-executed rows are not passes.")
    lines.append("")
    return "\n".join(lines)


def run(output, root=ROOT):
    ensure_new_output(output)
    require_clean(git_text(root, "status", "--porcelain"))
    tip = git_text(root, "rev-parse", "HEAD")
    tree = git_text(root, "rev-parse", "HEAD^{tree}")
    require_sha("tip", tip)
    require_sha("tree", tree)
    if shutil.which("swiftc") is None:
        raise ProofError(2, "swiftc is not on PATH")
    output.mkdir(parents=True)
    payloads = {}
    exits = {}
    extra_flags = linux_coregraphics_flags(output)
    for surface, sources in TWINS.items():
        payload, code = compile_and_run(surface, sources, output, root, extra_flags)
        payloads[surface] = payload
        exits[surface] = code
    rows, problems = judge(payloads, exits, notch_wired_now=notch_wired(root))
    body = {"schema": SCHEMA, "tip": tip, "tree": tree, "rows": rows}
    document = lock(body)
    if not verify(document):
        problems.append("digest did not verify")
    matrix = output / "matrix.json"
    matrix.write_text(json.dumps(document, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    (output / "matrix.md").write_text(render_markdown(document, problems), encoding="utf-8")
    print(f"tip: {tip}")
    print(f"tree: {tree}")
    print(f"digest: {document['digest']}")
    print(f"matrix: {matrix}")
    passed = sum(1 for row in rows if row["status"] == "pass")
    pending = sum(1 for row in rows if row["status"] == "pending-mac")
    print(f"linux pass: {passed}    pending mac: {pending}    problems: {len(problems)}")
    if problems:
        for problem in problems:
            print(f"  - {problem}")
        return 1
    return 0


def main(argv):
    if "--output" not in argv or argv.index("--output") + 1 >= len(argv):
        print(__doc__)
        return 64
    output = Path(argv[argv.index("--output") + 1])
    if not output.is_absolute():
        output = Path.cwd() / output
    try:
        return run(output)
    except ProofError as error:
        print(f"feature-proof: {error}", file=sys.stderr)
        return error.code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
