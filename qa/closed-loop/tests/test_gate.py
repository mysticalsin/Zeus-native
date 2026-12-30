import copy
import contextlib
import io
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


SPEC = importlib.util.spec_from_file_location("zeus_required_gate", Path(__file__).resolve().parents[1] / "gate.py")
gate = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(gate)


def _copy_fixture_tree(src: Path, dst: Path, hardlink_portable: bool = False):
    """Clone the immutable class fixture into a fresh per-test root; portable packages use read-only hardlinks."""
    dst.mkdir(parents=True, exist_ok=True)
    for root_str, dirs, files in os.walk(src):
        rel = Path(root_str).relative_to(src)
        target_dir = dst / rel
        target_dir.mkdir(parents=True, exist_ok=True)
        in_portable = hardlink_portable and len(rel.parts) >= 3 and rel.parts[0] == "zeus-check-feature-map" and rel.parts[1].startswith("portable-")
        for name in files:
            s = Path(root_str) / name
            t = target_dir / name
            if in_portable:
                os.link(s, t)
            else:
                shutil.copy2(s, t)


class RequiredGateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Hashing every tracked file and building 25 portable packages per test repeats identical work ~2,500 times.
        # Build one immutable baseline fixture and one read-only expected portable package per (group, platform) once
        # for the class: every test still mutates an isolated copy and runs full real manifest/hash/tamper checks.
        cls.class_tmp = tempfile.TemporaryDirectory(prefix="zeus-gate-class-")
        cls.addClassCleanup(cls.class_tmp.cleanup)
        base = Path(cls.class_tmp.name)
        cls.snapshot_output = base / "snapshot"
        cls.snapshot_output.mkdir()
        policy = gate.policy_modules()
        cls.frozen_snapshot = policy[1].source_snapshot(policy[0], cls.snapshot_output)
        cls.expected_root = base / "expected"
        cls.expected_root.mkdir()
        cls.expected_packages = {}
        cls.real_prepare = policy[2].prepare

        def cached_prepare(output, group, *, platform_name=None):
            plat = platform_name or ("linux" if sys.platform.startswith("linux") else sys.platform)
            key = (group, plat)
            cached = cls.expected_packages.get(key)
            if cached is None:
                slot = cls.expected_root / f"{plat}-{group}"
                slot.mkdir(parents=True, exist_ok=True)
                cached = cls.real_prepare(slot, group, platform_name=plat)
                for p in cached.rglob("*"):
                    if p.is_file():
                        os.chmod(p, 0o444)
                cls.expected_packages[key] = cached
            return cached

        cls.cached_prepare = staticmethod(cached_prepare)
        cls.sha = "a" * 40
        cls.head = "b" * 40
        cls.template_inputs = base / "template-inputs"
        cls.template_inputs.mkdir()
        with patch.object(gate, "policy_modules", return_value=policy), \
             patch.object(policy[1], "source_snapshot", return_value=cls.frozen_snapshot):
            cls.frozen_policy = gate.load_policy()
            cls._build_template(cls.template_inputs, policy)

    @classmethod
    def _build_template(cls, inputs: Path, policy):
        repo, contracts, portable = policy
        native_validator = gate.native_evidence_module()
        _, _, _, feature_map, definitions, registry = cls.frozen_policy
        for job, checks in gate.REQUIRED.items():
            root = inputs / f"zeus-check-{job}"
            root.mkdir()
            if job == "feature-map":
                result = cls._make_feature_result_into(root, repo, contracts, portable, native_validator, feature_map, definitions, registry)
                (root / "result.json").write_text(json.dumps(result))
                files = ["result.json"]
            else:
                for check in checks:
                    (root / f"{check}.log").write_text("command passed\n")
                lines = {"app": "Test run with 2 tests in 1 suite passed",
                         "extension": "# tests 3\n# pass 3\n# fail 0\n# cancelled 0\n# skipped 0\n# todo 0",
                         "release-scripts": "Ran 13 tests in 1.0s\nOK"}
                (root / "test.log").write_text(lines[job] + "\n")
                if job == "app":
                    (root / "build.log").write_text("Build complete! (1.0s)\n")
                    (root / "bundle.log").write_text("Build complete! (1.0s)\nBuilt build/Zeus.app\n")
                    kinds = native_validator.NATIVE_KINDS
                    cases = [case for feature in feature_map["features"] for obligation in feature["obligations"]
                             if definitions[obligation["check"]]["kind"] in kinds for case in obligation["cases"]]
                    cases += [row["guard"] for row in registry if row["check"] in definitions and definitions[row["check"]]["kind"] in kinds]
                    cases = list({(case["file"], case["function"]): case for case in cases}.values())
                    folder = root / "native-evidence"
                    folder.mkdir()
                    (folder / "result.json").write_text(json.dumps({
                        "tested_sha": cls.sha, "head_sha": cls.head,
                        "metrics": {"tests": len(cases), "passed_cases": cases},
                    }))
                if job == "extension":
                    ext_policy = gate.load_object(Path(gate.__file__).resolve().parents[2] / "qa/extension-regressions.json")
                    names = ext_policy["required_tests"]
                    log = "".join(f"ok {index} - {name}\n" for index, name in enumerate(names, 1))
                    log += f"# tests {len(names)}\n# pass {len(names)}\n# fail 0\n# cancelled 0\n# skipped 0\n# todo 0\n"
                    (root / "test.log").write_text(log)
                    (root / "audit.log").write_text(json.dumps({"auditReportVersion": 2, "metadata": {"vulnerabilities": {
                        "info": 0, "low": 0, "moderate": 0, "high": 0, "critical": 0, "total": 0}}}))
                files = sorted(gate.job_artifacts(job))
            (root / "job.json").write_text(json.dumps({
                "schema_version": 1, "job": job, "tested_sha": cls.sha, "expected_sha": cls.sha,
                "head_sha": cls.head, "run_id": "42", "run_attempt": "1",
                "checks": {check: "success" for check in checks},
                "files": {name: {"sha256": gate.digest(root / name), "bytes": (root / name).stat().st_size} for name in files},
            }))

    @classmethod
    def _make_feature_result_into(cls, root, repo, contracts, portable, native_validator, feature_map, definitions, registry):
        functions = {ident: set() for ident in ["closed-loop-selftests", *definitions]}
        functions["closed-loop-selftests"].add("test_synthetic_contract")
        for feature in feature_map["features"]:
            for obligation in feature["obligations"]:
                functions[obligation["check"]].update(case["function"] for case in obligation["cases"])
        for entry in registry:
            functions[entry["check"]].add(entry["guard"]["function"])
        checks = []
        for ident, definition in [("closed-loop-selftests", {"kind": "selftests"}), *definitions.items()]:
            kind = definition["kind"]
            row = {"id": ident, "kind": kind, "status": "not-run", "command": [], "exit_code": None,
                   "tests": 0, "suites": 0, "passed_functions": [], "artifacts": []}
            if kind == "unimplemented":
                row.update(status="unimplemented", reason=definition["reason"])
            elif kind not in native_validator.NATIVE_KINDS and kind != "trusted-native-fixture":
                folder = root / ident
                folder.mkdir()
                names = sorted(functions[ident])
                row.update(status="passed", command=["swift", "test"], exit_code=0, tests=len(names),
                           suites=1, passed_functions=names)
                if kind == "portable":
                    cached = cls.cached_prepare(folder, definition["group"])
                    package = folder / definition["group"]
                    for r_str, _, fns in os.walk(cached):
                        rel = Path(r_str).relative_to(cached)
                        dst_dir = package / rel
                        dst_dir.mkdir(parents=True, exist_ok=True)
                        for fn in fns:
                            os.link(os.path.join(r_str, fn), dst_dir / fn)
                    row["package"] = str(package.relative_to(root))
                    row["artifacts"].append({"path": str((package / "validation-manifest.json").relative_to(root)),
                                             "sha256": gate.digest(package / "validation-manifest.json")})
                    log = "".join(f"✔ Test {name}() passed after 0.001 seconds.\n" for name in names)
                    log += f"✔ Test run with {len(names)} tests in 1 suite passed after 0.1 seconds.\n"
                    cases = "\n".join(f'    <testcase classname="Fixture" name="{name}()" time="0.001" />' for name in names)
                    xunit = (f'<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n'
                             f'  <testsuite name="TestResults" errors="0" tests="{len(names)}" failures="0" skipped="0" time="0.001">\n'
                             f'{cases}\n  </testsuite>\n</testsuites>\n')
                    (folder / "results-swift-testing.xml").write_text(xunit)
                    row["artifacts"].append({"path": str((folder / "results-swift-testing.xml").relative_to(root)),
                                             "sha256": gate.digest(folder / "results-swift-testing.xml")})
                else:
                    log = "".join(f"{name} (Fixture) ... ok\n" for name in names)
                    log += f"Ran {len(names)} tests in 0.1s\nOK\n"
                (folder / "test.log").write_text(log)
                row["artifacts"].append({"path": str((folder / "test.log").relative_to(root)),
                                         "sha256": gate.digest(folder / "test.log")})
            checks.append(row)
        by_id = {check["id"]: check for check in checks}
        source_manifest = contracts.source_snapshot(repo, root)
        (root / "source-manifest.json").write_text(json.dumps(source_manifest))
        return {"schema_version": 1, "status": "passed", "mode": "development", "tested_sha": cls.sha,
                "head_sha": cls.head, "source_snapshot_sha256": source_manifest["sha256"], "release_ready": False,
                "errors": [],
                "platform": "linux" if sys.platform.startswith("linux") else "darwin",
                "source_manifest": {"path": "source-manifest.json", "sha256": gate.digest(root / "source-manifest.json")},
                "map_sha256": gate.digest(repo / "qa/feature-map.json"), "registry_sha256": gate.digest(repo / "qa/regressions.json"),
                "checks": checks, "features": contracts.evaluate_features(feature_map, by_id, root),
                "totals": {"tests": sum(check["tests"] for check in checks)}}

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="zeus-gate-")
        self.addCleanup(self.temporary.cleanup)
        self.inputs = Path(self.temporary.name)
        self.sha = RequiredGateTests.sha
        self.head = RequiredGateTests.head
        # Freeze only the source-snapshot, immutable policy, and expected-package providers for unit isolation.
        # The gate still compares every manifest/hash and runs real manifest_matches across every portable package.
        policy = self.frozen_policy[:3]
        self.source_snapshot = self.frozen_snapshot
        provider = patch.object(gate, "policy_modules", return_value=policy)
        provider.start()
        self.addCleanup(provider.stop)
        load_provider = patch.object(gate, "load_policy", return_value=self.frozen_policy)
        load_provider.start()
        self.addCleanup(load_provider.stop)
        source_provider = patch.object(policy[1], "source_snapshot", return_value=self.source_snapshot)
        source_provider.start()
        self.addCleanup(source_provider.stop)
        prepare_provider = patch.object(policy[2], "prepare", side_effect=self.cached_prepare)
        prepare_provider.start()
        self.addCleanup(prepare_provider.stop)
        # Native stream parsing has its own real-parser suite. Aggregate fixtures
        # isolate that boundary but retain receipt identity, artifact and guard checks.
        self.native_validator = gate.native_evidence_module()
        native_provider = patch.object(self.native_validator, "validate_receipt", side_effect=self.verify_native_fixture, create=True)
        self.native_receipt_mock = native_provider.start()
        self.addCleanup(native_provider.stop)
        self.needs = {job: {"result": "success"} for job in gate.REQUIRED}
        _copy_fixture_tree(self.template_inputs, self.inputs, hardlink_portable=True)

    def verify_native_fixture(self, root, expected_sha, head_sha, definitions, repo):
        value = json.loads((root / "result.json").read_text())
        if value["tested_sha"] != expected_sha or value["head_sha"] != head_sha:
            raise ValueError("native fixture belongs to another tested/head SHA")
        return value["metrics"]

    def update_native(self, change):
        path = self.root("app") / "native-evidence/result.json"
        value = json.loads(path.read_text())
        change(value)
        self.write(path, value)
        self.refresh_file("app", "native-evidence/result.json")

    def write(self, path, value):
        path.write_text(json.dumps(value))

    def root(self, job):
        return self.inputs / f"zeus-check-{job}"

    def update_receipt(self, job, change):
        path = self.root(job) / "job.json"
        value = json.loads(path.read_text())
        change(value)
        self.write(path, value)

    def refresh_file(self, job, name):
        path = self.root(job) / name
        self.update_receipt(job, lambda receipt: receipt["files"].update({name: {"sha256": gate.digest(path), "bytes": path.stat().st_size}}))

    def update_map(self, change):
        path = self.root("feature-map") / "result.json"
        value = json.loads(path.read_text())
        change(value)
        self.write(path, value)
        self.refresh_file("feature-map", "result.json")

    def evaluate(self, mode="development"):
        return gate.evaluate(self.needs, self.inputs, self.sha, self.head, "42", "1", mode)

    def assert_blocked(self):
        result = self.evaluate()
        self.assertEqual(result["status"], "failed", result)
        self.assertTrue(result["errors"])

    def test_complete_current_revision_evidence_passes(self):
        result = self.evaluate()
        self.assertEqual(result["status"], "passed", result)
        self.assertGreater(result["jobs"]["feature-map"]["tests"], 0)

    def trusted_check(self):
        result = json.loads((self.root("feature-map") / "result.json").read_text())
        row = next(row for row in result["checks"] if row["kind"] == "trusted-native-fixture")
        self.assertEqual(row["status"], "not-run")
        return row["id"]

    def test_trusted_check_is_not_run_in_development_and_cannot_claim_evidence(self):
        ident = self.trusted_check()
        self.assertEqual(self.evaluate()["status"], "passed")
        claims = (dict(status="passed"), dict(exit_code=0), dict(tests=1), dict(command=["swift", "test"]),
                  dict(artifacts=[{"path": "test.log", "sha256": "0" * 64}]))
        for claim in claims:
            with self.subTest(claim=claim):
                self.update_map(lambda value: next(row for row in value["checks"] if row["id"] == ident).update(claim))
                self.assert_blocked()
                self.update_map(lambda value: next(row for row in value["checks"] if row["id"] == ident).update(
                    status="not-run", exit_code=None, tests=0, command=[], artifacts=[]))

    def test_trusted_check_fails_closed_in_full_mode_without_a_receipt(self):
        # An unexecuted check set fails on its first required row; the trusted row's own exact
        # reason is asserted in test_trusted_receipt.
        self.trusted_check()
        self.update_map(lambda value: value.update(mode="full"))
        result = self.evaluate("full")
        self.assertEqual(result["status"], "failed", result)
        self.assertTrue(result["errors"], result)

    def test_production_compiler_diagnostics_block_despite_successful_steps_and_tests(self):
        path = self.root("app") / "build.log"
        for diagnostic in (
            'Internal Error: dataCorrupted(Swift.DecodingError.Context(debugDescription: "Corrupted JSON"))',
            "/source/Zeus.swift:375:7: error: unresolved identifier",
        ):
            with self.subTest(diagnostic=diagnostic):
                path.write_text(diagnostic + "\nBuild complete! (1.0s)\n")
                self.refresh_file("app", "build.log")
                result = self.evaluate()
                self.assertEqual(result["status"], "failed", result)
                self.assertTrue(any("compiler log contains failure" in error for error in result["errors"]), result)

    def test_bundle_compiler_diagnostics_block_despite_successful_packaging(self):
        path = self.root("app") / "bundle.log"
        path.write_text('Internal Error: dataCorrupted("Corrupted JSON")\nBuild complete! (1.0s)\nBuilt build/Zeus.app\n')
        self.refresh_file("app", "bundle.log")
        result = self.evaluate()
        self.assertEqual(result["status"], "failed", result)
        self.assertTrue(any("compiler log contains failure" in error for error in result["errors"]), result)

    def test_extension_requires_named_regressions_despite_positive_summary(self):
        path = self.root("extension") / "test.log"
        original = path.read_text()
        for changed in [re.sub(r"^ok 1 - .+$", "ok 1 - an unrelated test", original, flags=re.MULTILINE),
                        original + original.splitlines()[0] + "\n"]:
            path.write_text(changed)
            self.refresh_file("extension", "test.log")
            self.assert_blocked()

    def test_extension_audit_cannot_be_missing_forged_or_contain_blocking_findings(self):
        path = self.root("extension") / "audit.log"
        baseline = json.loads(path.read_text())
        for change in [{}, {"auditReportVersion": 2, "error": {"message": "registry unavailable"}},
                       {"auditReportVersion": 2, "metadata": {"vulnerabilities": {
                           "info": 0, "low": 0, "moderate": 1, "high": 0, "critical": 0, "total": 1}}}]:
            self.write(path, change)
            self.refresh_file("extension", "audit.log")
            self.assert_blocked()
        self.write(path, baseline)
        self.refresh_file("extension", "audit.log")
        path.unlink()
        self.assert_blocked()

    def use_ancestor_alias(self):
        alias_directory = tempfile.TemporaryDirectory(prefix="zeus-gate-ancestor-")
        self.addCleanup(alias_directory.cleanup)
        alias = Path(alias_directory.name) / "var"
        alias.symlink_to(self.inputs.parent.resolve(), target_is_directory=True)
        self.inputs = alias / self.inputs.name
        self.assertNotEqual(self.inputs.absolute(), self.inputs.resolve())

    def test_trusted_output_ancestor_alias_accepts_valid_packages(self):
        # Models macOS /var -> /private/var without editing the host filesystem.
        self.use_ancestor_alias()
        result = self.evaluate()
        self.assertEqual(result["status"], "passed", result)

    def test_ancestor_alias_does_not_allow_child_package_symlinks_or_escape(self):
        self.use_ancestor_alias()
        result = json.loads((self.root("feature-map") / "result.json").read_text())
        package = next(row["package"] for row in result["checks"] if row["kind"] == "portable")
        source = self.root("feature-map") / package / "Package.swift"
        outside = self.inputs.parent / (self.inputs.name + "-redirected.swift")
        outside.write_bytes(source.read_bytes())
        self.addCleanup(outside.unlink)
        source.unlink()
        source.symlink_to(outside)
        blocked = self.evaluate()
        self.assertEqual(blocked["status"], "failed", blocked)
        self.assertTrue(any("source package is redirected" in error for error in blocked["errors"]), blocked)
        source.unlink()
        source.write_bytes(outside.read_bytes())
        self.update_map(lambda value: next(row for row in value["checks"] if row["kind"] == "portable").update(package="../outside"))
        self.assert_blocked()

    def test_any_non_success_prerequisite_blocks(self):
        for job in gate.REQUIRED:
            for result in ("failure", "cancelled", "skipped", "timed_out", "neutral", "", "SUCCESS", "true", True, False, None, {"result": "success"}):
                with self.subTest(job=job, result=result):
                    self.needs[job]["result"] = result
                    self.assert_blocked()
            self.needs[job]["result"] = "success"

    def test_missing_unexpected_and_non_object_job_sets_block(self):
        original = copy.deepcopy(self.needs)
        for job in gate.REQUIRED:
            self.needs = copy.deepcopy(original)
            del self.needs[job]
            self.assert_blocked()
        self.needs = dict(original, optional={"result": "success"})
        self.assert_blocked()
        for bad in (None, [], "success", True):
            self.needs = bad
            self.assert_blocked()

    def test_success_job_cannot_hide_skipped_or_missing_commands(self):
        self.update_receipt("app", lambda r: r["checks"].update(test="skipped"))
        self.assert_blocked()
        self.update_receipt("app", lambda r: r["checks"].pop("test"))
        self.assert_blocked()

    def test_missing_artifact_blocks_even_when_jobs_succeed(self):
        (self.root("app") / "test.log").unlink()
        self.assert_blocked()

    def test_missing_or_malformed_receipt_blocks(self):
        (self.root("extension") / "job.json").write_text("not JSON")
        self.assert_blocked()
        (self.root("extension") / "job.json").unlink()
        self.assert_blocked()

    def test_wrong_revision_head_or_run_cannot_be_reused(self):
        path = self.root("app") / "job.json"
        original = path.read_text()
        for field, value in (("tested_sha", "d" * 40), ("head_sha", "d" * 40), ("expected_sha", "d" * 40),
                             ("run_id", "41"), ("run_attempt", "2"), ("job", "another")):
            with self.subTest(field=field):
                path.write_text(original)
                self.update_receipt("app", lambda r: r.update({field: value}))
                self.assert_blocked()

    def test_tampered_test_log_blocks(self):
        (self.root("release-scripts") / "test.log").write_text("Ran 100 tests in 1s\nOK\n")
        self.assert_blocked()

    def test_zero_tests_is_not_green(self):
        native_path = self.root("app") / "native-evidence/result.json"
        original_native = native_path.read_text()
        self.update_native(lambda value: value["metrics"].update(tests=0))
        self.assert_blocked()
        native_path.write_text(original_native)
        self.refresh_file("app", "native-evidence/result.json")
        for job, line in (("extension", "# tests 0\n"), ("release-scripts", "Ran 0 tests in 1.0s\nOK\n")):
            with self.subTest(job=job):
                log = self.root(job) / "test.log"
                original = log.read_text()
                log.write_text(line)
                self.refresh_file(job, "test.log")
                try:
                    self.assert_blocked()
                finally:
                    log.write_text(original)
                    self.refresh_file(job, "test.log")

    def test_real_swift_testing_and_node_summary_formats(self):
        path = self.root("app") / "test.log"
        path.write_text("Executed 0 tests, with 0 failures\n✔ Test run with 20 tests in 2 suites passed after 0.1 seconds.\n")
        self.assertEqual(gate.positive_test_count("app", path), 20)
        path.write_text("ℹ tests 12\nℹ pass 12\nℹ fail 0\nℹ cancelled 0\nℹ skipped 0\nℹ todo 0\n")
        self.assertEqual(gate.positive_test_count("extension", path), 12)

    def test_failed_or_skipped_test_summaries_do_not_pass(self):
        cases = (("extension", "# tests 3\n# pass 2\n# fail 0\n# cancelled 0\n# skipped 1\n# todo 0\n"),
                 ("release-scripts", "Ran 3 tests in 1.0s\nFAILED (failures=1)\n"))
        for job, text in cases:
            with self.subTest(job=job):
                log = self.root(job) / "test.log"
                original = log.read_text()
                log.write_text(text)
                self.refresh_file(job, "test.log")
                try:
                    self.assert_blocked()
                finally:
                    log.write_text(original)
                    self.refresh_file(job, "test.log")

    def test_duplicate_json_keys_and_nonfinite_numbers_are_rejected(self):
        for text in ('{"status":"failed","status":"passed"}', '{"tests":NaN}', '{"tests":Infinity}'):
            with self.subTest(text=text):
                with self.assertRaises(ValueError):
                    gate.load_json(text)

    def test_feature_map_false_green_values_and_totals_block(self):
        original = (self.root("feature-map") / "result.json").read_text()
        changes = [lambda r: r.update(status="skipped"), lambda r: r.update(schema_version=True),
                   lambda r: r.update(release_ready="true"), lambda r: r["checks"][0].update(exit_code=False),
                   lambda r: r["checks"][0].update(tests=True), lambda r: r["checks"][0].update(status="skipped"),
                   lambda r: r.update(checks=[]), lambda r: r.update(features=[]),
                   lambda r: r["totals"].update(tests=999), lambda r: r.update(tested_sha="d" * 40),
                   lambda r: r["checks"].append(copy.deepcopy(r["checks"][0]))]
        for change in changes:
            with self.subTest(change=change):
                (self.root("feature-map") / "result.json").write_text(original)
                self.update_map(change)
                self.assert_blocked()

    def test_feature_map_evidence_must_exist_and_match(self):
        (self.root("feature-map") / "closed-loop-selftests/test.log").write_text("changed")
        self.assert_blocked()

    def test_incomplete_portable_log_is_not_a_pass(self):
        root = self.root("feature-map")
        result = json.loads((root / "result.json").read_text())
        row = next(item for item in result["checks"] if item["kind"] == "portable")
        log = root / row["id"] / "test.log"
        text = log.read_text()
        newline = text.find("\n")
        self.assertGreater(newline, 0)
        log.write_text(text[newline + 1:])
        digest = gate.digest(log)
        for entry in row["artifacts"]:
            if entry["path"].endswith("/test.log") or entry["path"] == "test.log":
                entry["sha256"] = digest
        self.write(root / "result.json", result)
        self.refresh_file("feature-map", "result.json")
        blocked = self.evaluate()
        self.assertEqual(blocked["status"], "failed", blocked)
        self.assertTrue(any("incomplete" in error for error in blocked["errors"]), blocked)

    def test_a_failed_attempt_log_cannot_be_hidden_by_a_later_pass(self):
        root = self.root("feature-map")
        result = json.loads((root / "result.json").read_text())
        row = next(item for item in result["checks"] if item["kind"] == "portable")
        prior = root / row["id"] / "test.attempt-1.log"
        prior.write_text("✘ Test hidden() recorded an issue: flake\n✘ Test run with 1 test failed after 0.1 seconds.\n")
        row["artifacts"].append({"path": str(prior.relative_to(root)), "sha256": gate.digest(prior)})
        self.write(root / "result.json", result)
        self.refresh_file("feature-map", "result.json")
        blocked = self.evaluate()
        self.assertEqual(blocked["status"], "failed", blocked)
        self.assertTrue(any("failed attempt" in error for error in blocked["errors"]), blocked)

    def test_pass_receipt_cannot_carry_errors(self):
        self.update_map(lambda value: value.update(errors=["flake accepted as pass"]))
        blocked = self.evaluate()
        self.assertEqual(blocked["status"], "failed", blocked)
        self.assertTrue(any("recording errors" in error for error in blocked["errors"]), blocked)

    def test_missing_native_guard_blocks_despite_other_passing_tests(self):
        _, _, _, feature_map, definitions, _ = gate.load_policy()
        case = next(case for feature in feature_map["features"] for obligation in feature["obligations"]
                    if definitions[obligation["check"]]["kind"] in self.native_validator.NATIVE_KINDS for case in obligation["cases"])
        self.update_native(lambda value: value["metrics"].update(passed_cases=[row for row in value["metrics"]["passed_cases"]
                                                                             if row != case]))
        result = self.evaluate()
        self.assertEqual(result["status"], "failed", result)
        self.assertTrue(any("qualified executed identity" in error for error in result["errors"]), result)

    def test_native_receipt_missing_stale_or_changed_cannot_use_console_totals(self):
        path = self.root("app") / "native-evidence/result.json"
        original = path.read_text()
        self.update_native(lambda value: value.update(tested_sha="d" * 40))
        self.assert_blocked()
        path.write_text(original)
        self.refresh_file("app", "native-evidence/result.json")
        path.write_text(original + " ")
        self.assert_blocked()
        path.unlink()
        self.assert_blocked()

    def test_native_stream_validation_failure_propagates_to_aggregate(self):
        self.native_receipt_mock.side_effect = ValueError("compiled selected cases were omitted from native events")
        result = self.evaluate()
        self.assertEqual(result["status"], "failed", result)
        self.assertTrue(any("omitted from native events" in error for error in result["errors"]), result)
        self.native_receipt_mock.assert_called_once()
        args, kwargs = self.native_receipt_mock.call_args
        self.assertEqual(args[1:3], (self.sha, self.head))
        self.assertIn("repo", kwargs)
        self.assertTrue(any(row["kind"] == "native-module" and row["module"] == "ZeusCoreTests" for row in args[3]))

    def test_missing_or_changed_feature_obligation_blocks(self):
        original = (self.root("feature-map") / "result.json").read_text()
        for change in (lambda r: r.update(features=[f for f in r["features"] if f["id"] != "F13"]),
                       lambda r: r["features"][0]["obligations"][0].update(status="failed")):
            (self.root("feature-map") / "result.json").write_text(original)
            self.update_map(change)
            self.assert_blocked()

    def test_source_manifest_must_match_current_bytes(self):
        self.update_map(lambda r: r.update(source_snapshot_sha256="d" * 64))
        self.assert_blocked()

    def test_development_receipt_cannot_smuggle_a_native_compiler_barrier(self):
        self.update_map(lambda r: r.update(native_build={"status": "passed"}))
        result = self.evaluate()
        self.assertEqual(result["status"], "failed", result)
        self.assertTrue(any("only valid for full macOS" in error for error in result["errors"]), result)

    def test_development_receipt_cannot_smuggle_compiler_discovery(self):
        self.update_map(lambda r: r.update(native_discovery={"status": "passed"}))
        result = self.evaluate()
        self.assertEqual(result["status"], "failed", result)
        self.assertTrue(any("discovery is only valid" in error for error in result["errors"]), result)

    def test_full_run_requires_full_mode_and_completed_obligations(self):
        self.assertEqual(self.evaluate("full")["status"], "failed")
        self.update_map(lambda r: r.update(mode="full"))
        self.assertEqual(self.evaluate("full")["status"], "failed")
        self.update_map(lambda r: r.update(release_ready=True))
        self.assertEqual(self.evaluate("full")["status"], "failed")  # Unimplemented obligations cannot be overridden.

    def test_split_job_full_mode_combines_app_native_and_portable_map_and_fails_closed(self):
        # With the real feature map (which still carries unimplemented/trusted-Mac obligations),
        # split-job full mode MUST still fail closed rather than silently passing.
        blocked = self.evaluate("full")
        self.assertEqual(blocked["status"], "failed")
        self.assertTrue(any("unimplemented" in e or "trusted Mac" in e for e in blocked["errors"]), blocked)

        # Direct validate_feature_map(..., mode="full") without verified app_native_metrics must reject a development receipt.
        with self.assertRaisesRegex(ValueError, "did not pass full mode"):
            gate.validate_feature_map(self.root("feature-map"), self.sha, self.head, "full", policy=self.frozen_policy)

        # When every obligation is either portable/selftest/release-mock or native (no unimplemented/trusted gaps),
        # split-job full mode passes ONLY when app native evidence proves every native obligation and regression guard.
        repo, contracts, portable, feature_map, definitions, registry = self.frozen_policy
        native_validator = gate.native_evidence_module()
        kept_defs = {k: v for k, v in definitions.items() if v["kind"] not in {"unimplemented", "trusted-native-fixture"}}
        kept_features = []
        for feature in feature_map["features"]:
            obs = [o for o in feature["obligations"] if o["check"] in kept_defs]
            if obs:
                kept_features.append({**feature, "obligations": obs})
        kept_registry = [r for r in registry if r["check"] in kept_defs]
        kept_map = {**feature_map, "features": kept_features}
        synthetic_policy = (repo, contracts, portable, kept_map, kept_defs, kept_registry)

        # Update result.json to match kept_defs so development validation succeeds cleanly against synthetic_policy.
        fm_root = self.root("feature-map")
        fm_result = json.loads((fm_root / "result.json").read_text())
        fm_result["checks"] = [c for c in fm_result["checks"] if c["id"] == "closed-loop-selftests" or c["id"] in kept_defs]
        by_id = {c["id"]: c for c in fm_result["checks"]}
        fm_result["features"] = contracts.evaluate_features(kept_map, by_id, fm_root)
        self.write(fm_root / "result.json", fm_result)
        self.refresh_file("feature-map", "result.json")

        app_metrics = gate.validate_native_details(self.root("app"), self.sha, self.head, policy=synthetic_policy)
        combined_count = gate.validate_feature_map(
            fm_root, self.sha, self.head, "full", policy=synthetic_policy, app_native_metrics=app_metrics
        )
        self.assertGreater(combined_count, app_metrics["tests"])

        # Missing even one native guard in app_native_metrics must fail closed in split-job full mode.
        missing_case = next(
            case for f in kept_features for o in f["obligations"]
            if kept_defs[o["check"]]["kind"] in native_validator.NATIVE_KINDS for case in o["cases"]
        )
        incomplete_metrics = {
            **app_metrics,
            "passed_cases": [c for c in app_metrics["passed_cases"] if c != missing_case],
        }
        with self.assertRaises(ValueError):
            gate.validate_feature_map(
                fm_root, self.sha, self.head, "full", policy=synthetic_policy, app_native_metrics=incomplete_metrics
            )

    def test_artifacts_cannot_escape_or_follow_symlinks(self):
        path = self.root("feature-map") / "closed-loop-selftests/test.log"
        outside = self.inputs / "outside.log"
        outside.write_text(path.read_text())
        path.unlink()
        path.symlink_to(outside)
        self.assert_blocked()
        path.unlink()
        self.update_map(lambda r: r["checks"][0]["artifacts"][0].update(path="../outside.log"))
        self.assert_blocked()


