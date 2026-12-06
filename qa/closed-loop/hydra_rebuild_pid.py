#!/usr/bin/env python3
"""Pid rule for a Zeus smoke run after Toto rebuilds a Hydra merge.

The process that was already running is a different image. macOS keeps that
image mapped until the process exits, so a path string can name the new file
while the old pid is still the pre-rebuild binary. Smoke evidence has to name
a pid that was not in the pre-rebuild set, that started after the rebuild
finished, and whose image id is the rebuilt executable's image id.

This module only reads JSON records and compares them. It does not sign,
strip, copy, install, or launch Zeus. A display of an existing signature is
recorded by the operator before these records are written; see
docs/HYDRA-REBUILD-SMOKE.md.

    python3 -I qa/closed-loop/hydra_rebuild_pid.py path-check \
        --executable <scratch>/build/Zeus.app/Contents/MacOS/Zeus --live before.json
    python3 -I qa/closed-loop/hydra_rebuild_pid.py admit \
        --before before.json --after after.json --rebuild rebuild.json --tip <40-hex>

Exit 0 when the rule holds, 2 when a record is well formed and the rule
refuses it, 64 when the record itself is unusable. Stdout on success is
`path-clear` or `admitted pid=<n> tip=<sha>`. That line is the pid rule for
the recorded rebuild. It is not a verdict that the tip passed.
"""
import argparse
import json
import math
import re
import sys
from pathlib import Path

EXEC_TAIL = "/Zeus.app/Contents/MacOS/Zeus"
INSTALLED_PREFIX = "/Applications/"
TIP = re.compile(r"[0-9a-f]{40}\Z")
CDHASH = re.compile(r"cdhash:[0-9a-f]{40}\Z|cdhash:[0-9a-f]{64}\Z")
SHA256 = re.compile(r"sha256:[0-9a-f]{64}\Z")
INODE = re.compile(r"inode:[0-9]{1,20}:[0-9]{1,20}\Z")
PROCESS_KEYS = {"pid", "executable", "image_id", "alive", "started_at"}
REBUILD_KEYS = {"kind", "tip", "executable", "image_id", "finished_at"}
BEFORE_KEYS = {"processes"}
MAX_RECORD_BYTES = 64 * 1024
MAX_PROCESSES = 64
MAX_PID = 2**31 - 1
MAX_TIME = 4_102_444_800  # 2100-01-01T00:00:00Z


class RecordError(ValueError):
    """The JSON record is missing, oversized, or the wrong shape."""


class Refusal(Exception):
    """The record is readable and the pid or path rule rejects it."""

    def __init__(self, reason):
        super().__init__(reason)
        self.reason = reason


def lexical_executable(path, *, scratch):
    if type(path) is not str or len(path) > 1024 or not path.startswith("/"):
        raise RecordError("executable path is not absolute")
    if "\x00" in path:
        raise RecordError("executable path is not absolute")
    parts = path.split("/")
    if any(part in ("", ".", "..") for part in parts[1:]):
        raise RecordError("executable path is not canonical")
    if not path.endswith(EXEC_TAIL):
        raise RecordError("executable is not Zeus.app/Contents/MacOS/Zeus")
    if scratch and (path.startswith(INSTALLED_PREFIX) or path == "/Applications" + EXEC_TAIL):
        raise Refusal("the installed /Applications copy is outside this harness")
    return path


def image_scheme(image_id):
    if type(image_id) is not str or ":" not in image_id:
        raise RecordError("image id is missing a scheme")
    if CDHASH.fullmatch(image_id) or SHA256.fullmatch(image_id) or INODE.fullmatch(image_id):
        return image_id.split(":", 1)[0]
    raise RecordError("image id scheme is unknown")


def _number(value, label):
    if type(value) is bool or type(value) not in (int, float):
        raise RecordError(f"{label} is not a number")
    if type(value) is float and not math.isfinite(value):
        raise RecordError(f"{label} is not a number")
    if not 0 < value <= MAX_TIME:
        raise RecordError(f"{label} is outside the unix range this harness accepts")
    return value


def parse_process(row, *, scratch):
    if type(row) is not dict or set(row) != PROCESS_KEYS:
        raise RecordError("process record keys are pid, executable, image_id, alive, started_at")
    pid = row["pid"]
    if type(pid) is not int or isinstance(pid, bool) or not 1 <= pid <= MAX_PID:
        raise RecordError("pid is not a positive process id")
    if type(row["alive"]) is not bool:
        raise RecordError("alive is not a boolean")
    image_scheme(row["image_id"])
    return {
        "pid": pid,
        "executable": lexical_executable(row["executable"], scratch=scratch),
        "image_id": row["image_id"],
        "alive": row["alive"],
        "started_at": _number(row["started_at"], "started_at"),
    }


def parse_before(record):
    if type(record) is not dict or set(record) != BEFORE_KEYS or type(record["processes"]) is not list:
        raise RecordError("before record is an object with a processes array")
    if len(record["processes"]) > MAX_PROCESSES:
        raise RecordError("before record lists too many processes")
    rows = [parse_process(row, scratch=False) for row in record["processes"]]
    pids = [row["pid"] for row in rows]
    if len(pids) != len(set(pids)):
        raise RecordError("before record repeats a pid")
    return rows


