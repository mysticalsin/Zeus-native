#!/usr/bin/env python3
"""Preserve exact source file mtimes across ephemeral CI checkouts for SwiftPM/llbuild reuse.

`actions/checkout` stamps the current VM clock onto every tracked file, which is newer
than restored `.build/` artifacts and causes `llbuild`/`swift-driver` to recompile the
entire codebase even on an exact cache hit.

`save` records `{relative_path: {"sha256": ..., "mtime_ns": ...}}` inside a gitignored
cache directory (e.g. `.build/.zeus-source-mtimes.json`).
`restore` applies `os.utime` ONLY when a tracked file's live SHA-256 matches the cached
SHA-256 byte-for-byte. Any modified or new file keeps its fresh checkout mtime so
SwiftPM deterministically recompiles it and its incremental dependents.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

REPO = Path(__file__).resolve().parents[1]
TRACKED_PREFIXES = (
    "Sources/",
    "Tests/",
    "Resources/",
    "qa/",
    "crates/",
)
TRACKED_FILES = {
    "Package.swift",
    "Package.resolved",
}


def tracked_paths(repo: Path) -> list[str]:
    raw = subprocess.check_output(
        ["git", "ls-files", "-z"],
        cwd=repo,
    ).decode("utf-8", errors="surrogateescape")
    paths = []
    for entry in raw.split("\0"):
        if not entry:
            continue
        if entry in TRACKED_FILES or entry.startswith(TRACKED_PREFIXES):
            paths.append(entry)
    return sorted(set(paths))


def _hash_and_stat(repo: Path, rel: str) -> tuple[str, dict[str, object]] | None:
    path = repo / rel
    if path.is_symlink() or not path.is_file():
        return None
    data = path.read_bytes()
    st = path.stat()
    return rel, {
        "sha256": hashlib.sha256(data).hexdigest(),
        "mtime_ns": st.st_mtime_ns,
    }


def _restore_one(repo: Path, rel: str, recorded: dict[str, object]) -> bool:
    path = repo / rel
    if path.is_symlink() or not path.is_file():
        return False
    expected_sha = recorded.get("sha256")
    mtime_ns = recorded.get("mtime_ns")
    if not isinstance(expected_sha, str) or type(mtime_ns) is not int or mtime_ns <= 0:
        return False
    actual_sha = hashlib.sha256(path.read_bytes()).hexdigest()
    if actual_sha != expected_sha:
        return False
    os.utime(path, ns=(mtime_ns, mtime_ns))
    return True


def save_manifest(repo: Path, manifest: Path) -> dict[str, int]:
    paths = tracked_paths(repo)
    workers = min(8, os.cpu_count() or 4)
    entries: dict[str, dict[str, object]] = {}
    with ThreadPoolExecutor(max_workers=workers) as pool:
        for item in pool.map(lambda rel: _hash_and_stat(repo, rel), paths):
            if item is not None:
                entries[item[0]] = item[1]
    manifest.parent.mkdir(parents=True, exist_ok=True)
    tmp = manifest.with_name(manifest.name + ".tmp")
    payload = {"schema_version": 1, "files": entries}
    tmp.write_text(json.dumps(payload, sort_keys=True, separators=(",", ":")) + "\n")
    tmp.replace(manifest)
    return {"recorded": len(entries)}


def restore_manifest(repo: Path, manifest: Path) -> dict[str, int]:
    if not manifest.is_file() or manifest.is_symlink():
        return {"restored": 0, "total": 0, "missing_manifest": 1}
    try:
        payload = json.loads(manifest.read_text())
    except (OSError, ValueError):
        return {"restored": 0, "total": 0, "invalid_manifest": 1}
    files = payload.get("files") if isinstance(payload, dict) else None
    if not isinstance(files, dict):
        return {"restored": 0, "total": 0, "invalid_manifest": 1}
    paths = tracked_paths(repo)
    workers = min(8, os.cpu_count() or 4)
    work = [(rel, files[rel]) for rel in paths if rel in files and isinstance(files[rel], dict)]
    restored = 0
    with ThreadPoolExecutor(max_workers=workers) as pool:
        for ok in pool.map(lambda pair: _restore_one(repo, pair[0], pair[1]), work):
            if ok:
                restored += 1
    return {"restored": restored, "total": len(paths), "changed_or_new": len(paths) - restored}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("save", "restore"))
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--repo", type=Path, default=REPO)
    args = parser.parse_args(argv)
    repo = args.repo.resolve()
    if args.action == "save":
        stats = save_manifest(repo, args.manifest)
        print(f"swiftpm-mtimes: recorded {stats['recorded']} file mtimes to {args.manifest}")
    else:
        stats = restore_manifest(repo, args.manifest)
        if stats.get("missing_manifest"):
            print(f"swiftpm-mtimes: no manifest at {args.manifest} (cold build)")
        elif stats.get("invalid_manifest"):
            print(f"swiftpm-mtimes: ignored invalid manifest at {args.manifest}")
        else:
            print(
                f"swiftpm-mtimes: restored {stats['restored']}/{stats['total']} unchanged file mtimes "
                f"({stats['changed_or_new']} modified/new)"
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
