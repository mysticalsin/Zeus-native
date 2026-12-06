#!/usr/bin/env python3
"""Decide whether a Totos respawn is a new scratch pid.

The helper kills only scratch Zeus binaries, rebuilds a fetched tip, and
respawns. A matching pid is an observation about that binary. It is not
product acceptance. A caller-supplied soft digest is void and is never copied
into the receipt. This module does not launch Zeus, signal a process, fetch
git, or cancel a workflow run.
"""
import argparse
import json
import re
import sys

KIND = "totos-new-pid-smoke"
SHA40 = re.compile(r"[0-9a-f]{40}\Z")
SHA256 = re.compile(r"[0-9a-f]{64}\Z")
INODE = re.compile(r"[0-9]+:[0-9]+\Z")
ZEUS_SUFFIX = "/Zeus.app/Contents/MacOS/Zeus"


def _norm(path):
    if not isinstance(path, str) or not path.startswith("/") or "\x00" in path:
        raise ValueError("path is not absolute")
    parts = []
    for part in path.split("/"):
        if part in ("", "."):
            continue
        if part == "..":
            raise ValueError("path is not in standard form")
        parts.append(part)
    return "/" + "/".join(parts)


def _under(path, root):
    path, root = _norm(path), _norm(root)
    return path == root or path.startswith(root + "/")


def _applications(path):
    return "Applications" in _norm(path).split("/")


def _strip_deleted(path):
    if isinstance(path, str) and path.endswith(" (deleted)"):
        return path[: -len(" (deleted)")]
    return path


def _zeus_binary(path):
    # A mapped file lsof marks deleted is still that Zeus. The live-path
    # comparison keeps the marker so a deleted inode cannot match the new file.
    path = _strip_deleted(path)
    if not isinstance(path, str):
        return False
    try:
        normalized = _norm(path)
    except ValueError:
        return False
    return normalized.endswith(ZEUS_SUFFIX)


def _scratch_zeus(path, respawn_root):
    path = _strip_deleted(path)
    return _zeus_binary(path) and _under(path, respawn_root) and not _applications(path)


def _other_zeus(path, respawn_root):
    return _zeus_binary(path) and not _scratch_zeus(path, respawn_root)


def _pid(value):
    if type(value) is not int or value < 2:
        raise ValueError("pid is not an integer above 1")
    return value


def _sha(value, pattern, label):
    if not isinstance(value, str) or pattern.fullmatch(value) is None:
        raise ValueError(label)
    return value


def _row(value):
    if not isinstance(value, dict):
        raise ValueError("process row is not an object")
    exe = value.get("exe")
    if not isinstance(exe, str):
        raise ValueError("process row has no exe")
    inode = value.get("inode")
    if not isinstance(inode, str) or INODE.fullmatch(inode) is None:
        raise ValueError("process row has no device:inode identity")
    if _zeus_binary(exe):
        exe = _norm(exe)
    return {"pid": _pid(value.get("pid")), "exe": exe, "inode": inode}


def parse_lsof(text):
    """Parse `lsof -n -P -F pDin -d txt` into pid, exe, and device:inode rows."""
    if text is None:
        text = ""
    if not isinstance(text, str):
        raise ValueError("lsof text is not a string")
    rows = []
    current = None

    def finish():
        nonlocal current
        if not current or current["pid"] is None:
            current = None
            return
        names = current["names"]
        chosen = None
        for name in names:
            if name.endswith(ZEUS_SUFFIX) or name.endswith(ZEUS_SUFFIX + " (deleted)"):
                chosen = name
                break
        if chosen is None and names:
            chosen = names[-1]
        device = current["device"]
        inode = current["inode"]
        if chosen and chosen.startswith("/") and device and inode and inode.isdigit():
            if device.startswith(("0x", "0X")):
                device_dec = str(int(device, 16))
            elif device.isdigit():
                device_dec = device
            else:
                device_dec = None
            if device_dec is not None:
                rows.append({"pid": current["pid"], "exe": chosen, "inode": device_dec + ":" + inode})
        current = None

    for raw in text.splitlines():
        if not raw:
            continue
        kind, value = raw[0], raw[1:]
        if kind == "p":
            finish()
            try:
                pid = int(value)
            except ValueError:
                current = None
                continue
            current = None if pid < 2 else {"pid": pid, "names": [], "device": None, "inode": None}
            continue
        if current is None:
            continue
        if kind == "n":
            current["names"].append(value)
        elif kind == "D":
            current["device"] = value
        elif kind == "i":
            current["inode"] = value
    finish()
    return rows