class NativeAppReceiptIntegrationTests(unittest.TestCase):
    """Synthetic file-backed receipts through the real parser; no native execution claim."""
    def setUp(self):
        fixture_module = importlib.import_module("test_native_evidence")
        self.fixture = fixture_module.NativeEventEvidenceTests()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)

    def prepare(self, parameterized=False):
        if parameterized:
            self.fixture.parameterize()
        output, self.result = self.fixture.receipt()
        self.app = self.fixture.repo / "app"
        self.app.mkdir()
        self.output = self.app / "native-evidence"
        output.rename(self.output)
        _, contracts, portable = gate.policy_modules()
        definitions = {"native-ZeusCoreTests": {"id": "native-ZeusCoreTests", "kind": "native-module", "module": "ZeusCoreTests"}}
        feature_map = {"features": [{"obligations": [{"check": "native-ZeusCoreTests", "cases": [
            {"file": "Tests/ZeusCoreTests/SampleTests.swift", "function": "example"}]}]}]}
        policy = patch.object(gate, "load_policy", return_value=(self.fixture.repo, contracts, portable, feature_map, definitions, []))
        policy.start()
        self.addCleanup(policy.stop)

    def rewrite_events(self, keep):
        run = self.result["native_runs"][0]
        relative = run["id"] + "/events.jsonl"
        path = self.output / relative
        rows = [json.loads(line) for line in path.read_text().splitlines()]
        path.write_text("".join(json.dumps(row) + "\n" for row in rows if keep(row)))
        next(item for item in run["artifacts"] if item["path"] == relative)["sha256"] = gate.digest(path)
        (self.output / "result.json").write_text(json.dumps(self.result))

    def test_app_gate_recomputes_file_backed_qualified_receipt(self):
        self.prepare()
        self.assertEqual(gate.validate_native(self.app, "a" * 40, "b" * 40), 1)

    def test_app_gate_rejects_omitted_events_even_with_updated_hash_and_positive_summary(self):
        self.prepare()
        self.rewrite_events(lambda row: not (row["payload"].get("kind") == "testEnded" and row["payload"].get("testID") == self.fixture.ident))
        with self.assertRaisesRegex(ValueError, "omitted or did not complete"):
            gate.validate_native(self.app, "a" * 40, "b" * 40)

    def test_app_gate_rejects_missing_parameter_case_even_with_positive_summary(self):
        self.prepare(parameterized=True)
        self.rewrite_events(lambda row: row["payload"].get("_testCase", {}).get("id") != "argument-two")
        with self.assertRaisesRegex(ValueError, "omitted a declared argument case"):
            gate.validate_native(self.app, "a" * 40, "b" * 40)

    def test_app_gate_rejects_legacy_native_schema_version(self):
        self.prepare()
        self.result["schema_version"] = 1
        (self.output / "result.json").write_text(json.dumps(self.result))
        with self.assertRaisesRegex(ValueError, "unsupported native receipt"):
            gate.validate_native(self.app, "a" * 40, "b" * 40)

    def test_app_gate_rejects_missing_process_terminal_event_even_with_positive_summary(self):
        self.prepare()
        self.rewrite_events(lambda row: row["payload"].get("kind") != "runEnded")
        with self.assertRaises(ValueError):
            gate.validate_native(self.app, "a" * 40, "b" * 40)

    def test_app_gate_rejects_nonzero_process_exit_even_with_passing_summary(self):
        self.prepare()
        self.result["native_runs"][0]["exit_code"] = 1
        (self.output / "result.json").write_text(json.dumps(self.result))
        with self.assertRaisesRegex(ValueError, "native execution did not succeed"):
            gate.validate_native(self.app, "a" * 40, "b" * 40)



class NativeBuildGateTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="zeus-native-build-gate-")
        self.addCleanup(self.temporary.cleanup)
        self.output = Path(self.temporary.name)
        self.contracts = gate.policy_modules()[1]
        folder = self.output / "native-build"
        folder.mkdir()
        self.log = folder / "build.log"
        self.log.write_text("Building for debugging...\nBuild complete! (0.1s)\n")
        self.result = {"platform": "darwin", "source_snapshot_sha256": "a" * 64,
                       "native_build": {"status": "passed", "command": ["swift", "build", "--build-tests", "--jobs", "2"],
                                        "exit_code": 0, "source_snapshot_sha256": "a" * 64, "duration_seconds": 0.1,
                                        "artifacts": [{"path": "native-build/build.log", "sha256": gate.digest(self.log)}]}}
        self.definition = {"kind": "native-fixture", "suite": "SelectedTests", "file": "Tests/ZeusAppTests/SelectedTests.swift"}
        self.recorded_output = "/recorded/output"
        self.command = gate.native_evidence_module().run_command([self.definition], "2", self.recorded_output, "native-selected")

    def validate(self, mode="full"):
        return gate.validate_native_compilation(self.result, self.output, mode, self.contracts)

    def test_verified_native_build_allows_only_its_exact_fixture_command(self):
        jobs = self.validate()
        self.assertEqual(jobs, "2")
        gate.validate_native_command(self.command, self.definition, jobs, self.recorded_output, "native-selected")
        core = {"kind": "native-module", "module": "ZeusCoreTests"}
        core_command = gate.native_evidence_module().run_command([core], jobs, self.recorded_output, "native-core")
        gate.validate_native_command(core_command, core, jobs, self.recorded_output, "native-core")

    def test_missing_failed_or_stale_compilation_cannot_authorize_native_reuse(self):
        original = copy.deepcopy(self.result)
        changes = [lambda r: r.pop("native_build"), lambda r: r.update(native_build=None),
                   lambda r: r["native_build"].update(status="failed"),
                   lambda r: r["native_build"].update(exit_code=1),
                   lambda r: r["native_build"].update(exit_code=False),
                   lambda r: r["native_build"].update(source_snapshot_sha256="b" * 64),
                   lambda r: r["native_build"].update(command=["swift", "build"]),
                   lambda r: r["native_build"]["command"].append("--skip-build")]
        for change in changes:
            with self.subTest(change=change):
                self.result = copy.deepcopy(original)
                change(self.result)
                with self.assertRaises(ValueError):
                    self.validate()

    def test_missing_or_forged_compiler_log_cannot_authorize_native_reuse(self):
        for text in ("Build complete! (0.1s)\nerror: native compile failed\n", "Building for debugging...\n",
                     'Internal Error: dataCorrupted(Swift.DecodingError.Context(codingPath: [], debugDescription: "Corrupted JSON", underlyingError: Optional(unexpected end of file)))\nBuild complete! (164.43s)\n',
                     "Build complete! (0.1s)\nCHECK TIMEOUT after 10 seconds\n"):
            with self.subTest(text=text):
                self.log.write_text(text)
                self.result["native_build"]["artifacts"][0]["sha256"] = gate.digest(self.log)
                with self.assertRaises(ValueError):
                    self.validate()
        self.log.unlink()
        with self.assertRaises(ValueError):
            self.validate()

    def test_warning_source_argument_named_error_is_not_a_compiler_error(self):
        self.log.write_text(
            "/source/Zeus.swift:375:7: warning: result of call is unused\n"
            "373 | // Error handling\n"
            "375 | converter.convert(to: converted, error: &convertError) { _, _ in input }\n"
            "    |                                    ^ warning: result is unused\n"
            "Build complete! (1.0s)\n")
        self.result["native_build"]["artifacts"][0]["sha256"] = gate.digest(self.log)
        self.assertEqual(self.validate(), "2")

    def test_compiler_diagnostic_headers_remain_blocking_with_source_context_and_color(self):
        for diagnostic in (
            "error: build failed",
            "fatal error: compiler stopped",
            "Internal Error: dataCorrupted",
            "/source/File.swift:7: error: missing declaration",
            "/source/File.swift:7:12: error: missing declaration",
            "swift-frontend: error: compiler stopped",
            "LLVM ERROR: broken module found",
            "/swift-frontend: error: compiler stopped",
            "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-frontend: error: compiler stopped",
            "/path with spaces/clang++: fatal error: header not found",
            "swift-driver: error: compiler stopped",
            "lld-link: error: undefined symbol",
            "clang++: fatal error: header not found",
            "ld: error: undefined symbol",
            "<unknown>:0: error: compiler failure",
            "\x1b[31merror:\x1b[0m build failed",
            "CHECK TIMEOUT after 10 seconds",
            "CHECK COULD NOT START compiler",
        ):
            with self.subTest(diagnostic=diagnostic):
                self.log.write_text(
                    "375 | converter.convert(to: converted, error: &convertError)\n"
                    + diagnostic + "\nBuild complete! (1.0s)\n")
                self.result["native_build"]["artifacts"][0]["sha256"] = gate.digest(self.log)
                with self.assertRaisesRegex(ValueError, "compiler log contains failure"):
                    self.validate()

    def test_compiler_log_command_returns_failure_for_missing_or_failed_evidence(self):
        for contents, expected in (("Build complete! (1.0s)\n", 0),
                                   ("Build complete! (1.0s)\nInternal Error: dataCorrupted\n", 1),
                                   ("Building for debugging...\n", 1), (None, 1)):
            with self.subTest(contents=contents):
                if contents is None:
                    self.log.unlink()
                else:
                    self.log.write_text(contents)
                captured = io.StringIO()
                with patch.object(sys, "argv", ["gate.py", "compiler-log", "--path", str(self.log)]), contextlib.redirect_stderr(captured):
                    self.assertEqual(gate.main(), expected)
                if expected:
                    self.assertIn("Compiler evidence rejected:", captured.getvalue())
                else:
                    self.assertEqual(captured.getvalue(), "")

    def test_compiler_cli_test_retains_complete_python_execution_receipt(self):
        # This test intentionally invokes only the CLI case, never itself.
        result = subprocess.run(
            [sys.executable, "-m", "unittest", "-v",
             "test_gate.NativeBuildGateTests.test_compiler_log_command_returns_failure_for_missing_or_failed_evidence"],
            cwd=Path(__file__).resolve().parent, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, timeout=30)
        runner = importlib.import_module("run")
        count, suites, functions = runner.python_summary(result.stdout, result.returncode)
        self.assertEqual((count, suites), (1, 1))
        self.assertEqual(functions, ["test_compiler_log_command_returns_failure_for_missing_or_failed_evidence"])

    def test_compiler_log_hash_and_containment_are_required(self):
        self.log.write_text("Build complete! (changed bytes)\n")
        with self.assertRaises(ValueError):
            self.validate()
        self.result["native_build"]["artifacts"][0]["sha256"] = gate.digest(self.log)
        outside = self.output / "outside.log"
        outside.write_bytes(self.log.read_bytes())
        self.log.unlink()
        self.log.symlink_to(outside)
        with self.assertRaises(ValueError):
            self.validate()

    def test_barrier_is_for_full_macos_only(self):
        for mode, platform in (("development", "darwin"), ("development", "linux"), ("full", "linux")):
            with self.subTest(mode=mode, platform=platform):
                self.result["platform"] = platform
                with self.assertRaises(ValueError):
                    self.validate(mode)
        self.result.pop("native_build")
        self.assertIsNone(self.validate("full"))
        with self.assertRaises(ValueError):
            gate.validate_native_command(self.command, self.definition, None, self.recorded_output, "native-selected")

    def test_native_reuse_rejects_changed_jobs_flags_module_or_suite(self):
        jobs = self.validate()
        mutations = [lambda c: c.remove("--skip-build"), lambda c: c.__setitem__(4, "3"),
                     lambda c: c.__setitem__(6, "SelectedTests"),
                     lambda c: c.__setitem__(6, r"^ZeusCoreTests\.SelectedTests/"),
                     lambda c: c.__setitem__(6, r"^ZeusAppTests\.UnreviewedTests/"),
                     lambda c: c.__setitem__(-1, "unknown-event-version"),
                     lambda c: c.__setitem__(8, "/other/events.jsonl"),
                     lambda c: c.append("--parallel")]
        for mutate in mutations:
            with self.subTest(mutate=mutate):
                command = self.command.copy()
                mutate(command)
                with self.assertRaises(ValueError):
                    gate.validate_native_command(command, self.definition, jobs, self.recorded_output, "native-selected")


