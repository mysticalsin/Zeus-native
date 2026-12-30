"""Wire-v0 lifecycle fixtures; these tests do not claim native app execution."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import subprocess
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import contracts as c
import native_evidence as n
from contracts import Invalid, digest, source_snapshot


class NativeEventEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.repo = Path(self.temporary.name)
        self.source = self.repo / "Tests/ZeusCoreTests/SampleTests.swift"
        self.source.parent.mkdir(parents=True)
        self.source.write_text("import Testing\nstruct SampleTests {\n    @Test func example() {}\n}\n")
        self.definitions = [{"kind": "native-module", "module": "ZeusCoreTests"}]
        self.suite = "ZeusCoreTests.SampleTests"
        self.ident = self.suite + "/example()/SampleTests.swift:3:6"
        self.payload = {"kind": "function", "id": self.ident, "name": "example()", "isParameterized": False,
                        "sourceLocation": {"_filePath": str(self.source), "fileID": "ZeusCoreTests/SampleTests.swift", "line": 3, "column": 6}}
        self.declarations = [{"kind": "test", "version": 0, "payload": {"kind": "suite", "id": self.suite}},
                             {"kind": "test", "version": 0, "payload": self.payload}]

    def event(self, kind, ident=None, symbol=None, case=None):
        payload = {"kind": kind, "messages": [{"symbol": symbol, "text": "synthetic protocol fixture"}] if symbol else []}
        if ident is not None:
            payload["testID"] = ident
        if case is not None:
            payload["_testCase"] = {"id": case}
        return {"kind": "event", "version": 0, "payload": payload}

    def events(self):
        rows = copy.deepcopy(self.declarations) + [self.event("runStarted"), self.event("testStarted", self.suite), self.event("testStarted", self.ident)]
        for case in self.payload.get("_testCases", []):
            rows += [self.event("testCaseStarted", self.ident, case=case["id"]), self.event("testCaseEnded", self.ident, case=case["id"])]
        return rows + [self.event("testEnded", self.ident, "pass"), self.event("testEnded", self.suite, "pass"), self.event("runEnded", symbol="pass")]

    def write(self, name, rows):
        path = self.repo / name
        path.write_text("".join(json.dumps(row) + "\n" for row in rows))
        return path

    def compiled(self):
        return n.discovery(self.write("discovery.jsonl", self.declarations), self.definitions, self.repo)

    def verify(self, rows):
        return n.execution(self.write("events.jsonl", rows), self.compiled(), self.definitions, self.repo)

    def parameterize(self):
        self.source.write_text("import Testing\nstruct SampleTests {\n    @Test(arguments: [1, 2]) func example(_ value: Int) {}\n}\n")
        self.ident = self.suite + "/example(_:)/SampleTests.swift:3:6"
        self.payload.update(id=self.ident, name="example(_:)", isParameterized=True,
                            _testCases=[{"id": "argument-one"}, {"id": "argument-two"}])

    def test_complete_qualified_execution_binds_exact_file_and_function(self):
        metrics = self.verify(self.events())
        self.assertEqual((metrics["tests"], metrics["suites"]), (1, 1))
        n.case_passed({"file": "Tests/ZeusCoreTests/SampleTests.swift", "function": "example"}, metrics["passed_cases"])
        with self.assertRaises(Invalid):
            n.case_passed({"file": "Tests/ZeusCoreTests/OtherTests.swift", "function": "example"}, metrics["passed_cases"])

    def test_positive_summary_cannot_hide_skipped_or_issue_events(self):
        for kind in ["testSkipped", "issueRecorded"]:
            with self.subTest(kind=kind), self.assertRaises(Invalid):
                self.verify(self.events()[:-1] + [self.event(kind, self.ident), self.event("runEnded", symbol="pass")])

    def test_omitted_compiled_function_or_unfinished_run_fails(self):
        rows = self.events()
        for bad in [rows[:-1], [row for row in rows if row["payload"].get("kind") != "testEnded"],
                    [row for row in rows if row["payload"].get("testID") != self.ident]]:
            with self.assertRaises(Invalid):
                self.verify(bad)

    def test_duplicate_lifecycle_and_unknown_identity_cannot_replace_a_missing_case(self):
        for event in [self.event("testStarted", self.ident), self.event("testEnded", self.ident, "pass"),
                      self.event("testStarted", "ZeusCoreTests.Other/example()/Other.swift:3:6")]:
            with self.assertRaises(Invalid):
                self.verify(self.events()[:-1] + [event, self.event("runEnded", symbol="pass")])

    def test_compiled_core_discovery_must_include_every_current_declaration(self):
        self.source.write_text(self.source.read_text().replace("\n}", "\n    @Test func omitted() {}\n}"))
        with self.assertRaises(Invalid):
            self.compiled()

    def test_source_path_line_and_qualified_id_must_agree(self):
        original = copy.deepcopy(self.payload)
        mutations = [lambda p: p["sourceLocation"].update(_filePath="/unrelated/SampleTests.swift"),
                     lambda p: p["sourceLocation"].update(line=2),
                     lambda p: p.update(id=p["id"].replace("example()", "borrowed()")),
                     lambda p: p["sourceLocation"].update(fileID="ZeusCoreTests/../SampleTests.swift")]
        for change in mutations:
            self.payload.clear(); self.payload.update(copy.deepcopy(original)); change(self.payload)
            with self.assertRaises(Invalid):
                self.compiled()

    def test_parameterized_execution_requires_every_discovered_argument_identity(self):
        self.parameterize()
        self.assertEqual(self.verify(self.events())["parameter_cases"], 2)
        without_second = [row for row in self.events() if row["payload"].get("_testCase", {}).get("id") != "argument-two"]
        with self.assertRaises(Invalid):
            self.verify(without_second)

    def test_list_discovery_without_argument_expansion_requires_a_complete_prerun_case_plan(self):
        self.parameterize()
        declarations = copy.deepcopy(self.declarations)
        declarations[1]["payload"].pop("_testCases")
        compiled = n.discovery(self.write("list.jsonl", declarations), self.definitions, self.repo)
        def verify(rows):
            return n.execution(self.write("planned.jsonl", rows), compiled, self.definitions, self.repo)
        self.assertEqual(verify(self.events())["parameter_cases"], 2)
        missing_plan = self.events()
        missing_plan[1]["payload"].pop("_testCases")
        missing_case = [row for row in self.events() if row["payload"].get("_testCase", {}).get("id") != "argument-two"]
        late_plan = self.events()
        declaration = late_plan.pop(1)
        late_plan.insert(2, declaration)
        for malformed in (missing_plan, missing_case, late_plan):
            with self.assertRaises(Invalid):
                verify(malformed)

    def test_implicit_suite_must_be_the_selected_compiled_function_container(self):
        compiled = n.discovery(self.write("implicit.jsonl", self.declarations[1:]), self.definitions, self.repo)
        self.assertEqual(n.execution(self.write("implicit-run.jsonl", self.events()), compiled,
                                     self.definitions, self.repo)["suites"], 1)
        invented = self.events()
        invented[0]["payload"]["id"] = "ZeusCoreTests.ForeignContainer"
        with self.assertRaises(Invalid):
            n.execution(self.write("invented-suite.jsonl", invented), compiled, self.definitions, self.repo)

    def test_zero_duplicate_or_invented_parameter_cases_fail(self):
        self.parameterize()
        for cases in [[], [{"id": "same"}, {"id": "same"}]]:
            self.payload["_testCases"] = cases
            with self.assertRaises(Invalid):
                self.compiled()
        self.payload["_testCases"] = [{"id": "argument-one"}, {"id": "argument-two"}]
        rows = self.events(); rows.insert(-3, self.event("testCaseStarted", self.ident, case="invented"))
        with self.assertRaises(Invalid):
            self.verify(rows)

    def known_issue_events(self, known=True, symbol="passWithKnownIssue", ended="passWithKnownIssue"):
        """Wire v0 as Swift Testing writes it for `withKnownIssue`."""
        issue = self.event("issueRecorded", self.ident, symbol)
        issue["payload"]["issue"] = {"isKnown": known}
        return self.events()[:-3] + [issue, self.event("testEnded", self.ident, ended),
                                     self.event("testEnded", self.suite, ended), self.event("runEnded", symbol=ended)]

    def declare_known(self, *names):
        self.definitions[0]["known_issues"] = list(names)

    def test_a_declared_known_issue_is_an_executed_pass(self):
        self.declare_known("example")
        metrics = self.verify(self.known_issue_events())
        self.assertEqual([row["function"] for row in metrics["passed_cases"]], ["example"])

    def test_only_a_declared_known_issue_is_excused(self):
        self.declare_known("example")
        unflagged = self.known_issue_events()
        del unflagged[-4]["payload"]["issue"]["isKnown"]
        rows = {
            "real issue": self.known_issue_events(known=False, symbol="fail", ended="fail"),
            "truthy but not true": self.known_issue_events(known=1),
            "no flag": unflagged,
            "crash after the known issue": self.known_issue_events()[:-3],
            "failed test": self.known_issue_events(ended="fail"),
        }
        for name, events in rows.items():
            with self.subTest(name), self.assertRaises(Invalid):
                self.verify(events)

    def test_a_known_issue_must_be_declared_by_name_and_really_fail(self):
        for names in ((), ("other",)):
            self.declare_known(*names)
            with self.subTest(declared=names), self.assertRaisesRegex(Invalid, "undeclared known issue"):
                self.verify(self.known_issue_events())
        self.declare_known("example")
        with self.assertRaisesRegex(Invalid, "no longer fails"):
            self.verify(self.events())

    def nested_app_suites(self):
        source = self.repo / "Tests/ZeusAppTests/NestedTests.swift"
        source.parent.mkdir(parents=True)
        source.write_text("import Testing\nstruct Parent {\n    @Test func direct() {}\n}\n"
                          "extension Parent {\n    struct Child {\n        @Test func inner() {}\n    }\n}\n")
        for ident, name, line, column in [("ZeusAppTests.Parent/direct()/NestedTests.swift:3:6", "direct()", 3, 6),
                                          ("ZeusAppTests.Parent/Child/inner()/NestedTests.swift:7:10", "inner()", 7, 10)]:
            self.declarations.append({"kind": "test", "version": 0, "payload": {
                "kind": "function", "id": ident, "name": name, "isParameterized": False,
                "sourceLocation": {"_filePath": str(source), "fileID": "ZeusAppTests/NestedTests.swift",
                                   "line": line, "column": column}}})
        fixture = lambda ident, suite: {"id": ident, "kind": "native-fixture", "suite": suite,
                                        "file": "Tests/ZeusAppTests/NestedTests.swift"}
        core = [{**row, "id": "native-Core"} for row in self.definitions]
        return core + [fixture("native-Parent", "Parent"), fixture("native-Child", "Parent/Child")]

    def test_the_parent_filter_does_not_match_the_nested_suite_itself(self):
        # The test runner filters suites by name too: a matched suite brings in every test inside it.
        parent = [row for row in c.nest_native_suites(self.nested_app_suites()) if row["id"] == "native-Parent"]
        self.assertFalse(n.selected("ZeusAppTests.Parent/Child", parent))
        self.assertFalse(n.selected("ZeusAppTests.Parent/Child/inner()/NestedTests.swift:7:10", parent))
        self.assertTrue(n.selected("ZeusAppTests.Parent/ChildOther", parent))
        self.assertTrue(n.selected("ZeusAppTests.Parent/direct()/NestedTests.swift:3:6", parent))

    def test_a_nested_suite_bound_on_its_own_runs_in_exactly_one_partition(self):
        definitions = c.nest_native_suites(self.nested_app_suites())
        compiled = n.discovery(self.write("nested.jsonl", self.declarations), definitions, self.repo)
        for ident in compiled["functions"]:
            owners = [row["id"] for row in definitions if n.selected(ident, [row])]
            self.assertEqual(len(owners), 1, f"{ident}: {owners}")
        self.assertEqual(len(compiled["functions"]), 3)

    def test_discovery_names_a_test_that_two_partitions_would_run(self):
        definitions = self.nested_app_suites()
        with self.assertRaises(Invalid) as caught:
            n.discovery(self.write("overlap.jsonl", self.declarations), definitions, self.repo)
        for expected in ("native-Parent", "native-Child", "Parent/Child/inner()"):
            self.assertIn(expected, str(caught.exception))

    def test_a_nested_suite_without_its_own_binding_stays_with_its_parent(self):
        definitions = c.nest_native_suites(self.nested_app_suites()[:-1])
        self.assertTrue(n.selected("ZeusAppTests.Parent/Child/inner()/NestedTests.swift:7:10", [definitions[-1]]))

    def test_protocol_version_and_duplicate_json_keys_fail_closed(self):
        for version in [1, True, "0"]:
            rows = copy.deepcopy(self.declarations); rows[0]["version"] = version
            with self.assertRaises(Invalid):
                n.discovery(self.write("bad-version.jsonl", rows), self.definitions, self.repo)
        path = self.repo / "duplicate.jsonl"
        path.write_text('{"kind":"test","payload":{},"version":1,"version":0}\n')
        with self.assertRaises(Invalid):
            n.stream(path)

    def test_execution_cannot_borrow_or_change_a_compiled_declaration(self):
        rows = self.events(); rows[1]["payload"]["sourceLocation"]["column"] = 7
        with self.assertRaises(Invalid):
            self.verify(rows)

    def test_unselected_suite_execution_cannot_hide_behind_complete_selected_tests(self):
        other = "ZeusAppTests.UnreviewedTests"
        self.declarations.append({"kind": "test", "version": 0, "payload": {"kind": "suite", "id": other}})
        rows = self.events()[:-1] + [self.event("testStarted", other), self.event("testEnded", other, "pass"), self.event("runEnded", symbol="pass")]
        with self.assertRaises(Invalid):
            self.verify(rows)

    def test_terminal_run_rejects_late_declarations_and_missing_suite_lifecycle(self):
        rows = self.events()
        late = rows + [copy.deepcopy(self.declarations[0])]
        missing_suite = [row for row in rows if row["payload"].get("testID") != self.suite]
        for malformed in (late, missing_suite):
            with self.subTest(rows=malformed), self.assertRaises(Invalid):
                self.verify(malformed)

    def test_only_reviewed_module_and_exact_app_suite_filters_are_allowed(self):
        self.assertEqual(n.selector(self.definitions), r"^ZeusCoreTests(?:\.|/)")
        with self.assertRaises(Invalid):
            n.selector([{"kind": "native-module", "module": "ZeusAppTests"}])
        with self.assertRaises(Invalid):
            n.selector(self.definitions * 2)

    def receipt(self):
        """Complete synthetic file-backed receipt, not an app-run claim."""
        subprocess.run(["git", "init", "-q", str(self.repo)], check=True)
        (self.repo / "qa").mkdir()
        (self.repo / "qa/feature-map.json").write_text('{"features": []}')
        (self.repo / "qa/regressions.json").write_text('{"regressions": []}')
        output = self.repo / "evidence"
        for folder in ["native-build", "native-discovery", "native-ZeusCoreTests"]:
            (output / folder).mkdir(parents=True)
        (output / "native-build/build.log").write_text("Build complete! (0.1s)\n")
        (output / "native-discovery/test.log").write_text(self.ident + "\n")
        (output / "native-discovery/events.jsonl").write_text("".join(json.dumps(x) + "\n" for x in self.declarations))
        (output / "native-ZeusCoreTests/events.jsonl").write_text("".join(json.dumps(x) + "\n" for x in self.events()))
        (output / "native-ZeusCoreTests/test.log").write_text("✔ Test example() passed after 0.1 seconds.\n✔ Test run with 1 test in 1 suite passed after 0.1 seconds.\n")
        manifest = source_snapshot(self.repo, output)
        (output / "source-manifest.json").write_text(json.dumps(manifest))
        def evidence(path):
            return {"path": path, "sha256": digest((output / path).read_bytes())}
        metrics = self.verify(self.events())
        # verify() creates files outside the chosen evidence folder; refresh the
        # current-source manifest to include those real fixture inputs as well.
        manifest = source_snapshot(self.repo, output)
        (output / "source-manifest.json").write_text(json.dumps(manifest))
        result = {"schema_version": 2, "status": "passed", "tested_sha": "a" * 40, "head_sha": "b" * 40,
                  "repository": str(self.repo), "output_directory": str(output), "platform": "darwin", "errors": [],
                  "source_snapshot_sha256": manifest["sha256"], "source_manifest": evidence("source-manifest.json"),
                  "map_sha256": digest((self.repo / "qa/feature-map.json").read_bytes()),
                  "registry_sha256": digest((self.repo / "qa/regressions.json").read_bytes()),
                  "native_build": {"status": "passed", "command": ["swift", "build", "--build-tests", "--jobs", "2"],
                                   "exit_code": 0, "source_snapshot_sha256": manifest["sha256"], "duration_seconds": 0.1,
                                   "artifacts": [evidence("native-build/build.log")]},
                  "native_discovery": {"status": "passed", "command": n.discovery_command(output), "exit_code": 0,
                                       "source_snapshot_sha256": manifest["sha256"], "duration_seconds": 0.1,
                                       "artifacts": [evidence("native-discovery/test.log"), evidence("native-discovery/events.jsonl")]},
                  "native_summary": metrics,
                  "native_runs": [{"id": "native-ZeusCoreTests", "kind": "native-module", "status": "passed", "exit_code": 0,
                                   "tier": "native-integration", "scope": "Synthetic receipt fixture only.",
                                 "command": n.run_command(self.definitions, 2, output, "native-ZeusCoreTests"), **metrics,
                                 "passed_functions": ["example"],
                                 "artifacts": [evidence("native-ZeusCoreTests/test.log"), evidence("native-ZeusCoreTests/events.jsonl")]}]}
        (output / "result.json").write_text(json.dumps(result))
        return output, result

    def test_complete_file_backed_receipt_recomputes_events_and_current_source(self):
        output, _ = self.receipt()
        definitions = [{**self.definitions[0], "id": "native-ZeusCoreTests"}]
        metrics = n.validate_receipt(output, "a" * 40, "b" * 40, definitions, self.repo)
        self.assertEqual(metrics["tests"], 1)
        self.source.write_text(self.source.read_text() + "// changed input\n")
        with self.assertRaises(Invalid):
            n.validate_receipt(output, "a" * 40, "b" * 40, definitions, self.repo)

    def test_changed_events_or_foreign_commit_cannot_use_successful_console_output(self):
        output, _ = self.receipt()
        definitions = [{**self.definitions[0], "id": "native-ZeusCoreTests"}]
        with self.assertRaises(Invalid):
            n.validate_receipt(output, "c" * 40, "b" * 40, definitions, self.repo)
        (output / "native-ZeusCoreTests/events.jsonl").write_text("{}\n")
        with self.assertRaises(Invalid):
            n.validate_receipt(output, "a" * 40, "b" * 40, definitions, self.repo)


if __name__ == "__main__":
    unittest.main(verbosity=2)