def _blank(tip=None, head=None):
    return {
        "schema_version": 1,
        "kind": KIND,
        "status": "refused",
        "reason": "",
        "product_acceptance": "unpaid",
        "digest_class": "void",
        "digest": None,
        "tip": tip,
        "head": head,
        "previous_pids": [],
        "kill_pids": [],
        "untouched_pids": [],
        "pid": None,
        "executable": None,
        "binary_sha256": None,
        "binary_inode": None,
        "launch_attempted": False,
        "action": "stop",
    }


def evaluate(obs):
    """Return exit code, status, reason, and receipt fields.

    Exit 0 is only `new-pid-observed`. Exit 10 is `kill-planned`, which means
    the shell may signal the listed scratch pids and is not a smoke result.
    """
    if not isinstance(obs, dict):
        raise ValueError("observation is not an object")
    if obs.get("ci") is True:
        return 78, "refused", "CI is set; tip-exact app jobs stay running and this helper does not cancel them", {}
    if obs.get("soft_digest") is not None:
        return 2, "soft-digest-void", "a caller-supplied soft digest is void and cannot identify the built binary", {}
    if obs.get("platform") != "Darwin":
        return 2, "not-executed", "new-pid smoke runs on a logged-in Mac; this host did not launch Zeus", {}
    tip = _sha(obs.get("tip"), SHA40, "tip is not 40 lowercase hex digits")
    head = _sha(obs.get("head"), SHA40, "head is not 40 lowercase hex digits")
    identity = {"tip": tip, "head": head}
    if tip != head:
        return 2, "tip-mismatch", "checkout is not the fetched origin/main tip", identity
    if obs.get("tree_clean") is not True:
        return 2, "dirty-tree", "tip-exact smoke needs a clean detached checkout", identity
    scratch = _norm(obs.get("scratch"))
    root = _norm(obs.get("respawn_root"))
    if _applications(scratch) or _applications(root):
        return 2, "refused", "respawn root must not be an Applications directory", identity
    if not _under(scratch, root):
        return 2, "refused", "scratch worktree is outside the respawn root", identity
    binary = _norm(obs.get("binary"))
    if binary != scratch + "/build/Zeus.app/Contents/MacOS/Zeus":
        return 2, "refused", "binary is not the scratch worktree bundle", identity
    previous = [_row(row) for row in obs.get("previous") or []]
    alive = [_pid(pid) for pid in obs.get("alive_after_kill") or []]
    candidates = [_row(row) for row in obs.get("candidates") or []]
    killable = [row for row in previous if _scratch_zeus(row["exe"], root)]
    others = [row for row in previous if _other_zeus(row["exe"], root)]
    others += [row for row in candidates if _other_zeus(row["exe"], root)]
    kill_pids = [row["pid"] for row in killable]
    base = {**identity, "previous_pids": kill_pids, "kill_pids": kill_pids, "untouched_pids": [row["pid"] for row in others]}
    if others:
        base["kill_pids"] = []
        return 2, "blocked-other-zeus", "another Zeus is running outside the scratch root; it was not signalled", base
    if obs.get("phase") == "preflight":
        base["action"] = "kill"
        return 10, "kill-planned", "scratch pids may be signalled; this is not a new-pid observation", base
    still = [pid for pid in alive if pid in kill_pids]
    if still:
        base["alive_pids"] = still
        return 1, "kill-incomplete", "a scratch Zeus pid was still alive after kill", base
    if obs.get("build_status") == "failed":
        return 2, "refused", "rebuild failed; no process was launched", base
    inode = obs.get("binary_inode")
    sha = obs.get("binary_sha256")
    if not isinstance(inode, str) or INODE.fullmatch(inode) is None:
        return 2, "refused", "built binary inode was not recorded", base
    if not isinstance(sha, str) or SHA256.fullmatch(sha) is None:
        return 2, "refused", "built binary sha256 was not recorded", base
    base["binary_inode"] = inode
    base["binary_sha256"] = sha
    if obs.get("launch_attempted") is True:
        base["launch_attempted"] = True
    matched = []
    stale = []
    for row in candidates:
        if not _zeus_binary(row["exe"]):
            continue
        deleted = row["exe"].endswith(" (deleted)")
        live_path = _norm(_strip_deleted(row["exe"]))
        fresh = (not deleted) and live_path == binary and row["inode"] == inode and row["pid"] not in kill_pids
        if fresh:
            matched.append(row)
        elif _scratch_zeus(row["exe"], root) or row["pid"] in kill_pids:
            stale.append(row)
    if len(matched) > 1:
        return 1, "ambiguous-pid", "more than one process maps the binary just built", base
    if len(matched) == 1 and not stale:
        row = matched[0]
        base["pid"] = row["pid"]
        base["executable"] = binary
        return 0, "new-pid-observed", "the pid was not in the pre-kill set and its text inode is the binary just built", base
    if stale:
        base["pid"] = stale[0]["pid"]
        return 1, "stale-pid", "the Zeus process is still a pre-kill pid or an older text inode", base
    return 1, "not-observed", "no new scratch Zeus pid mapped the built binary", base


