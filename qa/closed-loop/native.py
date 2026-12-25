#!/usr/bin/env python3
"""Run all audited Core tests plus only the mapped app suites, with qualified proof."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import threading

import ci_motion_profile
import native_evidence as native
import run as runner
from contracts import ROOT, Invalid, digest, load, require, validate_map, validate_native_build, validate_registry


# Suites whose source files touch OS-external or cross-process shared state (preferences,
# pasteboard, WindowServer, Keychain, Accessibility, localhost ports, or ~/ files) always
# execute sequentially even when --partition-workers > 1.
SHARED_OS_STATE_RE = re.compile(
    r"UserDefaults\.standard|SettingsStore\.shared|NSPasteboard|NSWorkspace|"
    r"NSApplication|orderFront|makeKeyAndOrderFront|SecItem|Keychain|"
    r"CGEvent|AXUIElement|reduceMotion|accessibilityDisplayShouldReduceMotion|"
    r"127\.0\.0\.1|localhost|DistributedNotificationCenter|CFPreferences|"
    r"homeDirectoryForCurrentUser|Process\("
)


def is_parallel_safe(definition, repo=ROOT):
    """Fail-closed check: only pure, non-AppKit-hosted fixture partitions may run concurrently."""
    if definition.get("kind") != "native-fixture":
        return False
    if definition.get("id") == ci_motion_profile.FILM_CHECK:
        return False
    if native.native_app_host.selected([definition]):
        return False
    rel = definition.get("file")
    if not isinstance(rel, str) or not rel:
        return False
    path = Path(repo) / rel
    if not path.is_file() or path.is_symlink():
        return False
    try:
        return SHARED_OS_STATE_RE.search(path.read_text()) is None
    except OSError:
        return False


def _run_one_partition(definition, args, output, result, selection, *,
                       verified_source_hash=None, compiled=None,
                       host_runtime=None, host_provenance=None,
                       testing_helper=None, testing_helper_env=None,
                       file_cache=None, cancel_event=None):
    try:
        extra = {}
        if compiled is not None:
            extra = {"verified_source_hash": verified_source_hash, "compiled": compiled,
                     "host_runtime": host_runtime, "host_provenance": host_provenance,
                     "testing_helper": testing_helper, "testing_helper_env": testing_helper_env,
                     "_file_cache": file_cache}
        if cancel_event is not None:
            extra["_cancel_event"] = cancel_event
        return runner.run_native_check(definition, args, output, result["native_build"],
                                       result.get("native_discovery"), selection, **extra)
    except (Invalid, OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        return {"id": definition["id"], "kind": definition["kind"], "tier": "native-integration",
                "scope": definition["scope"], "status": "failed", "command": [], "exit_code": None,
                "tests": 0, "suites": 0, "parameter_cases": 0, "passed_functions": [],
                "passed_cases": [], "artifacts": [], "reason": str(error)}


def run_partitions(args, output, result, selection, *, verified_source_hash=None, compiled=None, repo=ROOT):
    """Keep process-global app state isolated, and collect later failures too."""
    ordered = native.partitions(selection)
    result["native_runs"] = []
    file_cache = {} if compiled is not None else None
    host_runtime = None
    host_provenance = None
    testing_helper = None
    testing_helper_env = None
    if compiled is not None:
        try:
            host_runtime = native.native_app_host.runtime_configuration()
            host_provenance = native.native_app_host.input_provenance(repo, host_runtime)
            testing_helper = native.native_app_host.swift_testing_helper()
            testing_helper_env = native.native_app_host.testing_helper_environment(repo, host_runtime)
        except (Invalid, OSError, ValueError, subprocess.SubprocessError):
            testing_helper = None
            testing_helper_env = None

    workers = max(1, int(getattr(args, "partition_workers", 1)))
    if workers <= 1 or len(ordered) <= 2:
        for definition in ordered:
            if compiled is not None and host_runtime is None and native.native_app_host.selected([definition]):
                try:
                    host_runtime = native.native_app_host.runtime_configuration()
                    host_provenance = native.native_app_host.input_provenance(repo, host_runtime)
                except (Invalid, OSError, ValueError, subprocess.SubprocessError):
                    host_runtime = None
                    host_provenance = None
            row = _run_one_partition(definition, args, output, result, selection,
                                     verified_source_hash=verified_source_hash, compiled=compiled,
                                     host_runtime=host_runtime, host_provenance=host_provenance,
                                     testing_helper=testing_helper, testing_helper_env=testing_helper_env,
                                     file_cache=file_cache)
            result["native_runs"].append(row)
        return

    rows = [None] * len(ordered)
    # 1. Core runs first and alone (it already saturates host cores).
    rows[0] = _run_one_partition(ordered[0], args, output, result, selection,
                                 verified_source_hash=verified_source_hash, compiled=compiled,
                                 host_runtime=host_runtime, host_provenance=host_provenance,
                                 testing_helper=testing_helper, testing_helper_env=testing_helper_env,
                                 file_cache=file_cache)

    parallel_items = []
    serial_items = []
    for idx in range(1, len(ordered)):
        definition = ordered[idx]
        if is_parallel_safe(definition, repo=repo):
            parallel_items.append((idx, definition))
        else:
            serial_items.append((idx, definition))

    # 2. Pure, isolated non-AppKit suites run in parallel, each in its own subprocess.
    if parallel_items:
        cancel_event = threading.Event()
        pool = ThreadPoolExecutor(max_workers=min(workers, len(parallel_items)))
        try:
            futures = {
                pool.submit(
                    _run_one_partition, definition, args, output, result, selection,
                    verified_source_hash=verified_source_hash, compiled=compiled,
                    host_runtime=host_runtime, host_provenance=host_provenance,
                    testing_helper=testing_helper, testing_helper_env=testing_helper_env,
                    file_cache={} if compiled is not None else None,
                    cancel_event=cancel_event,
                ): idx
                for idx, definition in parallel_items
            }
            for future, idx in futures.items():
                rows[idx] = future.result()
        except BaseException:
            cancel_event.set()
            pool.shutdown(wait=True, cancel_futures=True)
            raise
        else:
            pool.shutdown(wait=True)

    # 3. Shared-OS-state and AppKit-hosted suites stay strictly sequential.
    for idx, definition in serial_items:
        if compiled is not None and host_runtime is None and native.native_app_host.selected([definition]):
            try:
                host_runtime = native.native_app_host.runtime_configuration()
                host_provenance = native.native_app_host.input_provenance(repo, host_runtime)
            except (Invalid, OSError, ValueError, subprocess.SubprocessError):
                host_runtime = None
                host_provenance = None
        rows[idx] = _run_one_partition(definition, args, output, result, selection,
                                       verified_source_hash=verified_source_hash, compiled=compiled,
                                       host_runtime=host_runtime, host_provenance=host_provenance,
                                       testing_helper=testing_helper, testing_helper_env=testing_helper_env,
                                       file_cache=file_cache)

    result["native_runs"] = rows


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--jobs", default=4, type=int)
    parser.add_argument("--timeout", default=1800, type=int)
    parser.add_argument("--partition-workers", default=1, type=int,
                        help="Concurrent workers for isolated non-AppKit app partitions (default 1 = sequential).")
    args = parser.parse_args(argv)
    if args.jobs < 1 or args.timeout < 1 or args.partition_workers < 1:
        parser.error("jobs, timeout and partition-workers must be positive")
    args.mode = "full"
    output = args.output.expanduser().resolve()
    output.mkdir(parents=True, exist_ok=False)
    result = {"schema_version": 2, "status": "failed", "repository": str(ROOT), "output_directory": str(output),
              "platform": sys.platform, "errors": []}
    try:
        require(platform.system() == "Darwin", "Native module execution requires macOS and Apple SDKs")
        result["tested_sha"] = runner.git("rev-parse", "HEAD")
        result["head_sha"] = os.environ.get("ZEUS_HEAD_SHA", result["tested_sha"])
        require(os.environ.get("ZEUS_TESTED_SHA", result["tested_sha"]) == result["tested_sha"], "native expected SHA differs from checkout")
        before = runner.snapshot(output)
        result["source_snapshot_sha256"] = before["sha256"]
        runner.save(output / "source-manifest.json", before)
        result["source_manifest"] = runner.artifact(output / "source-manifest.json", output)
        feature_map = load(ROOT / "qa/feature-map.json")
        definitions = validate_map(feature_map, runner.portable_module())
        registry = validate_registry(load(ROOT / "qa/regressions.json"), definitions)
        result["map_sha256"] = digest((ROOT / "qa/feature-map.json").read_bytes())
        result["registry_sha256"] = digest((ROOT / "qa/regressions.json").read_bytes())
        selection = [row for row in definitions.values() if row["kind"] in native.NATIVE_KINDS]
        result["native_build"] = runner.compile_native(args, output, before["sha256"])
        prevalidated_compiled = None
        if result["native_build"]["status"] == "passed":
            result["native_discovery"] = runner.discover_native(args, output, before["sha256"], selection)
            if result["native_discovery"]["status"] == "passed":
                try:
                    validate_native_build(result["native_build"], output, before["sha256"], args.jobs)
                    prevalidated_compiled = native.validate_discovery_receipt(
                        result["native_discovery"], output, before["sha256"], selection, str(ROOT), str(output))
                except (Invalid, OSError, ValueError):
                    prevalidated_compiled = None
        run_partitions(args, output, result, selection,
                       verified_source_hash=before["sha256"] if prevalidated_compiled is not None else None,
                       compiled=prevalidated_compiled)
        failures = [row["id"] + ": " + row.get("reason", row["status"])
                    for row in result["native_runs"] if row["status"] != "passed"]
        require(not failures, "; ".join(failures))
        verify_cache = {}
        compiled = native.validate_discovery_receipt(result["native_discovery"], output, before["sha256"],
                                                     selection, str(ROOT), str(output), _file_cache=verify_cache)
        result["native_summary"] = native.validate_partition_receipts(
            result["native_runs"], output, compiled, selection, args.jobs, str(ROOT), str(output), _file_cache=verify_cache)
        passed_index = native.case_index(result["native_summary"]["passed_cases"])
        for row in registry:
            if row["check"] in definitions and definitions[row["check"]]["kind"] in native.NATIVE_KINDS:
                native.case_passed(row["guard"], result["native_summary"]["passed_cases"], _index=passed_index)
        for feature in feature_map["features"]:
            for obligation in feature["obligations"]:
                if definitions[obligation["check"]]["kind"] in native.NATIVE_KINDS:
                    for case in obligation["cases"]:
                        native.case_passed(case, result["native_summary"]["passed_cases"], _index=passed_index)
        require(runner.snapshot(output) == before, "native source changed during execution")
        require(runner.git("rev-parse", "HEAD") == result["tested_sha"], "native checkout changed during execution")
        result["status"] = "passed"
    except (Invalid, OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        result["errors"].append(str(error))
    runner.save(output / "result.json", result)
    verified = sum(row.get("tests", 0) for row in result.get("native_runs", []) if row["status"] == "passed")
    print(f"NATIVE status={result['status']} verified_tests={verified} partitions={len(result.get('native_runs', []))}")
    for error in result["errors"]:
        print(error)
    return 0 if result["status"] == "passed" else 1


if __name__ == "__main__":
    raise SystemExit(main())
