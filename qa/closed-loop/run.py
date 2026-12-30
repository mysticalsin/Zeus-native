#!/usr/bin/env python3
"""Run fresh, source-bound Zeus checks. Full mode fails every unproved obligation."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import importlib.util
import json
import os
from pathlib import Path
import platform
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
import ci_motion_profile
import native_evidence as native
import trusted_ax
import shutil

from contracts import (ROOT, Invalid, case_passed, digest, evaluate_features, load,
                       manifest_matches, read_swift_testing_xunit, require, source_snapshot, swift_log_complete,
                       swift_log_has_failure, swift_structured_results, swift_summary, declared_known_issues, swift_testing_xunit_path,
                       swift_xunit_records_failure, validate_map, validate_registry, validate_native_build)


TRUSTED_COMMAND = "scripts/trusted-ax-journey.sh"
PORTABLE_LOG_ATTEMPTS = 3


def portable_module():
    spec = importlib.util.spec_from_file_location("zeus_portable", ROOT / "qa/portable-core/prepare.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT).decode().strip()


def snapshot(output):
    return source_snapshot(ROOT, output)


def save(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n")


def artifact(path, output):
    # The owned root may be an OS alias (/var -> /private/var on macOS).
    # Resolve only that root; child file/directory redirects still fail closed.
    require(not path.is_symlink() and path.resolve() == output.resolve() / path.relative_to(output),
            "artifact escaped output or redirects a child")
    return {"path": str(path.relative_to(output)), "sha256": digest(path.read_bytes())}


def cleanup_owned_command(process, stream):
    """Stop only an unreaped child in the fresh group created by execute.

    Python 3.11 on macOS has no waitid(WNOWAIT). A nonblocking waitpid probe
    therefore admits signaling only while the exact direct child is still
    running. If it was already reaped (including an interrupted poll), group
    identity is no longer reserved: report incomplete cleanup rather than risk
    signaling a reused PID. Descendants that create another group are outside
    this deliberately narrow ownership boundary.
    """
    def unconfirmed(reason):
        stream.write("\nCHECK CLEANUP UNCONFIRMED: " + reason + "\n")
        return False

    # Defer a second cancellation only for this finite cleanup interval. Restore
    # the caller's exact mask after the last signal and bounded direct-child reap.
    old_mask = signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGINT, signal.SIGTERM})
    try:
        if signal.getsignal(signal.SIGCHLD) != signal.SIG_DFL:
            return unconfirmed("child reaping policy is not exclusive; no group signal sent")
        if process.returncode is not None:
            return unconfirmed("direct child already reaped; no group signal sent")
        try:
            child, status = os.waitpid(process.pid, os.WNOHANG)
        except ChildProcessError:
            return unconfirmed("direct child ownership unavailable; no group signal sent")
        except OSError as error:
            return unconfirmed(f"child ownership probe failed (errno {error.errno}); no group signal sent")
        if child == process.pid:
            process.returncode = os.waitstatus_to_exitcode(status)
            return unconfirmed("direct child exited before cleanup; no group signal sent")
        if child != 0 or process.pid <= 0 or process.pid == os.getpgrp():
            return unconfirmed("fresh child group could not be established; no group signal sent")
        try:
            if os.getpgid(process.pid) != process.pid:
                return unconfirmed("child left its owned group; no group signal sent")
        except OSError as error:
            return unconfirmed(f"child group probe failed (errno {error.errno}); no group signal sent")

        signal_failed = False

        def send(signum):
            nonlocal signal_failed
            try:
                os.killpg(process.pid, signum)
            except ProcessLookupError:
                pass
            except OSError as error:
                signal_failed = True
                stream.write(f"\nCHECK CLEANUP SIGNAL FAILED: {signum.name} (errno {error.errno})\n")

        reaped = False
        try:
            send(signal.SIGTERM)
            # No poll/wait/reap here: the unreaped leader reserves the group
            # identity even if TERM exits it while a grandchild ignores TERM.
            time.sleep(0.25)
        finally:
            try:
                send(signal.SIGKILL)
            finally:
                try:
                    process.wait(timeout=1)
                    reaped = True
                except subprocess.TimeoutExpired:
                    unconfirmed("direct child did not exit within the cleanup deadline")
                except OSError as error:
                    unconfirmed(f"direct child reap failed (errno {error.errno})")
        if signal_failed:
            return unconfirmed("one or more owned group signals failed")
        return reaped
    finally:
        signal.pthread_sigmask(signal.SIG_SETMASK, old_mask)


def execute(command, log, timeout, environment=None, *, _cancel_event=None):
    started = time.monotonic()
    with log.open("w") as stream:
        process = None
        try:
            if _cancel_event is not None and _cancel_event.is_set():
                raise KeyboardInterrupt("check execution cancelled")
            # Auto-reaping or a custom SIGCHLD handler can lose the actual exit
            # status before Popen polls it. Do not launch under that ambiguity.
            if signal.getsignal(signal.SIGCHLD) != signal.SIG_DFL:
                raise OSError("Default SIGCHLD ownership is required for check execution")
            process = subprocess.Popen(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT,
                                       start_new_session=True,
                                       env={**os.environ, "NO_COLOR": "1", "PYTHONDONTWRITEBYTECODE": "1", **(environment or {})})
            # Preserve subprocess.run's timeout contract: process creation itself
            # is outside the deadline. A blocked OS spawn is not a bounded claim.
            deadline = time.monotonic() + timeout
            while True:
                if _cancel_event is not None and _cancel_event.is_set():
                    raise KeyboardInterrupt("check execution cancelled")
                code = process.poll()
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise subprocess.TimeoutExpired(command, timeout)
                if code is not None:
                    break
                time.sleep(min(0.01, remaining))
        except subprocess.TimeoutExpired:
            if process is not None:
                cleanup_owned_command(process, stream)
            stream.write(f"\nCHECK TIMEOUT after {timeout} seconds\n")
            code = 124
        except OSError as error:
            if process is not None:
                cleanup_owned_command(process, stream)
            stream.write(f"\nCHECK COULD NOT START: {error}\n")
            code = 127
        except BaseException:
            if process is not None:
                cleanup_owned_command(process, stream)
            raise
    return code, round(time.monotonic() - started, 3)


def python_summary(log, code):
    require(code == 0, f"command exited {code}")
    summaries = re.findall(r"^Ran (\d+) tests? in ", log, re.MULTILINE)
    require(len(summaries) == 1 and int(summaries[0]) > 0, "missing or empty Python test summary")
    require(re.search(r"^OK\s*$", log, re.MULTILINE), "skipped, failed or expected-failure Python suite cannot pass")
    functions = sorted(set(re.findall(r"^(test_\w+) \([^\n]+\) \.\.\. ok$", log, re.MULTILINE)))
    require(len(functions) == int(summaries[0]), "Python cases missing/duplicated/skipped")
    return int(summaries[0]), 1, functions


VISUAL_LIBRARY_COMMAND = ["bash", "scripts/build-visual-lib.sh"]


def prepare_visual_library(log, timeout):
    """Produce the gitignored static library before the Zeus link.

    bundle.sh and the macOS app job already run this. The full-mode compiler
    barrier links the same package, and a fresh checkout has no
    libzeus_visual.a. The archive stays under Sources/CZeusVisual/lib, which
    git excludes, so the source snapshot does not move.
    """
    script = ROOT / "scripts/build-visual-lib.sh"
    require(script.is_file() and not script.is_symlink(), "visual library script is missing")
    code, seconds = execute(VISUAL_LIBRARY_COMMAND, log, timeout)
    require(code == 0, f"visual library command exited {code}")
    return seconds


def command_timeout(args, native=False):
    """Portable checks keep --timeout. Native compile, discovery and suites use --native-timeout when set.

    Hosted ZeusCoreTests, which contains VoiceKeyWalkTests, ran for 2159.899s.
    The 1800s default records CHECK TIMEOUT for that suite. Callers that omit
    --native-timeout keep one budget for every check.
    """
    if native:
        override = getattr(args, "native_timeout", None)
        if override is not None:
            return override
    return args.timeout


def compile_native(args, output, source_hash):
    folder = output / "native-build"
    folder.mkdir()
    log = folder / "build.log"
    row = {"status": "failed", "command": [], "exit_code": None,
           "source_snapshot_sha256": source_hash, "artifacts": [], "duration_seconds": 0}
    try:
        require(snapshot(output)["sha256"] == source_hash, "Source changed before the native compiler barrier")
        visual_seconds = prepare_visual_library(log, command_timeout(args, native=True))
        row["command"] = ["swift", "build", "--build-tests", "--jobs", str(args.jobs)]
        code, seconds = execute(row["command"], log, command_timeout(args, native=True))
        row.update(exit_code=code, duration_seconds=round(visual_seconds + seconds, 3), artifacts=[artifact(log, output)])
        require(code == 0, f"native compiler command exited {code}")
        require(snapshot(output)["sha256"] == source_hash, "Source changed during the native compiler barrier")
        row["status"] = "passed"
        validate_native_build(row, output, source_hash, args.jobs)
    except (Invalid, OSError, ValueError) as error:
        row.update(status="failed", reason=str(error))
        if not log.exists():
            log.write_text(f"NATIVE BUILD NOT EXECUTED: {error}\n")
        row["artifacts"] = [artifact(log, output)]
    return row


def run_checks(definitions, args, output, portable, result):
    native_definitions = [row for row in definitions if row["kind"] in native.NATIVE_KINDS]
    if args.mode == "development" and args.jobs > 1:
        runnable_kinds = {"selftests", "release-mocks", "portable"}
        runnable = [i for i, d in enumerate(definitions) if d["kind"] in runnable_kinds]
        if len(runnable) > 1:
            workers = min(args.jobs, 3, len(runnable))
            portable_jobs = max(1, (args.jobs + workers - 1) // workers)
            rows = [None] * len(definitions)
            # Launch longer Python suites first so they overlap with portable Swift groups.
            priority = {"selftests": 0, "release-mocks": 1, "portable": 2}
            ordered = sorted(runnable, key=lambda idx: (priority[definitions[idx]["kind"]], idx))
            cancel_event = threading.Event()
            pool = ThreadPoolExecutor(max_workers=workers)
            try:
                futures = {pool.submit(run_check, definitions[i], args, output, portable,
                                       _portable_jobs=portable_jobs, _cancel_event=cancel_event): i for i in ordered}
                for i, definition in enumerate(definitions):
                    if definition["kind"] not in runnable_kinds:
                        rows[i] = run_check(definition, args, output, portable, None, None, native_definitions)
                for future, idx in futures.items():
                    rows[idx] = future.result()
            except BaseException:
                cancel_event.set()
                pool.shutdown(wait=True, cancel_futures=True)
                raise
            else:
                pool.shutdown(wait=True)
            result["checks"].extend(rows)
            return
    prevalidated_compiled = None
    verified_source_hash = None
    file_cache = None
    host_runtime = None
    host_provenance = None
    testing_helper = None
    testing_helper_env = None
    for definition in definitions:
        if definition["kind"] in native.NATIVE_KINDS and args.mode == "full" and platform.system() == "Darwin" and "native_build" not in result:
            result["native_build"] = compile_native(args, output, result["source_snapshot_sha256"])
            if result["native_build"]["status"] == "passed":
                result["native_discovery"] = discover_native(args, output, result["source_snapshot_sha256"], native_definitions)
                if result["native_discovery"]["status"] == "passed":
                    try:
                        validate_native_build(result["native_build"], output, result["source_snapshot_sha256"], args.jobs)
                        file_cache = {}
                        prevalidated_compiled = native.validate_discovery_receipt(
                            result["native_discovery"], output, result["source_snapshot_sha256"],
                            native_definitions, str(ROOT), str(output), _file_cache=file_cache)
                        verified_source_hash = result["source_snapshot_sha256"]
                    except (Invalid, OSError, ValueError):
                        prevalidated_compiled = None
                        verified_source_hash = None
                        file_cache = None
                    if prevalidated_compiled is not None:
                        try:
                            host_runtime = native.native_app_host.runtime_configuration()
                            host_provenance = native.native_app_host.input_provenance(ROOT, host_runtime)
                            testing_helper = native.native_app_host.swift_testing_helper()
                            testing_helper_env = native.native_app_host.testing_helper_environment(ROOT, host_runtime)
                        except (Invalid, OSError, ValueError, subprocess.SubprocessError):
                            testing_helper = None
                            testing_helper_env = None
        if prevalidated_compiled is not None and definition["kind"] in native.NATIVE_KINDS:
            if host_runtime is None and native.native_app_host.selected([definition]):
                try:
                    host_runtime = native.native_app_host.runtime_configuration()
                    host_provenance = native.native_app_host.input_provenance(ROOT, host_runtime)
                except (Invalid, OSError, ValueError, subprocess.SubprocessError):
                    host_runtime = None
                    host_provenance = None
            result["checks"].append(run_check(
                definition, args, output, portable, result.get("native_build"),
                result.get("native_discovery"), native_definitions,
                verified_source_hash=verified_source_hash, compiled=prevalidated_compiled,
                host_runtime=host_runtime, host_provenance=host_provenance,
                testing_helper=testing_helper, testing_helper_env=testing_helper_env,
                _file_cache=file_cache))
        else:
            result["checks"].append(run_check(definition, args, output, portable, result.get("native_build"),
                                              result.get("native_discovery"), native_definitions))


def discover_native(args, output, source_hash, definitions):
    folder = output / "native-discovery"
    folder.mkdir()
    log = folder / "test.log"
    row = {"status": "failed", "command": [], "exit_code": None, "source_snapshot_sha256": source_hash,
           "artifacts": [], "duration_seconds": 0}
    try:
        require(snapshot(output)["sha256"] == source_hash, "Source changed before native discovery")
        row["command"] = native.discovery_command(str(output))
        code, seconds = execute(row["command"], log, command_timeout(args, native=True))
        row.update(exit_code=code, duration_seconds=seconds)
        row["artifacts"] = [artifact(path, output) for path in (log, folder / "events.jsonl") if path.is_file()]
        row["status"] = "passed"
        native.validate_discovery_receipt(row, output, source_hash, definitions, str(ROOT), str(output))
        require(snapshot(output)["sha256"] == source_hash, "Source changed during native discovery")
    except (Invalid, OSError, ValueError) as error:
        row.update(status="failed", reason=str(error))
        if not log.is_file():
            log.write_text(f"NATIVE DISCOVERY NOT EXECUTED: {error}\n")
        row["artifacts"] = [artifact(path, output) for path in (log, folder / "events.jsonl") if path.is_file()]
    reason = f": {row['reason']}" if row.get("reason") else ""
    print(f"native-discovery: {row['status']}{reason}", flush=True)
    return row


def run_native_check(definition, args, output, native_build, discovery_receipt, all_definitions, selection=None,
                     *, verified_source_hash=None, compiled=None, host_runtime=None, host_provenance=None,
                     testing_helper=None, testing_helper_env=None, _file_cache=None, _cancel_event=None):
    selection = selection or [definition]
    row = {"id": definition["id"], "kind": definition["kind"], "tier": "native-integration", "scope": definition["scope"],
           "status": "not-run", "command": [], "exit_code": None, "tests": 0, "suites": 0,
           "passed_functions": [], "passed_cases": [], "parameter_cases": 0, "artifacts": []}
    if args.mode != "full":
        row["reason"] = "Native checks are separate from portable development; the CI app job still requires them."
        return row
    if platform.system() != "Darwin":
        row.update(status="blocked", reason="Actual production native targets require macOS and Apple SDKs.")
        return row
    if verified_source_hash is None or compiled is None:
        try:
            require(native_build is not None, "Native compiler barrier is missing")
            source_hash = snapshot(output)["sha256"]
            validate_native_build(native_build, output, source_hash, args.jobs)
        except (Invalid, OSError, ValueError) as error:
            row.update(status="blocked", blocker="native-build", reason=str(error))
            return row
        try:
            require(discovery_receipt is not None, "Native compiled discovery is missing")
            compiled = native.validate_discovery_receipt(discovery_receipt, output, source_hash, all_definitions, str(ROOT), str(output))
        except (Invalid, OSError, ValueError) as error:
            row.update(status="blocked", blocker="native-discovery", reason=str(error))
            return row
    if _cancel_event is not None and _cancel_event.is_set():
        raise KeyboardInterrupt("check execution cancelled")
    folder = output / definition["id"]
    folder.mkdir()
    log, events = folder / "test.log", folder / "events.jsonl"
    try:
        use_app_host = native.native_app_host.selected(selection)
        environment = {"ZEUS_QA_ARTIFACT_DIR": str(folder / "native-artifacts")}
        if use_app_host:
            row["command"] = native.run_command(selection, args.jobs, str(output), definition["id"], ROOT)
            if host_runtime is not None:
                environment.update(native.native_app_host.prepare(output, definition["id"],
                                                                  runtime=host_runtime, provenance=host_provenance))
            else:
                environment.update(native.native_app_host.prepare(output, definition["id"]))
        elif testing_helper is not None:
            row["command"] = native.run_command(selection, args.jobs, str(output), definition["id"], ROOT,
                                                testing_helper=testing_helper)
            if testing_helper_env is not None:
                environment.update(testing_helper_env)
            else:
                runtime = host_runtime if host_runtime is not None else native.native_app_host.runtime_configuration()
                environment.update(native.native_app_host.testing_helper_environment(ROOT, runtime))
        else:
            row["command"] = native.run_command(selection, args.jobs, str(output), definition["id"], ROOT)
        # The hosted image leaves Reduce Motion on. This suite requires real playback,
        # so it reuses the app job's disposable profile and restores it before the next suite.
        with ci_motion_profile.hosted_normal_motion(definition["id"]):
            if _cancel_event is not None:
                code, seconds = execute(row["command"], log, command_timeout(args, native=True), environment,
                                        _cancel_event=_cancel_event)
            else:
                code, seconds = execute(row["command"], log, command_timeout(args, native=True), environment)
        row.update(exit_code=code, duration_seconds=seconds)
        count, suites, _ = swift_summary(log.read_text(), code, declared_known_issues(selection))
        if _file_cache is not None:
            metrics = native.execution(events, compiled, selection, _file_cache=_file_cache)
        else:
            metrics = native.execution(events, compiled, selection)
        require((count, suites) == (metrics["tests"], metrics["suites"]), "native text summary differs from qualified execution")
        row.update(metrics, passed_functions=sorted({case["function"] for case in metrics["passed_cases"]}), status="passed")
    except (Invalid, OSError, ValueError, subprocess.SubprocessError) as error:
        row.update(status="failed", reason=str(error))
    for file in [log, events, *sorted((folder / "native-artifacts").rglob("*"))]:
        if file.is_file():
            row["artifacts"].append(artifact(file, output))
    print(f"{row['id']}: {row['status']} ({row['tests']} fully identified tests)", flush=True)
    return row


def consume_trusted_receipt(row, ident, receipt, output):
    """Pass the trusted row only on a strictly valid receipt for the current HEAD; else keep it blocked."""
    try:
        sha = git("rev-parse", "HEAD")
        ids = trusted_ax.validate_receipt(receipt, sha)["test_ids"]
        folder = output / ident
        folder.mkdir()
        copies = [folder / "receipt.json", folder / "events.jsonl"]
        shutil.copyfile(receipt, copies[0])
        shutil.copyfile(receipt.parent / "events.jsonl", copies[1])
        require(trusted_ax.validate_receipt(copies[0], sha)["test_ids"] == ids, "trusted receipt changed while copying")
        row.update(status="passed", command=[TRUSTED_COMMAND], exit_code=0, tests=len(ids), suites=1,
                   passed_functions=[trusted_ax.REQUIRED_FUNCTION], artifacts=[artifact(path, output) for path in copies])
        row.pop("reason")
    except (Invalid, OSError, ValueError, subprocess.SubprocessError) as error:
        row.update(status="blocked", reason=f"trusted Mac receipt rejected: {error}")


def run_check(definition, args, output, portable, native_build=None, discovery_receipt=None, all_definitions=None,
              *, verified_source_hash=None, compiled=None, host_runtime=None, host_provenance=None,
              testing_helper=None, testing_helper_env=None, _file_cache=None,
              _portable_jobs=None, _cancel_event=None):
    ident, kind = definition["id"], definition["kind"]
    if kind in native.NATIVE_KINDS:
        if compiled is not None:
            return run_native_check(definition, args, output, native_build, discovery_receipt, all_definitions or [definition],
                                    verified_source_hash=verified_source_hash, compiled=compiled,
                                    host_runtime=host_runtime, host_provenance=host_provenance,
                                    testing_helper=testing_helper, testing_helper_env=testing_helper_env,
                                    _file_cache=_file_cache, _cancel_event=_cancel_event)
        return run_native_check(definition, args, output, native_build, discovery_receipt, all_definitions or [definition])
    row = {"id": ident, "kind": kind, "tier": definition.get("tier", "contract"),
           "scope": definition["scope"], "status": "not-run", "command": [], "exit_code": None,
           "tests": 0, "suites": 0, "passed_functions": [], "artifacts": []}
    if kind == "unimplemented":
        row.update(status="unimplemented", reason=definition["reason"])
        return row
    if kind == "trusted-native-fixture":
        # Never executed here; the CI app job does not select it. Full mode only consumes a receipt
        # from scripts/trusted-ax-journey.sh, re-validated strictly; development ignores receipts.
        row["reason"] = ("Trusted Mac evidence is required (SwiftUI exposes no in-process accessibility tree); "
                         "run scripts/trusted-ax-journey.sh and pass --trusted-receipt PATH to a full run.")
        if args.mode == "full":
            row["status"] = "blocked"
            receipt = getattr(args, "trusted_receipt", None)
            if receipt is not None:
                consume_trusted_receipt(row, ident, Path(receipt), output)
        return row
    if _cancel_event is not None and _cancel_event.is_set():
        raise KeyboardInterrupt("check execution cancelled")
    folder = output / ident
    folder.mkdir()
    log = folder / "test.log"
    try:
        if kind == "portable":
            package = portable.prepare(folder, definition["group"])
            row["package"] = str(package.relative_to(output))
            xunit = folder / "results.xml"
            swift_jobs = args.jobs if _portable_jobs is None else _portable_jobs
            command = ["swift", "test", "--package-path", str(package), "--jobs", str(swift_jobs),
                       "--xunit-output", str(xunit)]
            scratch_root = os.environ.get("ZEUS_PORTABLE_SCRATCH_ROOT", "").strip()
            if scratch_root:
                root_resolved = ROOT.resolve()
                output_resolved = output.resolve()
                group_scratch = (Path(scratch_root).expanduser() / definition["group"]).resolve()
                overlaps = (
                    group_scratch.is_relative_to(root_resolved)
                    or root_resolved.is_relative_to(group_scratch)
                    or group_scratch.is_relative_to(output_resolved)
                    or output_resolved.is_relative_to(group_scratch)
                )
                if not overlaps:
                    group_scratch.mkdir(parents=True, exist_ok=True)
                    command.extend(["--scratch-path", str(group_scratch)])
        elif kind == "release-mocks":
            command = [sys.executable, "qa/release-scripts/test_release_scripts.py"]
        elif kind == "selftests":
            command = [sys.executable, "-m", "unittest", "discover", "-s", "qa/closed-loop/tests", "-p", "test_*.py", "-v"]
        else:
            raise Invalid("unknown executable checker")
        row["command"] = command
        attempt = 1
        while True:
            exec_env = {"ZEUS_QA_ARTIFACT_DIR": str(folder / "native-artifacts")}
            if _cancel_event is not None:
                code, seconds = execute(command, log, args.timeout, exec_env, _cancel_event=_cancel_event)
            else:
                code, seconds = execute(command, log, args.timeout, exec_env)
            if kind != "portable":
                break
            log_text = log.read_text()
            structured = swift_testing_xunit_path(xunit)
            # A recorded failure is never rerun into a later pass. Only an exit-0 log that
            # lost lines and records no failure may be rerun. That rerun's log still has to
            # be complete before anything is called a pass.
            recorded_failure = code != 0 or swift_log_has_failure(log_text) or swift_xunit_records_failure(structured)
            if recorded_failure or attempt == PORTABLE_LOG_ATTEMPTS or swift_log_complete(log_text):
                break
            shutil.copyfile(log, folder / f"test.attempt-{attempt}.log")
            if structured.is_file() and not structured.is_symlink():
                shutil.copyfile(structured, folder / f"results.attempt-{attempt}.xml")
            attempt += 1
        row.update(exit_code=code, duration_seconds=seconds)
        if kind == "portable":
            structured = swift_testing_xunit_path(xunit)
            log_text = log.read_text()
            if code == 0 and not swift_log_has_failure(log_text):
                require(swift_log_complete(log_text),
                        "portable console log is incomplete; an incomplete log is not a pass")
            count, suites, functions = swift_structured_results(read_swift_testing_xunit(structured), code, log_text)
        else:
            count, suites, functions = (python_summary if kind in {"selftests", "release-mocks"} else swift_summary)(log.read_text(), code)
        row.update(tests=count, suites=suites, passed_functions=functions)
        if kind == "portable":
            # Recreate from current repository after execution; catches omission,
            # stale manifests and any edits to the actual compiled source snapshot.
            with tempfile.TemporaryDirectory(prefix="zeus-receipt-verify-") as tmp:
                expected = portable.prepare(Path(tmp), definition["group"])
                manifest_matches(package, expected)
            row["artifacts"].append(artifact(package / "validation-manifest.json", output))
        row["status"] = "passed"
    except (Invalid, OSError, ValueError) as error:
        row.update(status="failed", reason=str(error))
    if log.is_file():
        row["artifacts"].append(artifact(log, output))
    for prior in sorted(folder.glob("test.attempt-*.log")):
        if prior.is_file() and not prior.is_symlink():
            row["artifacts"].append(artifact(prior, output))
    if kind == "portable":
        structured = swift_testing_xunit_path(folder / "results.xml")
        if structured.is_file():
            row["artifacts"].append(artifact(structured, output))
    for file in sorted((folder / "native-artifacts").rglob("*")):
        if file.is_file():
            row["artifacts"].append(artifact(file, output))
    print(f"{ident}: {row['status']} ({row['tests']} tests)", flush=True)
    return row


def evaluate_registry(registry, checks, output):
    rows = []
    for entry in registry:
        check = checks[entry["check"]]
        status, reason = check["status"], check.get("reason", "")
        if status == "passed":
            try:
                case_passed(entry["guard"], check, output)
            except (Invalid, OSError, ValueError) as error:
                status, reason = "failed", str(error)
        rows.append({"id": entry["id"], "check": entry["check"], "status": status, "reason": reason})
    return rows


def finish(args, output, result):
    save(output / "result.json", result)
    candidates = [{"check": r["id"], "status": r["status"], "reason": r.get("reason", ""),
                   "tested_sha": result.get("tested_sha"), "source_snapshot_sha256": result.get("source_snapshot_sha256"),
                   "command": r["command"], "artifacts": r["artifacts"],
                   "required_action": "Reproduce, repair, and add a real type/lint/test guard to qa/regressions.json; do not mark this candidate as resolved evidence."}
                  for r in result.get("checks", []) if r["status"] == "failed"]
    if result.get("native_build", {}).get("status") == "failed":
        build = result["native_build"]
        candidates.append({"check": "native-build", "status": "failed", "reason": build.get("reason", ""),
                           "tested_sha": result.get("tested_sha"), "source_snapshot_sha256": build["source_snapshot_sha256"],
                           "command": build["command"], "artifacts": build["artifacts"],
                           "required_action": "Repair the shared compiler failure before rerunning native fixtures; blocked fixtures are not passing evidence."})
    save(output / "regression-candidates.json", {"schema_version": 1, "failures": candidates})
    lines = [f"Zeus {args.mode}: {result['status']}", "", f"Tested SHA: {result.get('tested_sha', 'unknown')}",
             f"Source snapshot: {result.get('source_snapshot_sha256', 'unavailable')}",
             f"Fully accepted checklist items: {sum(f['status'] == 'passed' for f in result.get('features', []))}/{len(result.get('features', []))}",
             f"Release ready: {str(result.get('release_ready', False)).lower()}", "",
             "Development success establishes only its executed guards. Native fixtures are not device proof.", ""]
    if "native_build" in result:
        lines.extend([f"Native compiler barrier: {result['native_build']['status']}",
                      f"Compiler log: native-build/build.log — {result['native_build'].get('reason', 'current-source compilation completed')}", ""])
    for feature in result.get("features", []):
        lines.append(f"- {feature['id']} {feature['title']}: {feature['status']}")
        lines.extend(f"  - {o['id']}: {o['status']} — {o.get('reason') or o['check']}" for o in feature["obligations"])
    if result.get("errors"):
        lines.extend(["", *result["errors"]])
    (output / "summary.md").write_text("\n".join(lines) + "\n")
    build = result.get("native_build")
    if isinstance(build, dict) and build.get("status") not in (None, "passed"):
        print(f"native-build: {build.get('status')} ({build.get('reason', 'unknown')})", flush=True)
    for error in result.get("errors") or []:
        text = error if len(error) <= 1500 else error[:1500] + "…"
        print(f"CLOSED_LOOP error: {text}", flush=True)
    print(f"CLOSED_LOOP status={result['status']} mode={args.mode} tests={result.get('totals', {}).get('tests', 0)}", flush=True)
    return 0 if result["status"] == "passed" else 1


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", required=True, choices=("development", "full"))
    parser.add_argument("--output", required=True, type=Path, help="New directory; never overwrite old evidence")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--timeout", type=int, default=1800, help="Per-check seconds; timeout is failure")
    parser.add_argument("--native-timeout", type=int, default=None,
                        help="Seconds for the native compiler, discovery and each native suite. Defaults to --timeout. Timeout is failure.")
    parser.add_argument("--trusted-receipt", type=Path,
                        help="Full mode only: receipt.json from scripts/trusted-ax-journey.sh for this exact clean HEAD")
    args = parser.parse_args(argv)
    if args.jobs < 1 or args.timeout < 1 or (args.native_timeout is not None and args.native_timeout < 1):
        parser.error("jobs and timeout must be positive")
    output = args.output.expanduser().resolve()
    output.mkdir(parents=True, exist_ok=False)
    result = {"schema_version": 1, "mode": args.mode, "status": "failed", "release_ready": False,
              "started_at": datetime.now(timezone.utc).isoformat(), "host": platform.platform(), "platform": sys.platform,
              "repository": str(ROOT), "output_directory": str(output),
              "checks": [], "features": [], "regressions": [], "totals": {"tests": 0, "suites": 0}, "errors": []}
    try:
        tested_sha = git("rev-parse", "HEAD")
        result.update(tested_sha=tested_sha, head_sha=os.environ.get("ZEUS_HEAD_SHA", tested_sha),
                      dirty=bool(git("status", "--porcelain")))
        require(os.environ.get("ZEUS_TESTED_SHA", tested_sha) == tested_sha, "ZEUS_TESTED_SHA does not identify the actual checkout")
        require(re.fullmatch(r"[0-9a-f]{40}", result["head_sha"]), "invalid head SHA")
        before = snapshot(output)
        result["source_snapshot_sha256"] = before["sha256"]
        save(output / "source-manifest.json", before)
        result["source_manifest"] = artifact(output / "source-manifest.json", output)
        portable = portable_module()
        feature_map = load(ROOT / "qa/feature-map.json")
        definitions = validate_map(feature_map, portable)
        registry = validate_registry(load(ROOT / "qa/regressions.json"), definitions)
        result["map_sha256"] = digest((ROOT / "qa/feature-map.json").read_bytes())
        result["registry_sha256"] = digest((ROOT / "qa/regressions.json").read_bytes())
        selftest = {"id": "closed-loop-selftests", "kind": "selftests", "scope": "Runner/schema/receipt/aggregate rejection regressions."}
        run_checks([selftest, *definitions.values()], args, output, portable, result)
        checks = {row["id"]: row for row in result["checks"]}
        result["features"] = evaluate_features(feature_map, checks, output)
        result["regressions"] = evaluate_registry(registry, checks, output)
        result["totals"] = {key: sum(r[key] for r in result["checks"]) for key in ("tests", "suites")}
        required = {"closed-loop-selftests"} | {c["id"] for c in definitions.values() if args.mode == "full" or c["kind"] in {"portable", "release-mocks"}}
        bad = [c["id"] for c in result["checks"] if c["id"] in required and c["status"] != "passed"]
        # A passing group cannot hide a removed/not-executed feature or regression case.
        bad += [o["id"] for f in result["features"] for o in f["obligations"] if o["check"] in required and o["status"] != "passed"]
        bad += [r["id"] for r in result["regressions"] if r["check"] in required and r["status"] != "passed"]
        require(snapshot(output) == before, "Repository input changed while checks ran; rerun on a stable snapshot")
        require(git("rev-parse", "HEAD") == tested_sha, "Checkout changed while checks ran")
        result["release_ready"] = args.mode == "full" and all(f["status"] == "passed" for f in result["features"])
        # A failed compiler or discovery barrier is a failure even when no check row is named "failed".
        # Blocked native rows already fail full mode; this keeps the barrier itself from being dropped.
        if result.get("native_build", {}).get("status") == "failed":
            bad.insert(0, "native-build")
        discovery = result.get("native_discovery")
        if isinstance(discovery, dict) and discovery.get("status") != "passed":
            bad.insert(0, "native-discovery")
        if bad:
            result["errors"].append("Unmet required checks/cases: " + ", ".join(bad))
        result["status"] = "passed" if not bad else "failed"
    except (Invalid, OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        result["errors"].append(str(error))
    result["finished_at"] = datetime.now(timezone.utc).isoformat()
    return finish(args, output, result)


if __name__ == "__main__":
    raise SystemExit(main())
