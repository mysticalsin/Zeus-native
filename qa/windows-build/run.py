#!/usr/bin/env python3
"""Run the shared Windows-path slice on this host.

The Windows CI job runs this beside the macOS app and feature-map jobs.
A zero exit means the windows-path tests ran for the SHA printed in receipt.json
when the worktree was clean. tip_exact_pass stays false. Soft digests stay void.
This is not a PASS for f808aa66 and it is not acceptance of the macOS app target.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import shutil
import subprocess
import sys
from pathlib import Path


REPO = Path(__file__).resolve().parents[2]
BASE_TIP = "f808aa660e778c5aecc8c0e64328ca9e9a8651ea"


def host_platform() -> str:
    if sys.platform.startswith("linux"):
        return "linux"
    if sys.platform == "win32":
        return "win32"
    if sys.platform == "darwin":
        return "darwin"
    raise SystemExit(f"unsupported host platform: {sys.platform}")


def load_prepare():
    path = REPO / "qa/portable-core/prepare.py"
    spec = importlib.util.spec_from_file_location("zeus_portable_prepare", path)
    if spec is None or spec.loader is None:
        raise SystemExit("portable prepare.py is missing")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def git_head() -> tuple[str, bool]:
    try:
        sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=REPO, text=True).strip()
        dirty = subprocess.check_output(["git", "status", "--porcelain"], cwd=REPO, text=True)
    except (OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"git rev-parse failed: {error}") from error
    if len(sha) != 40 or any(character not in "0123456789abcdef" for character in sha):
        raise SystemExit("git HEAD is not a full commit SHA")
    return sha, bool(dirty.strip())


def swift_version() -> str | None:
    swift = shutil.which("swift")
    if swift is None:
        return None
    result = subprocess.run([swift, "--version"], cwd=REPO, text=True, capture_output=True, check=False)
    if result.returncode != 0:
        return None
    line = (result.stdout or result.stderr).splitlines()
    return line[0].strip() if line else "swift"


def path_receipt(*, head: str, dirty: bool, platform_name: str, groups: list[str], swift: str | None, results: list[dict]) -> dict:
    ran = swift is not None and all(row.get("exit_code") == 0 for row in results)
    return {
        "schema": "zeus-windows-path-e2e-1",
        # A dirty worktree is not the commit named by HEAD. Leave tested_sha empty
        # so a parent commit, including the base tip, cannot inherit this run.
        "tested_sha": None if dirty else head,
        "head_sha": head,
        "worktree_dirty": dirty,
        "base_tip": BASE_TIP,
        "tip_exact_pass": False,
        "soft_digests": "void",
        "host_platform": platform_name,
        "groups": groups,
        "swift": swift,
        "group_tests_completed": ran,
        "shared_source": "Sources/ZeusCore/ZeusPaths.swift",
        "not_shared": [
            "Sources/Zeus",
            "Package.swift Zeus executable",
            "ZeusFling",
            "ZeusObjCGuard",
            "ZeusWhisperKit",
            "CZeusVisual",
            "FluidAudio",
            "unix-socket-transport",
            "chrome-native-host-file",
            "Developer ID signature",
            "notarization",
            "Gatekeeper assessment",
        ],
        "pull_request_754": "separate program; not this slice",
        "note": (
            "group_tests_completed means this host ran the windows-path tests. "
            "tested_sha is set only when the worktree was clean. "
            "tip_exact_pass is false. This receipt is not a PASS for base_tip, the macOS app target, "
            "or signed packaging. Soft digests are void."
        ),
        "results": results,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True, help="New directory for the package and receipt.")
    args = parser.parse_args()
    output = args.output.expanduser().absolute()
    output.mkdir(parents=True, exist_ok=False)
    platform_name = host_platform()
    head, dirty = git_head()
    prepare = load_prepare()
    groups = list(prepare.WINDOWS_BUILD_GROUPS)
    swift = swift_version()
    results = []
    for group in groups:
        root = prepare.prepare(output, group, platform_name=platform_name)
        row = {"group": group, "package": str(root), "exit_code": None}
        if swift is None:
            row["reason"] = "swift is not on PATH"
        else:
            log = root / "test.log"
            command = ["swift", "test", "--package-path", str(root)]
            with log.open("w") as stream:
                result = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, check=False)
            row["command"] = command
            row["exit_code"] = result.returncode
            row["log"] = str(log)
        results.append(row)
    receipt = path_receipt(
        head=head, dirty=dirty, platform_name=platform_name, groups=groups, swift=swift, results=results)
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps({key: receipt[key] for key in (
        "tested_sha", "head_sha", "worktree_dirty", "host_platform",
        "group_tests_completed", "tip_exact_pass", "soft_digests")}, indent=2))
    if swift is None:
        return 2
    return 0 if receipt["group_tests_completed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