class WorkflowContractTests(unittest.TestCase):
    def test_workflow_covers_all_pushes_and_preserves_required_failures(self):
        workflow = (Path(__file__).resolve().parents[3] / ".github/workflows/build.yml").read_text()
        events = workflow.split("on:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertIn("  push:\n  pull_request:\n", events)
        for event in ("merge_group:", "schedule:", "workflow_dispatch:"):
            self.assertIn(event, events)
        for unsafe in ("pull_request_target", "continue-on-error:", "paths-ignore:", "branches-ignore:"):
            self.assertNotIn(unsafe, workflow)
        aggregate = workflow.split("  required-checks:\n", 1)[1]
        self.assertIn("    if: always()", aggregate)
        needs = re.search(r"^    needs: \[(.+)\]$", aggregate, re.MULTILINE)
        self.assertIsNotNone(needs)
        self.assertEqual({value.strip() for value in needs[1].split(",")}, set(gate.REQUIRED))
        self.assertIn("ZEUS_NEEDS_JSON: ${{ toJSON(needs) }}", aggregate)
        self.assertIn("gate.py evaluate", aggregate)
        self.assertIn("cancel-in-progress: false", workflow)
        self.assertIn("${{ github.event_name }}-${{ github.ref }}-${{ github.sha }}", workflow)
        feature = workflow.split("  feature-map:\n", 1)[1].split("\n  required-checks:", 1)[0]
        self.assertIn('ZEUS_STEP_RESULTS: \'{"map":"${{ steps.map.outcome }}"}\'', feature)
        self.assertNotIn("continue-on-error", feature)
        self.assertEqual(workflow.count("ref: ${{ github.sha }}"), len(gate.REQUIRED) + 1)
        self.assertIn("github.ref == 'refs/heads/main'", workflow)
        self.assertIn("github.event_name == 'schedule'", workflow)
        self.assertIn('python3 qa/closed-loop/ci_motion_profile.py --output "$RUNNER_TEMP/zeus-results/app/native-evidence"', workflow)
        self.assertIn("native-evidence/result.json", gate.job_artifacts("app"))
        self.assertGreaterEqual(workflow.count("if-no-files-found: error"), len(gate.REQUIRED) + 1)

    def test_every_ci_app_compilation_has_a_diagnostic_barrier_before_upload(self):
        workflow = (Path(__file__).resolve().parents[3] / ".github/workflows/build.yml").read_text()
        app = workflow.split("  app:\n", 1)[1].split("\n  extension:", 1)[0]
        build = app.index('swift build --build-tests --jobs 4; }')
        build_check = app.index('gate.py compiler-log --path "$RUNNER_TEMP/zeus-results/app/build.log"')
        tests = app.index("python3 qa/closed-loop/ci_motion_profile.py")
        bundle = app.index("scripts/bundle.sh")
        bundle_check = app.index('gate.py compiler-log --path "$RUNNER_TEMP/zeus-results/app/bundle.log"')
        archive = app.index("ditto -c -k")
        upload = app.index("name: Upload local preview")
        self.assertLess(build, build_check)
        self.assertLess(build_check, tests)
        self.assertLess(tests, bundle)
        self.assertLess(bundle, bundle_check)
        self.assertLess(bundle_check, archive)
        self.assertLess(archive, upload)

    def test_feature_map_builds_the_visual_library_before_the_closed_loop(self):
        workflow = (Path(__file__).resolve().parents[3] / ".github/workflows/build.yml").read_text()
        app = workflow.split("  app:\n", 1)[1].split("\n  extension:", 1)[0]
        visual = app.index("bash scripts/build-visual-lib.sh")
        native_build = app.index("swift build --build-tests --jobs 4")
        self.assertLess(visual, native_build)
        self.assertIn("Sources/CZeusVisual/lib", app)
        feature = workflow.split("  feature-map:\n", 1)[1].split("\n  required-checks:", 1)[0]
        self.assertIn('python3 qa/closed-loop/run.py --mode development --jobs 4 --output "$RUNNER_TEMP/zeus-results/feature-map"', feature)
        aggregate = workflow.split("  required-checks:\n", 1)[1]
        self.assertIn('gate.py evaluate --mode "$ZEUS_FEATURE_MODE"', aggregate)

    def test_native_filter_is_anchored_to_only_reviewed_map_suites(self):
        _, _, _, _, definitions, _ = gate.load_policy()
        pattern = gate.native_filter()
        rows = [row for row in definitions.values() if row["kind"] in gate.native_evidence_module().NATIVE_KINDS]
        self.assertEqual(pattern.count("^"), len(rows))
        self.assertEqual([row["module"] for row in rows if row["kind"] == "native-module"], ["ZeusCoreTests"])
        for row in rows:
            if row["kind"] == "native-module":
                self.assertRegex("ZeusCoreTests.AnyReviewedCoreSuite/fixture", pattern)
                self.assertRegex("ZeusCoreTests/topLevelFixture()", pattern)
            else:
                self.assertRegex("ZeusAppTests." + row["suite"] + "/fixture", pattern)
        for unsafe in ("ZeusAppTests.UnreviewedCameraTests/fixture", "ZeusAppTests.PrefixPermissionsCaptureTests/fixture",
                       "OtherModule.PermissionsCaptureTests/fixture", "ZeusAppTests.PermissionsCaptureTestsExtra/fixture"):
            self.assertNotRegex(unsafe, pattern)


if __name__ == "__main__":
    unittest.main(verbosity=2)