def decide(obs):
    receipt = _blank()
    try:
        code, status, reason, extra = evaluate(obs if isinstance(obs, dict) else {})
        if not isinstance(obs, dict):
            raise ValueError("observation is not an object")
    except ValueError as error:
        code, status, reason, extra = 2, "refused", str(error), {}
    receipt.update(extra)
    receipt["status"] = status
    receipt["reason"] = reason
    receipt["product_acceptance"] = "unpaid"
    receipt["digest_class"] = "void"
    receipt["digest"] = None
    if receipt.get("action") != "kill":
        receipt["action"] = "stop"
    if receipt.get("launch_attempted") is not True:
        receipt["launch_attempted"] = False
    receipt["kill_pids"] = list(receipt.get("kill_pids") or [])
    receipt["previous_pids"] = list(receipt.get("previous_pids") or [])
    receipt["untouched_pids"] = list(receipt.get("untouched_pids") or [])
    return receipt, code


def _read_text(path):
    if path is None:
        return ""
    with open(path, encoding="utf-8") as handle:
        return handle.read()


def _alive(path):
    if path is None:
        return []
    pids = []
    for line in _read_text(path).splitlines():
        line = line.strip()
        if line:
            pids.append(int(line))
    return pids


def observation_from_args(args, phase):
    previous = parse_lsof(_read_text(args.previous_lsof))
    candidates = parse_lsof(_read_text(args.candidates_lsof)) if args.candidates_lsof else []
    obs = {
        "platform": args.platform,
        "ci": False,
        "soft_digest": None,
        "tip": args.tip,
        "head": args.head,
        "tree_clean": args.clean == "yes",
        "scratch": args.scratch,
        "respawn_root": args.respawn_root,
        "binary": args.binary,
        "previous": previous,
        "alive_after_kill": _alive(args.alive_file),
        "candidates": candidates,
        "phase": phase,
        "build_status": args.build_status,
        "binary_inode": args.binary_inode,
        "binary_sha256": args.binary_sha256,
        "launch_attempted": args.launch_attempted == "yes",
    }
    return obs


def _emit(receipt, code):
    json.dump(receipt, sys.stdout, indent=2, sort_keys=True)
    sys.stdout.write("\n")
    return code


def _add_checkout(parser):
    parser.add_argument("--platform", default="Linux")
    parser.add_argument("--tip")
    parser.add_argument("--head")
    parser.add_argument("--clean", choices=("yes", "no"), default="no")
    parser.add_argument("--scratch")
    parser.add_argument("--respawn-root")
    parser.add_argument("--binary")
    parser.add_argument("--previous-lsof")
    parser.add_argument("--candidates-lsof")
    parser.add_argument("--alive-file")
    parser.add_argument("--build-status", choices=("built", "failed", "not-built"), default="not-built")
    parser.add_argument("--binary-inode")
    parser.add_argument("--binary-sha256")
    parser.add_argument("--launch-attempted", choices=("yes", "no"), default="no")


def main(argv):
    parser = argparse.ArgumentParser(description="Decide a Totos new-pid respawn observation")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("verdict")
    pre = sub.add_parser("preflight")
    _add_checkout(pre)
    smoke = sub.add_parser("smoke")
    _add_checkout(smoke)
    refuse = sub.add_parser("refuse")
    refuse.add_argument("--status", required=True)
    refuse.add_argument("--reason", required=True)
    refuse.add_argument("--exit", dest="exit_code", type=int, default=2)
    refuse.add_argument("--tip")
    refuse.add_argument("--head")
    args = parser.parse_args(argv)
    if args.command == "verdict":
        receipt, code = decide(json.load(sys.stdin))
        return _emit(receipt, code)
    if args.command == "refuse":
        if args.status not in {"refused", "not-executed", "soft-digest-void", "tip-mismatch"}:
            raise SystemExit(2)
        if args.exit_code not in {1, 2, 78}:
            raise SystemExit(2)
        receipt = _blank(args.tip, args.head)
        receipt["status"] = args.status
        receipt["reason"] = args.reason
        return _emit(receipt, args.exit_code)
    phase = "preflight" if args.command == "preflight" else None
    receipt, code = decide(observation_from_args(args, phase))
    return _emit(receipt, code)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