def parse_rebuild(record):
    if type(record) is not dict or set(record) != REBUILD_KEYS:
        raise RecordError("rebuild record keys are kind, tip, executable, image_id, finished_at")
    if record["kind"] != "hydra-rebuild":
        raise RecordError("rebuild kind is hydra-rebuild")
    if type(record["tip"]) is not str or TIP.fullmatch(record["tip"]) is None:
        raise RecordError("rebuild tip is 40 lowercase hex characters")
    image_scheme(record["image_id"])
    return {
        "kind": "hydra-rebuild",
        "tip": record["tip"],
        "executable": lexical_executable(record["executable"], scratch=True),
        "image_id": record["image_id"],
        "finished_at": _number(record["finished_at"], "finished_at"),
    }


def parse_tip(tip):
    if type(tip) is not str or TIP.fullmatch(tip) is None:
        raise RecordError("tip is 40 lowercase hex characters")
    return tip


def path_clear(executable, live):
    """Refuse a rebuild path that a live Zeus still has as its executable.

    Replacing or resealing that path would hit the running image. A Zeus
    recorded at another path, including the installed copy, does not block a
    scratch rebuild. A process marked not alive does not block it.
    """
    target = lexical_executable(executable, scratch=True)
    blockers = [row["pid"] for row in parse_before(live) if row["alive"] and row["executable"] == target]
    if blockers:
        raise Refusal(f"pid {min(blockers)} is running at the rebuild path")
    return {"executable": target}


def admit(before, after, rebuild, expected_tip):
    """Require a Zeus pid that belongs to the rebuilt image.

    `expected_tip` is the checkout the operator just rebuilt. Matching it
    binds the record to that sha. It does not mean the sha passed a suite.
    """
    prior = parse_before(before)
    subject = parse_process(after, scratch=True)
    built = parse_rebuild(rebuild)
    tip = parse_tip(expected_tip)
    if built["tip"] != tip:
        raise Refusal("rebuild tip does not match the checkout tip")
    if not subject["alive"]:
        raise Refusal("the smoke process is not alive")
    if subject["pid"] in {row["pid"] for row in prior}:
        raise Refusal("the smoke pid was already running before the rebuild")
    if subject["started_at"] <= built["finished_at"]:
        raise Refusal("the smoke process started before the rebuild finished")
    if subject["executable"] != built["executable"]:
        raise Refusal("the smoke executable is not the rebuilt Zeus")
    if image_scheme(subject["image_id"]) != image_scheme(built["image_id"]):
        raise Refusal("the process image id and the file image id use different schemes")
    if subject["image_id"] != built["image_id"]:
        raise Refusal("the smoke process image is not the rebuilt image")
    return {
        "pid": subject["pid"],
        "tip": built["tip"],
        "executable": subject["executable"],
        "image_id": subject["image_id"],
    }


def _pairs(items):
    result = {}
    for key, value in items:
        if key in result:
            raise RecordError("duplicate JSON key")
        result[key] = value
    return result


def _reject_constant(_value):
    raise RecordError("nonfinite JSON number")


_DECODER = json.JSONDecoder(object_pairs_hook=_pairs, parse_constant=_reject_constant)


def read_record(path):
    file = Path(path)
    try:
        data = file.read_bytes()
    except OSError as error:
        raise RecordError(f"record is unreadable: {error.strerror}") from error
    if len(data) > MAX_RECORD_BYTES:
        raise RecordError("record is too large")
    try:
        text = data.decode("utf-8")
        value, end = _DECODER.raw_decode(text)
    except (UnicodeError, json.JSONDecodeError) as error:
        raise RecordError("record is not JSON") from error
    if text[end:].strip():
        raise RecordError("trailing JSON")
    return value


def main(argv=None):
    parser = argparse.ArgumentParser(description="Require a new Zeus pid after a Hydra rebuild.")
    sub = parser.add_subparsers(dest="command", required=True)
    check = sub.add_parser("path-check")
    check.add_argument("--executable", required=True)
    check.add_argument("--live", required=True, type=Path)
    decide = sub.add_parser("admit")
    decide.add_argument("--before", required=True, type=Path)
    decide.add_argument("--after", required=True, type=Path)
    decide.add_argument("--rebuild", required=True, type=Path)
    decide.add_argument("--tip", required=True)
    args = parser.parse_args(argv)
    try:
        if args.command == "path-check":
            path_clear(args.executable, read_record(args.live))
            print("path-clear")
        else:
            admitted = admit(read_record(args.before), read_record(args.after), read_record(args.rebuild), args.tip)
            print(f"admitted pid={admitted['pid']} tip={admitted['tip']}")
    except Refusal as error:
        print(f"refused: {error.reason}", file=sys.stderr)
        return 2
    except RecordError as error:
        print(f"hydra-rebuild-pid: {error}", file=sys.stderr)
        return 64
    return 0


if __name__ == "__main__":
    sys.exit(main())
