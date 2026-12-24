import copy
import importlib.util
import json
import re
from pathlib import Path
import sys
import tempfile
import subprocess
import unittest
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import contracts as c
import native_evidence

SPEC = importlib.util.spec_from_file_location("zeus_closed_loop_runner", c.ROOT / "qa/closed-loop/run.py")
runner = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(runner)


# Comments and string literals, so a brace or a keyword inside them is not read as code.
_SWIFT_NOT_CODE = re.compile(
    r'(?P<raw>(#+)"(?:""[\s\S]*?""|[^\n]*?)"\2)|"""[\s\S]*?"""|"(?:\\\((?:[^()"]|"[^"\n]*"|\([^()]*\))*\)|\\.|[^"\\\n])*"'
    r"|//[^\n]*|/\*[\s\S]*?\*/")


def swift_test_suites(source):
    """The suite path (`Name` or `Parent/Name`) of every `@Test` in one file; "" for a test outside every type."""
    code = _SWIFT_NOT_CODE.sub(" ", source)
    stack, depth, pending, suites = [], 0, None, []
    declaration = r"(?<![\w.])(?:struct|class|actor|enum|extension)\s+(?!func\b|var\b|let\b)([\w.]+)|@Test\b|[{}]"
    for token in re.finditer(declaration, code):
        if token.group() == "{":
            depth += 1
            if pending:
                stack.append((depth, pending))
                pending = None
        elif token.group() == "}":
            if stack and stack[-1][0] == depth:
                stack.pop()
            depth -= 1
        elif token.group() == "@Test":
            suites.append("/".join(name for _, name in stack))
        else:
            pending = token.group(1).replace(".", "/")
    return suites


class MatrixContractTests(unittest.TestCase):
    def setUp(self):
        self.data = c.load(c.ROOT / "qa/feature-map.json")
        self.portable = runner.portable_module()

    def test_current_map_has_all_twentyone_requirements_and_real_case_bindings(self):
        checks = c.validate_map(self.data, self.portable)
        c.validate_registry(c.load(c.ROOT / "qa/regressions.json"), checks)
        self.assertEqual(len(self.data["features"]), 21)

    def test_every_mapped_app_test_is_in_a_suite_that_a_check_runs(self):
        # One file can hold several suites. A case in a suite no check names never runs, yet counted as mapped.
        feature_map = json.loads((c.ROOT / "qa/feature-map.json").read_text())
        registry = json.loads((c.ROOT / "qa/regressions.json").read_text())
        cases = [(o["check"], case) for f in feature_map["features"] for o in f["obligations"] for case in o["cases"]]
        cases += [(row["check"], row["guard"]) for row in registry["regressions"]]
        # A nested suite is `Parent/Name`; its file declares both names without an indent. Portable groups run whole files.
        suites = {row["id"]: row["suite"].split("/") for row in feature_map["checks"]
                  if row["kind"] in ("native-fixture", "trusted-native-fixture")}
        lost = []
        for check, case in cases:
            if check not in suites or not case["file"].startswith("Tests/ZeusAppTests/"):
                continue
            before = re.split(rf"@Test\b(?:(?!\bfunc\b)[\s\S])*?\bfunc {case['function']}\s*\(",
                              (c.ROOT / case["file"]).read_text())[0]
            # The outermost type around the test: the last declaration with no indent before it.
            types = re.findall(r"^(?:@\w+(?:\([^\n]*\))? +)*(?:(?:private|final) +)*(?:struct|class|actor|enum|extension) +(\w+)", before, re.M)
            if not types or types[-1] not in suites[check]:
                lost.append(f"{check}: {case['function']} is in {types[-1:]}")
        self.assertEqual(sorted(set(lost)), [])

    def test_every_app_test_suite_has_a_check_that_runs_it(self):
        # A suite no check names compiles and never runs. Only these may stay out, each for a stated reason.
        allowed = {
            "VoiceProviderLiveContractTests": "calls the real voice providers and needs live keys",
            "NotchTrustedAccessibilityTests": "trusted accessibility journey: CI cannot be a trusted assistive client",
        }
        feature_map = json.loads((c.ROOT / "qa/feature-map.json").read_text())
        checked = {row["suite"] for row in feature_map["checks"]
                   if row["kind"] in ("native-fixture", "trusted-native-fixture")}
        found = {}
        for path in sorted((c.ROOT / "Tests/ZeusAppTests").rglob("*.swift")):
            for suite in swift_test_suites(path.read_text()):
                found.setdefault(suite, path.name)
        self.assertGreater(len(found), 200, "the suite reader found too little to be trusted")
        self.assertNotIn("", found, f"a test outside every suite has no check: {found.get('')}")
        # A nested suite without a check of its own runs with its parent's.
        unrun = {suite for suite in found
                 if not any("/".join(suite.split("/")[:depth]) in checked for depth in range(1, suite.count("/") + 2))}
        self.assertEqual(sorted(unrun - set(allowed)), [], "add a native-fixture check for each suite")
        self.assertEqual(sorted(set(allowed) - unrun), [], "this exception is no longer needed")

    def test_current_map_gives_no_native_test_to_two_partitions(self):
        import native_evidence as native
        checks = c.validate_map(self.data, self.portable)
        rows = [row for row in checks.values() if row["kind"] == "native-fixture"]
        nested = [(parent, child) for parent in rows for child in rows
                  if child["suite"].startswith(parent["suite"] + "/")]
        self.assertTrue(nested, "the map binds nested app suites")
        for parent, child in nested:
            inner = f"ZeusAppTests.{child['suite']}/example()/Fixture.swift:1:1"
            self.assertTrue(native.selected(inner, [child]))
            self.assertFalse(native.selected(inner, [parent]), f"{child['id']} also runs in {parent['id']}")
            self.assertTrue(native.selected(f"ZeusAppTests.{parent['suite']}/direct()/Fixture.swift:1:1", [parent]))

    def test_deleting_a_checklist_item_cannot_make_full_gate_easier(self):
        self.data["features"].pop()
        with self.assertRaises(c.Invalid):
            c.validate_map(self.data, self.portable)

    def test_duplicate_ids_and_unknown_fields_are_rejected(self):
        for change in (lambda d: d["features"].append(d["features"][0]),
                       lambda d: d["features"][0].update(required=False),
                       lambda d: d["checks"][0].update(command=["true"])):
            data = copy.deepcopy(self.data)
            change(data)
            with self.assertRaises(c.Invalid):
                c.validate_map(data, self.portable)

    def test_known_issues_are_declared_by_name_in_the_map(self):
        rows = {row["id"]: row for row in self.data["checks"]}
        self.assertEqual(sorted(rows["native-DesktopBenchAppTests"]["known_issues"]), sorted([
            "baseline_typedText_isReviewedTakesTwoFrameReadsAndOnlyPacesTheTextChunks",
            "target_reviewedClick_oneActionPathFramePerStep",
            "target_reviewedClick_oneCapturePerStep",
            "target_reviewedClick_verifiedWithin120ms",
            "target_rawClick_isMeasuredOnAFrameLargerThanItsPatch",
            "target_rawClickWithAHoverFade_isVerifiedWithinTheQuietWindow",
            "target_reviewedClick_doneIsBackedByAPredicate",
            "target_modelRun_mostStepsNeedNoScreenshotOrModelCall",
        ]))
        for bad in ([], ["notATest"], ["target_reviewedClick_oneCapturePerStep"] * 2, "target_reviewedClick_oneCapturePerStep"):
            data = copy.deepcopy(self.data)
            next(row for row in data["checks"] if row["id"] == "native-DesktopBenchAppTests")["known_issues"] = bad
            with self.subTest(bad=bad), self.assertRaises(c.Invalid):
                c.validate_map(data, self.portable)

    def test_every_feature_keeps_all_three_evidence_tiers(self):
        checks = {check["id"]: check for check in self.data["checks"]}
        for index, feature in enumerate(self.data["features"]):
            for tier in ("contract", "native-integration", "device-proof"):
                with self.subTest(feature=feature["id"], missing_tier=tier):
                    data = copy.deepcopy(self.data)
                    data["features"][index]["obligations"] = [
                        row for row in feature["obligations"] if checks[row["check"]]["tier"] != tier]
                    with self.assertRaisesRegex(c.Invalid, feature["id"] + " needs contract, native integration, and device proof"):
                        c.validate_map(data, self.portable)

    def test_a_suite_nested_in_a_serialized_parent_is_named_parent_slash_suite(self):
        # Swift Testing reports a nested suite as Module.Parent/Suite/test(); the map names it the same way.
        checks = c.validate_map(self.data, self.portable)
        fit = checks["native-ScribeMeetingCardFitTests"]
        self.assertEqual(fit["suite"], "ScribeMeetingCardHosted/ScribeMeetingCardFitTests")
        self.assertRegex("ZeusAppTests.ScribeMeetingCardHosted/ScribeMeetingCardFitTests/fit()",
                         native_evidence.selector([fit]))
        for bad in ("WrongParent/ScribeMeetingCardFitTests", "ScribeMeetingCardHosted/InventedTests",
                    "A/B/ScribeMeetingCardFitTests", "ScribeMeetingCardHosted/"):
            data = copy.deepcopy(self.data)
            next(row for row in data["checks"] if row["id"] == fit["id"])["suite"] = bad
            with self.assertRaises(c.Invalid, msg=bad):
                c.validate_map(data, self.portable)

    def test_every_nested_native_suite_is_mapped_with_its_parent(self):
        # A check naming only the nested suite selects nothing, so CI fails native discovery for every partition.
        for check in self.data["checks"]:
            if check["kind"] != "native-fixture" or "/" in check["suite"]:
                continue
            nested = re.search(r"(?m)^extension (\w+)[^\n]*\{[ \t]*\n(?:[ \t]*(?://[^\n]*|@[^\n]*)?\n)*"
                               r"[ \t]*(?:final )?(?:struct|class) " + check["suite"] + r"\b",
                               (c.ROOT / check["file"]).read_text())
            self.assertIsNone(nested, f"{check['id']} must name {nested and nested.group(1)}/{check['suite']}")

    def test_missing_native_suite_and_missing_case_are_errors(self):
        data = copy.deepcopy(self.data)
        native = next(row for row in data["checks"] if row["kind"] == "native-fixture")
        native["suite"] = "InventedTests"
        with self.assertRaises(c.Invalid):
            c.validate_map(data, self.portable)
        data = copy.deepcopy(self.data)
        data["features"][0]["obligations"][0]["cases"][0]["function"] = "testThatDoesNotExist"
        with self.assertRaises(c.Invalid):
            c.validate_map(data, self.portable)

    def test_adding_portable_group_without_feature_binding_is_rejected(self):
        data = copy.deepcopy(self.data)
        data["checks"] = [x for x in data["checks"] if x.get("group") != "polyglot"]
        with self.assertRaises(c.Invalid):
            c.validate_map(data, self.portable)

    def test_removed_regression_guard_is_a_schema_failure(self):
        checks = c.validate_map(self.data, self.portable)
        ledger = c.load(c.ROOT / "qa/regressions.json")
        ledger["regressions"][0]["guard"]["function"] = "missingRegression"
        with self.assertRaises(c.Invalid):
            c.validate_registry(ledger, checks)

    def test_device_obligation_cannot_be_satisfied_by_native_fixture_kind(self):
        native = next(row for row in self.data["checks"] if row["kind"] == "native-fixture")
        native["tier"] = "device-proof"
        with self.assertRaises(c.Invalid):
            c.validate_map(self.data, self.portable)

    def test_pass_counts_do_not_turn_unimplemented_or_missing_obligations_green(self):
        checks = {row["id"]: {"status": "passed", "tests": 1000, "passed_functions": []}
                  for row in self.data["checks"] if row["kind"] == "portable"}
        results = c.evaluate_features(self.data, checks, Path("/tmp"))
        self.assertTrue(all(row["status"] == "incomplete" for row in results))
        self.assertTrue(any(o["status"] == "not-run" for row in results for o in row["obligations"]))


class TrustedNativeFixtureTests(unittest.TestCase):
    ID = "device-ScribeTrustedAccessibilityJourneyTests"

    def setUp(self):
        self.data = c.load(c.ROOT / "qa/feature-map.json")
        self.portable = runner.portable_module()

    def trusted(self, data=None):
        return next(row for row in (data or self.data)["checks"] if row["id"] == self.ID)

    def test_ax_journey_is_bound_to_the_trusted_kind_and_regressions_stay_executable(self):
        checks = c.validate_map(self.data, self.portable)
        self.assertEqual((checks[self.ID]["kind"], checks[self.ID]["tier"]), ("trusted-native-fixture", "device-proof"))
        ledger = c.validate_registry(c.load(c.ROOT / "qa/regressions.json"), checks)
        self.assertEqual({row["id"] for row in ledger if row["check"] == self.ID}, {"REG-046", "REG-140"})

    def test_trusted_kind_is_never_selected_by_the_ci_app_job(self):
        import gate
        import native_evidence as native
        checks = c.validate_map(self.data, self.portable)
        self.assertNotIn("trusted-native-fixture", native.NATIVE_KINDS)
        self.assertNotIn("ScribeTrustedAccessibilityJourneyTests", gate.native_filter())
        selection = [row for row in checks.values() if row["kind"] in native.NATIVE_KINDS]
        self.assertFalse(any(native.selected("ZeusAppTests.ScribeTrustedAccessibilityJourneyTests/x()/F.swift:1:1", [row])
                             for row in selection))
        with self.assertRaises(c.Invalid):
            native.partitions(selection + [checks[self.ID]])

    def test_trusted_kind_keeps_native_fixture_field_and_tier_rules(self):
        for change in (lambda row: row.update(tier="native-integration"), lambda row: row.update(extra="x"),
                       lambda row: row.update(suite="InventedTests"), lambda row: row.pop("file"),
                       lambda row: row.update(file="Tests/ZeusCoreTests/ScribeTests.swift")):
            data = copy.deepcopy(self.data)
            change(self.trusted(data))
            with self.subTest(change=change), self.assertRaises(c.Invalid):
                c.validate_map(data, self.portable)

    def test_trusted_obligation_cases_and_guards_must_live_in_its_file(self):
        data = copy.deepcopy(self.data)
        obligation = next(o for f in data["features"] for o in f["obligations"] if o["check"] == self.ID)
        obligation["cases"][0]["file"] = "Tests/ZeusAppTests/ScribeComponentJourneyTests.swift" \
            if obligation["cases"][0]["file"] != "Tests/ZeusAppTests/ScribeComponentJourneyTests.swift" else "Tests/ZeusAppTests/OwnedWindowEventDriver.swift"
        with self.assertRaises(c.Invalid):
            c.validate_map(data, self.portable)
        checks = c.validate_map(self.data, self.portable)
        ledger = c.load(c.ROOT / "qa/regressions.json")
        row = next(r for r in ledger["regressions"] if r["check"] == self.ID)
        row["guard"]["file"] = "qa/closed-loop/tests/test_gate.py"
        row["guard"]["function"] = "test_complete_current_revision_evidence_passes"
        with self.assertRaises(c.Invalid):
            c.validate_registry(ledger, checks)

    def test_runner_reports_not_run_in_development_and_blocked_in_full_without_executing(self):
        definition = self.trusted()
        for mode, status in (("development", "not-run"), ("full", "blocked")):
            with self.subTest(mode=mode), patch.object(runner, "execute", side_effect=AssertionError("must not execute")):
                row = runner.run_check(definition, SimpleNamespace(mode=mode, jobs=1, timeout=1), Path("/nonexistent"), None)
                self.assertEqual((row["status"], row["command"], row["exit_code"], row["artifacts"]), (status, [], None, []))
                self.assertTrue(row["reason"])


class EvidenceContractTests(unittest.TestCase):
    def test_swift_nonzero_empty_missing_or_ambiguous_summary_is_failure(self):
        passed = "✔ Test actualCase() passed after 0.1 seconds.\n✔ Test run with 1 test in 1 suite passed after 0.1 seconds.\n"
        self.assertEqual(c.swift_summary(passed, 0), (1, 1, ["actualCase"]))
        for text, code in [(passed, 1), ("", 0), (passed.replace("1 test", "0 tests"), 0),
                           (passed + passed, 0), (passed.replace("✔ Test actualCase() passed after 0.1 seconds.\n", ""), 0),
                           (passed + "✘ Test bad() failed\n", 0)]:
            with self.assertRaises(c.Invalid):
                c.swift_summary(text, code)

    # Lines as Swift Testing prints them for a declared `withKnownIssue` (Xcode 26.3 uses the
    # failure glyph, newer toolchains use a heavy bar).
    @staticmethod
    def known_issue_log(mark="✘"):
        return (
            f"{mark} Test target_gap() recorded a known issue at BenchTests.swift:9:5: Expectation failed: (a → 3) <= (b → 1)\n"
            "↳ Three captures per step until L1\n"
            f"{mark} Test target_gap() passed after 0.007 seconds with 1 known issue.\n"
            "✔ Test baseline_counts() passed after 0.001 seconds.\n"
            f'{mark} Suite "Desktop bench" passed after 0.304 seconds with 1 known issue.\n'
            f"{mark} Test run with 2 tests in 1 suite passed after 0.391 seconds with 1 known issue.\n"
        )

    def test_declared_known_issue_alone_passes(self):
        for mark in ("✘", "━"):
            with self.subTest(mark):
                log = self.known_issue_log(mark)
                self.assertEqual(c.swift_summary(log, 0, ("target_gap",)), (2, 1, ["baseline_counts", "target_gap"]))
                self.assertFalse(c.swift_log_has_failure(log, ("target_gap",)))
                self.assertTrue(c.swift_log_complete(log))

    def test_real_failure_beside_a_known_issue_fails(self):
        log = self.known_issue_log()
        rejected = {
            "recorded issue": log + "✘ Test bad() recorded an issue at BenchTests.swift:20:5: Expectation failed: false\n",
            "failed test": log + "✘ Test bad() failed after 0.001 seconds with 1 issue.\n",
            "issues including known ones": log.replace(
                "passed after 0.391 seconds with 1 known issue.",
                "failed after 0.391 seconds with 2 issues (including 1 known issue)."),
            "torn line hiding a failure": log.replace("(b → 1)\n", "(b → 1)✘ Test bad() failed after 0.1 seconds\n"),
        }
        for name, text in rejected.items():
            with self.subTest(name):
                self.assertTrue(c.swift_log_has_failure(text, ("target_gap",)))
                with self.assertRaises(c.Invalid):
                    c.swift_summary(text, 0, ("target_gap",))

    def test_crash_after_a_known_issue_fails(self):
        crashed = self.known_issue_log().split("✔ Test baseline_counts")[0]
        for code in (-11, 1, 0):
            with self.subTest(code), self.assertRaises(c.Invalid):
                c.swift_summary(crashed + "error: Exited with unexpected signal code 11\n", code)

    def test_known_issue_that_unexpectedly_passes_fails(self):
        log = (
            "✘ Test target_gap() recorded an issue at BenchTests.swift:9:5: Known issue was not recorded\n"
            "✘ Test target_gap() failed after 0.007 seconds with 1 issue.\n"
            "✘ Test run with 1 test in 1 suite failed after 0.391 seconds with 1 issue.\n"
        )
        for code in (1, 0):
            with self.subTest(code), self.assertRaises(c.Invalid):
                c.swift_summary(log, code)

    def test_an_undeclared_known_issue_fails(self):
        for mark in ("✘", "━"):
            log = self.known_issue_log(mark)
            summary_only = "".join(line for line in log.splitlines(True) if "target_gap" not in line)
            for name, text, known in (("nothing declared", log, ()), ("another test declared", log, ("other",)),
                                      ("only the totals mention it", summary_only, ())):
                with self.subTest(mark=mark, case=name):
                    self.assertTrue(c.swift_log_has_failure(text, known))
                    with self.assertRaises(c.Invalid):
                        c.swift_summary(text, 0, known)

    def test_a_declared_known_issue_that_no_longer_fails_fails(self):
        log = ("✔ Test target_gap() passed after 0.007 seconds.\n"
               "✔ Test run with 1 test in 1 suite passed after 0.391 seconds.\n")
        with self.assertRaisesRegex(c.Invalid, "target_gap"):
            c.swift_summary(log, 0, ("target_gap",))

    def test_torn_portable_pointing_log_marks_required_cases_not_run(self):
        # Exact portable-pointing test.log from artifact 14448317026 (run 44344835181).
        # Stdout lines were torn, so the text parser never sees these pass lines.
        log = (Path(__file__).resolve().parent / "fixtures" / "portable-pointing-44344835181.log").read_text()
        _, _, functions = c.swift_summary(log, 0)
        check = {"status": "passed", "passed_functions": functions}
        for name in ("holdStartsImmediately", "oneXDisplayWithANegativeOrigin"):
            with self.assertRaises(c.Invalid) as caught:
                c.case_passed({"file": "Tests/ZeusCoreTests/PointingKeyGestureTests.swift", "function": name}, check, Path("/unused"))
            self.assertIn(f"required case did not run: {name}", str(caught.exception))

    def test_structured_results_keep_cases_the_torn_log_dropped(self):
        text = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="2" failures="0" skipped="0" time="0.001">
    <testcase classname="PointingKeyGestureTests" name="holdStartsImmediately()" time="0.001" />
    <testcase classname="PointingOverlayGeometryTests" name="oneXDisplayWithANegativeOrigin()" time="0.001" />
  </testsuite>
</testsuites>
"""
        count, suites, functions = c.swift_structured_results(text, 0)
        self.assertEqual((count, suites), (2, 1))
        self.assertEqual(functions, ["holdStartsImmediately", "oneXDisplayWithANegativeOrigin"])
        failed = text.replace('name="holdStartsImmediately()" time="0.001" />',
                              'name="holdStartsImmediately()" time="0.001"><failure message="no">x</failure></testcase>')
        with self.assertRaises(c.Invalid):
            c.swift_structured_results(failed, 0)
        skipped = text.replace(
            '<testcase classname="PointingOverlayGeometryTests" name="oneXDisplayWithANegativeOrigin()" time="0.001" />',
            '<testcase classname="PointingOverlayGeometryTests" name="oneXDisplayWithANegativeOrigin()" time="0.001"><skipped /></testcase>')
        with self.assertRaises(c.Invalid):
            c.swift_structured_results(skipped, 0)

    def test_structured_results_fail_closed_when_a_required_case_is_missing(self):
        text = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="1" failures="0" skipped="0" time="0.001">
    <testcase classname="PointingKeyGestureTests" name="holdStartsImmediately()" time="0.001" />
  </testsuite>
</testsuites>
"""
        _, _, functions = c.swift_structured_results(text, 0)
        run = (c.ROOT / "qa/closed-loop/run.py").read_text()
        gate = (c.ROOT / "qa/closed-loop/gate.py").read_text()
        self.assertIn("--xunit-output", run)
        self.assertIn("swift_structured_results", run)
        self.assertIn("swift_structured_results", gate)
        check = {"status": "passed", "passed_functions": functions}
        c.case_passed({"file": "Tests/ZeusCoreTests/PointingKeyGestureTests.swift", "function": "holdStartsImmediately"}, check, Path("/unused"))
        with self.assertRaises(c.Invalid) as caught:
            c.case_passed({"file": "Tests/ZeusCoreTests/PointingOverlayGeometryTests.swift", "function": "oneXDisplayWithANegativeOrigin"}, check, Path("/unused"))
        self.assertIn("required case did not run: oneXDisplayWithANegativeOrigin", str(caught.exception))

    def test_structured_results_reject_unsafe_xml_and_nonzero_signals(self):
        passing = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="1" failures="0" skipped="0" time="0.001">
    <testcase classname="S" name="holdStartsImmediately()" time="0.001" />
  </testsuite>
</testsuites>
"""
        clean_log = "✔ Test holdStartsImmediately() passed after 0.001 seconds.\n"
        count, suites, functions = c.swift_structured_results(passing, 0, clean_log)
        self.assertEqual((count, suites, functions), (1, 1, ["holdStartsImmediately"]))
        rejected = {
            "empty": ("", 0, ""),
            "truncated": ("<testsuites><testsuite>", 0, ""),
            "doctype": ('<!DOCTYPE testsuites [<!ENTITY x "holdStartsImmediately">]>'
                        '<testsuites><testsuite name="T" tests="1" failures="0" errors="0" skipped="0">'
                        '<testcase name="&x;()" classname="S" time="0.001"/></testsuite></testsuites>', 0, ""),
            "entity": (passing.replace(
                "<testcase",
                "<!ENTITY x \"a\"><testcase",
            ), 0, ""),
            "duplicate pass and fail": (passing.replace(
                "</testsuite>",
                '<testcase classname="S" name="holdStartsImmediately()" time="0.001"><failure message="no">x</failure></testcase></testsuite>',
            ), 0, ""),
            "nonzero exit": (passing, 1, clean_log),
            "failure diagnostic": (passing, 0, clean_log + "✘ Test bad() failed\n"),
            "nonzero failures": (passing.replace('failures="0"', 'failures="1"'), 0, clean_log),
            "nonzero errors": (passing.replace('errors="0"', 'errors="2"'), 0, clean_log),
            "nonzero skipped": (passing.replace('skipped="0"', 'skipped="1"'), 0, clean_log),
            "non-integer failures": (passing.replace('failures="0"', 'failures="no"'), 0, clean_log),
            "oversized": (passing + "<!--" + ("x" * (32 * 1024 * 1024)) + "-->", 0, clean_log),
        }
        for name, (text, code, log) in rejected.items():
            with self.subTest(name):
                with self.assertRaises(c.Invalid):
                    c.swift_structured_results(text, code, log)

    def test_xunit_counts_root_totals_and_bounded_read_fail_closed(self):
        one = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="1" failures="0" skipped="0" time="0.001">
    <testcase classname="S" name="holdStartsImmediately()" time="0.001" />
  </testsuite>
</testsuites>
"""
        torn = (Path(__file__).resolve().parent / "fixtures" / "portable-pointing-44344835181.log").read_text()
        clean = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="2" failures="0" skipped="0" time="0.001">
    <testcase classname="PointingKeyGestureTests" name="holdStartsImmediately()" time="0.001" />
    <testcase classname="PointingOverlayGeometryTests" name="oneXDisplayWithANegativeOrigin()" time="0.001" />
  </testsuite>
</testsuites>
"""
        _, _, functions = c.swift_structured_results(clean, 0, torn)
        self.assertEqual(functions, ["holdStartsImmediately", "oneXDisplayWithANegativeOrigin"])
        with self.subTest("truncated"):
            with self.assertRaises(c.Invalid):
                c.swift_structured_results("<testsuites><testsuite>", 0)
        with self.subTest("empty suite"):
            empty = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="0" failures="0" skipped="0" time="0"></testsuite>
</testsuites>
"""
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(empty, 0)
        with self.subTest("tests count mismatch"):
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(one.replace('tests="1"', 'tests="2"'), 0)
        with self.subTest("root failures"):
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(one.replace("<testsuites>", '<testsuites failures="1">'), 0)
        with self.subTest("root malformed"):
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(one.replace("<testsuites>", '<testsuites errors="no">'), 0)
        with self.subTest("nested mismatch"):
            nested = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="Outer" errors="0" tests="5" failures="0" skipped="0">
    <testsuite name="Inner" errors="0" tests="1" failures="0" skipped="0">
      <testcase classname="S" name="holdStartsImmediately()" time="0.001" />
    </testsuite>
  </testsuite>
</testsuites>
"""
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(nested, 0)
        with self.subTest("bom"):
            _, _, bom_functions = c.swift_structured_results("\ufeff" + one, 0)
            self.assertEqual(bom_functions, ["holdStartsImmediately"])
        with self.subTest("nested direct counts"):
            nested_ok = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="Outer" errors="0" tests="0" failures="0" skipped="0">
    <testsuite name="Inner" errors="0" tests="1" failures="0" skipped="0">
      <testcase classname="S" name="holdStartsImmediately()" time="0.001" />
    </testsuite>
  </testsuite>
</testsuites>
"""
            _, _, nested_functions = c.swift_structured_results(nested_ok, 0)
            self.assertEqual(nested_functions, ["holdStartsImmediately"])
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "results-swift-testing.xml"
            path.write_bytes("x".encode() * 9)
            with self.subTest("bounded read"):
                with self.assertRaises(c.Invalid):
                    c.read_swift_testing_xunit(path, limit=8)
            path.write_bytes("\xff\xfe<\x00".encode("latin1") if False else b"\xff\xfe<\x00")
            with self.subTest("utf-16"):
                with self.assertRaises(c.Invalid):
                    c.read_swift_testing_xunit(path, limit=32)

    def test_xunit_testcase_must_sit_in_a_suite_and_paths_stay_closed(self):
        one = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="1" failures="0" skipped="0" time="0.001">
    <testcase classname="S" name="holdStartsImmediately()" time="0.001" />
  </testsuite>
</testsuites>
"""
        stray = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testcase classname="S" name="outside()" time="0.001" />
  <testsuite name="TestResults" errors="0" tests="1" failures="0" skipped="0" time="0.001">
    <testcase classname="S" name="holdStartsImmediately()" time="0.001" />
  </testsuite>
</testsuites>
"""
        wrapped = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" tests="0" failures="0" skipped="0" time="0.001">
    <wrapper>
      <testcase classname="S" name="holdStartsImmediately()" time="0.001" />
    </wrapper>
  </testsuite>
</testsuites>
"""
        with self.subTest("testcase directly under testsuites"):
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(stray, 0)
        with self.subTest("testcase outside a testsuite"):
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(wrapped, 0)
        with self.subTest("missing tests"):
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(one.replace(' tests="1"', ""), 0)
        with self.subTest("tests not an integer"):
            with self.assertRaises(c.Invalid):
                c.swift_structured_results(one.replace('tests="1"', 'tests="no"'), 0)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "results-swift-testing.xml"
            target.write_text(one)
            link = root / "linked.xml"
            link.symlink_to(target)
            with self.subTest("symlink"):
                with self.assertRaises(c.Invalid):
                    c.read_swift_testing_xunit(link)
            folder = root / "not-a-file"
            folder.mkdir()
            with self.subTest("not a regular file"):
                with self.assertRaises(c.Invalid):
                    c.read_swift_testing_xunit(folder)

    def test_python_skips_and_zero_cases_do_not_pass(self):
        passed = "test_one (Suite.test_one) ... ok\nRan 1 test in 0.1s\nOK\n"
        self.assertEqual(runner.python_summary(passed, 0), (1, 1, ["test_one"]))
        for text in [passed.replace("OK", "OK (skipped=1)"), passed.replace("Ran 1 test", "Ran 0 tests"),
                     passed.replace("... ok", "... skipped")]:
            with self.assertRaises(c.Invalid):
                runner.python_summary(text, 0)

    def test_manifest_omission_hash_tampering_and_compiled_byte_tampering_fail(self):
        portable = runner.portable_module()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            actual = portable.prepare(root / "actual", "presentation")
            expected = portable.prepare(root / "expected", "presentation")
            c.manifest_matches(actual, expected)
            manifest = actual / "validation-manifest.json"
            original = manifest.read_bytes()
            data = c.load(manifest)
            data["files"].pop()
            manifest.write_text(json.dumps(data))
            with self.assertRaises(c.Invalid):
                c.manifest_matches(actual, expected)
            manifest.write_bytes(original)
            copied = actual / "Sources/ZeusCore/PortableExcerpts.swift"
            copied.write_text(copied.read_text() + "\n// changed compiled bytes\n")
            with self.assertRaises(c.Invalid):
                c.manifest_matches(actual, expected)

    def test_excerpt_case_outside_compiled_boundary_cannot_borrow_group_pass(self):
        portable = runner.portable_module()
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            package = portable.prepare(output, "scribe")
            case = {"file": "Tests/ZeusCoreTests/ScribeLiveLogicTests.swift", "function": "inventedOutsideExcerpt"}
            row = {"status": "passed", "package": str(package.relative_to(output)), "passed_functions": [case["function"]]}
            with self.assertRaises(c.Invalid):
                c.case_passed(case, row, output)

    def test_same_named_test_in_another_file_cannot_lend_its_pass(self):
        portable = runner.portable_module()
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            package = portable.prepare(output, "presentation")
            function = "lateWordTimingsCannotReviveACancelledDrawing"
            case = {"file": "Tests/ZeusCoreTests/SpeechTimelineTests.swift", "function": function}
            row = {"status": "passed", "package": "presentation", "passed_functions": [function]}
            c.case_passed(case, row, output)
            duplicate = package / "Tests/ZeusCoreTests/Duplicate.swift"
            duplicate.write_text(f"import Testing\nstruct Duplicate {{\n @Test func {function}() {{}}\n}}\n")
            with self.assertRaises(c.Invalid):
                c.case_passed(case, row, output)

    def test_ordinary_helper_is_not_an_executed_test_declaration(self):
        self.assertEqual(c.runnable_functions("struct A {\n func guardName() {}\n}"), [])
        self.assertEqual(c.runnable_functions("struct A {\n @MainActor @Test func guardName() {}\n}"), ["guardName"])

    def test_cross_host_receipt_normalizes_checkout_path_but_not_platform_or_code(self):
        portable = runner.portable_module()
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            actual = portable.prepare(output / "a", "buddy", platform_name="darwin")
            expected = portable.prepare(output / "b", "buddy", platform_name="darwin")
            manifest = actual / "validation-manifest.json"
            data = c.load(manifest)
            data["repository"] = "/Users/runner/work/Zeus/Zeus"
            manifest.write_text(json.dumps(data))
            c.manifest_matches(actual, expected)
            linux = portable.prepare(output / "linux", "buddy", platform_name="linux")
            with self.assertRaises(c.Invalid):
                c.manifest_matches(actual, linux)

    def test_scribe_group_gets_the_linux_geometry_import_for_its_card_file(self):
        portable = runner.portable_module()
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            linux = portable.prepare(output / "linux", "scribe", platform_name="linux")
            self.assertTrue((linux / "Sources/CoreGraphics/FoundationGeometry.swift").is_file())
            self.assertIn("CoreGraphics", c.load(linux / "validation-manifest.json")["compatibility"])
            darwin = portable.prepare(output / "darwin", "scribe", platform_name="darwin")
            self.assertFalse((darwin / "Sources/CoreGraphics").exists())

    def test_extra_versioned_package_manifest_cannot_change_compiled_recipe(self):
        portable = runner.portable_module()
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            actual = portable.prepare(output / "a", "presentation")
            expected = portable.prepare(output / "b", "presentation")
            (actual / "Package@swift-6.0.swift").write_text("// different package\n")
            with self.assertRaises(c.Invalid):
                c.manifest_matches(actual, expected)

    def test_input_snapshot_detects_code_changes_and_excludes_archived_evidence(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            (root / "Sources").mkdir()
            source = root / "Sources/fixture.swift"
            source.write_text("let value = 1\n")
            output = root / "output"
            output.mkdir()
            before = c.source_snapshot(root, output)
            (output / "result.json").write_text("{}")
            (root / "docs").mkdir()
            (root / "docs/plan.md").write_text("evidence description")
            receipts = root / "qa/receipts/run"
            receipts.mkdir(parents=True)
            (receipts / "result.json").write_text("{}")
            self.assertEqual(c.source_snapshot(root, output), before)
            source.write_text("let value = 2\n")
            self.assertNotEqual(c.source_snapshot(root, output), before)

    def test_output_root_alias_does_not_make_receipt_an_input(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            root = base / "actual"
            root.mkdir()
            subprocess.run(["git", "init", "-q", str(root)], check=True)
            (root / "Sources").mkdir()
            (root / "Sources/fixture.swift").write_text("let value = 1\n")
            (root / "output").mkdir()
            alias = base / "alias"
            alias.symlink_to(root, target_is_directory=True)
            before = c.source_snapshot(alias, alias / "output")
            (root / "output/result.json").write_text("{}")
            self.assertEqual(c.source_snapshot(alias, alias / "output"), before)
            self.assertEqual(c.source_snapshot(root, root / "output"), before)

    def test_portable_package_uses_the_production_macos_floor(self):
        portable = runner.portable_module()
        production = (c.ROOT / "Package.swift").read_text()
        self.assertIn('platforms: [.macOS("14.2")]', production)
        with tempfile.TemporaryDirectory() as directory:
            package = portable.prepare(Path(directory), "polyglot", platform_name="darwin")
            self.assertIn('platforms: [.macOS("14.2")]', (package / "Package.swift").read_text())

    def test_windows_path_package_omits_the_macos_floor_and_the_app_target(self):
        portable = runner.portable_module()
        share = self._windows_share()
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            package = portable.prepare(output / "win", "windows-path", platform_name="win32")
            text = (package / "Package.swift").read_text()
            self.assertNotIn('platforms: [.macOS("14.2")]', text)
            self.assertNotIn('.executable(name: "Zeus"', text)
            manifest = c.load(package / "validation-manifest.json")
            self.assertEqual(manifest["platform"], "win32")
            sources = [row["source"] for row in manifest["files"]]
            self.assertEqual(sources, [
                "Sources/ZeusCore/ZeusPaths.swift",
                "Tests/ZeusCoreTests/ZeusPathLayoutTests.swift",
                "Tests/ZeusCoreTests/ZeusPathReadoutTests.swift",
            ])
            self.assertEqual(share.windows_package_rejects(text, sources), [])
            darwin = portable.prepare(output / "mac", "windows-path", platform_name="darwin")
            self.assertIn('platforms: [.macOS("14.2")]', (darwin / "Package.swift").read_text())
            with self.assertRaises(ValueError):
                portable.prepare(output / "refused", "polyglot", platform_name="win32")

    def test_windows_share_markers_match_the_app_package_and_the_doc(self):
        share = self._windows_share()
        markers = share.mac_os_only_markers()
        self.assertIn("Sources/Zeus", markers)
        self.assertIn("FluidAudio", markers)
        self.assertNotIn("Sources/ZeusCore", markers)
        package = share.production_package_text()
        self.assertIn('platforms: [.macOS("14.2")]', package)
        self.assertIn('.executable(name: "Zeus", targets: ["Zeus"])', package)
        for marker in ("ZeusFling", "ZeusObjCGuard", "ZeusWhisperKit", "CZeusVisual", "FluidAudio"):
            self.assertIn(marker, package)
        self.assertEqual(share.shared_source(), "Sources/ZeusCore/ZeusPaths.swift")
        self.assertIn("bin", share.shared_interior_names())
        doc = (c.ROOT / "docs/WINDOWS-BUILD.md").read_text()
        self.assertIn("tip_exact_pass", doc)
        self.assertIn("Soft digests are void", doc)
        self.assertIn("Pull request 754", doc)
        self.assertIn("Sources/ZeusCore/ZeusPaths.swift", doc)
        self.assertIn("%APPDATA%\\Zeus", doc)
        self.assertIn("does not record a tip-exact PASS", doc)
        self.assertNotIn("tip-exact PASS of f808aa66 stands", doc)

    def _windows_share(self):
        import importlib.util
        path = c.ROOT / "qa/windows-build/share.py"
        spec = importlib.util.spec_from_file_location("zeus_windows_share", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_mac_geometry_excerpts_preserve_their_required_framework_import(self):
        portable = runner.portable_module()
        for group, original in [("presentation", "Mac/AXSnapshot.swift"),
                                ("recordly-geometry", "Present/CompanionMotion.swift")]:
            with self.subTest(group=group), tempfile.TemporaryDirectory() as directory:
                self.assertIn("import CoreGraphics", (c.ROOT / "Sources/ZeusCore" / original).read_text())
                package = portable.prepare(Path(directory), group, platform_name="darwin")
                self.assertTrue((package / "Sources/ZeusCore/PortableExcerpts.swift").read_text().startswith("import Foundation\nimport CoreGraphics\n"))
                self.assertEqual(c.load(package / "validation-manifest.json")["excerpt_imports"], ["Foundation", "CoreGraphics"])

    def test_duplicate_json_keys_cannot_overwrite_failure_with_success(self):
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory) / "receipt.json"
            file.write_text('{"status":"failed","status":"passed"}')
            with self.assertRaises(c.Invalid):
                c.load(file)

    def test_test_paths_cannot_escape_repository(self):
        for path in ["../secret.swift", "/tmp/secret.swift", "Tests\\secret.swift"]:
            with self.assertRaises(c.Invalid):
                c.relative_file(path)

    def test_timeout_or_missing_tool_is_failed_command_with_log(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "tool.log"
            code, _ = runner.execute(["/zeus/no-such-executable"], log, 1)
            self.assertEqual(code, 127)
            self.assertIn("COULD NOT START", log.read_text())


def swift_log(names, summary_count=None, lost=()):
    """A Swift Testing console log: one outcome line per test, minus the lines the runner dropped."""
    lines = [f"◇ Test {name}() started.\n" for name in names]
    lines += [f"✔ Test {name}() passed after 0.1 seconds.\n" for name in names if name not in lost]
    count = len(names) if summary_count is None else summary_count
    return "".join(lines) + f"✔ Test run with {count} tests in 1 suite passed after 0.1 seconds.\n"


class DroppedLogLineTests(unittest.TestCase):
    """swift test can drop console lines under machine load; a log that lost any is not evidence."""

    def test_log_with_every_outcome_line_is_complete(self):
        self.assertTrue(c.swift_log_complete(swift_log(["one", "two", "three"])))

    def test_log_missing_an_outcome_line_is_incomplete(self):
        self.assertFalse(c.swift_log_complete(swift_log(["one", "two", "three"], lost=("two",))))

    def test_skipped_and_display_named_tests_and_case_lines_still_count_once(self):
        log = ("◇ Test one() started.\n✔ Test one() passed after 0.1 seconds.\n"
               "➜ Test skippedOne() skipped.\n"
               '✔ Test "A display name" passed after 0.1 seconds.\n'
               "◇ Test many(_:) started.\n"
               '✔ Test case passing 1 argument x → "a" to many(_:) passed after 0.1 seconds.\n'
               '✔ Test case passing 1 argument x → "b" to many(_:) passed after 0.1 seconds.\n'
               "✔ Test many(_:) passed after 0.1 seconds with 2 test cases.\n"
               "✔ Test run with 4 tests in 1 suite passed after 0.1 seconds.\n")
        self.assertTrue(c.swift_log_complete(log))
        self.assertFalse(c.swift_log_complete(log.replace("4 tests", "5 tests")))

    def test_a_line_cut_by_another_write_does_not_count(self):
        log = swift_log(["one", "two"]).replace(
            "✔ Test two() passed after 0.1 seconds.\n", "✔ Test two✔ Suite Cut passed after 0.1 seconds.\n")
        self.assertFalse(c.swift_log_complete(log))

    def test_log_without_one_summary_is_incomplete(self):
        self.assertFalse(c.swift_log_complete(""))
        self.assertFalse(c.swift_log_complete(swift_log(["one"]) * 2))


class PortableRetryTests(unittest.TestCase):
    ATTEMPT_LIMIT = 3

    def run_portable(self, logs):
        """Run one portable check whose successive attempts write the given logs; return row and call count."""
        calls = []
        def execute(command, log, timeout, environment=None):
            text = logs[min(len(calls), len(logs) - 1)]
            log.write_text(text)
            # swift test also writes structured results beside the console log; they keep every case the log lost.
            names = re.findall(r"◇ Test (\w+)\(\) started", text)
            cases = "".join(f'<testcase classname="S" name="{name}()" time="0.1"/>' for name in names)
            c.swift_testing_xunit_path(log.parent / "results.xml").write_text(
                '<?xml version="1.0" encoding="UTF-8"?><testsuites><testsuite name="TestResults" errors="0" '
                f'tests="{len(names)}" failures="0" skipped="0" time="0.1">{cases}</testsuite></testsuites>')
            calls.append(command)
            return 0, 0.1
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            def prepare(folder, group, **keywords):
                package = Path(folder) / "package"
                package.mkdir(exist_ok=True)
                (package / "validation-manifest.json").write_text("{}")
                return package
            portable = SimpleNamespace(prepare=prepare)
            definition = {"id": "portable-synthetic", "kind": "portable", "scope": "Synthetic.", "group": "synthetic"}
            with patch.object(runner, "execute", side_effect=execute), patch.object(runner, "manifest_matches"), \
                 patch.object(runner, "portable_module", return_value=portable), patch("builtins.print"):
                row = runner.run_check(definition, SimpleNamespace(mode="development", jobs=1, timeout=5), output, portable)
            kept = sorted(path.name for path in (output / "portable-synthetic").glob("test*.log"))
        return row, len(calls), kept

    def test_a_dropped_line_is_retried_and_the_complete_log_is_the_evidence(self):
        lossy = swift_log(["one", "two"], lost=("two",))
        row, calls, kept = self.run_portable([lossy, swift_log(["one", "two"])])
        self.assertEqual((row["status"], calls, row["passed_functions"]), ("passed", 2, ["one", "two"]))
        self.assertEqual(kept, ["test.attempt-1.log", "test.log"])

    def test_a_complete_log_runs_once(self):
        row, calls, kept = self.run_portable([swift_log(["one", "two"])])
        self.assertEqual((row["status"], calls, kept), ("passed", 1, ["test.log"]))

    def test_parameterized_swift_testing_log_is_complete(self):
        log = (
            "✔ Test plainCase() passed after 0.001 seconds.\n"
            "✔ Test parameterizedCase(_:) with 7 test cases passed after 0.003 seconds.\n"
            "✔ Test run with 2 tests in 1 suite passed after 0.01 seconds.\n"
        )
        self.assertTrue(c.swift_log_complete(log))
        count, suites, functions = c.swift_summary(log, 0)
        self.assertEqual((count, suites, functions), (2, 1, ["parameterizedCase", "plainCase"]))

    def test_a_log_that_stays_incomplete_stops_at_the_attempt_limit_and_is_not_a_pass(self):
        lossy = swift_log(["one", "two"], lost=("two",))
        row, calls, _ = self.run_portable([lossy])
        self.assertEqual(calls, self.ATTEMPT_LIMIT)
        self.assertEqual(row["status"], "failed")
        self.assertIn("incomplete", row.get("reason", ""))
        self.assertNotEqual(row.get("passed_functions"), ["one", "two"])

    def test_a_recorded_failure_is_not_replaced_by_a_later_pass(self):
        failed = "✘ Test one() recorded an issue: expected value\n✘ Test run with 1 test in 1 suite failed after 0.1 seconds.\n"
        passed = swift_log(["one"])
        calls = []
        def execute(command, log, timeout, environment=None):
            log.write_text(failed if not calls else passed)
            calls.append(command)
            return 0, 0.1
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            def prepare(folder, group, **keywords):
                package = Path(folder) / "package"
                package.mkdir(exist_ok=True)
                return package
            portable = SimpleNamespace(prepare=prepare)
            definition = {"id": "portable-synthetic", "kind": "portable", "scope": "Synthetic.", "group": "synthetic"}
            with patch.object(runner, "execute", side_effect=execute), patch("builtins.print"):
                row = runner.run_check(definition, SimpleNamespace(mode="development", jobs=1, timeout=5), output, portable)
        self.assertEqual((row["status"], len(calls)), ("failed", 1))
        self.assertNotIn("passed", row["status"])

    def test_a_structured_failure_is_not_retried_into_a_later_pass(self):
        lossy = swift_log(["one", "two"], lost=("two",))
        calls = []

        def execute(command, log, timeout, environment=None):
            failed = not calls
            log.write_text(lossy if failed else swift_log(["one", "two"]))
            xunit = c.swift_testing_xunit_path(log.parent / "results.xml")
            if failed:
                xunit.write_text(
                    '<?xml version="1.0"?><testsuites><testsuite name="T" tests="1" failures="1" errors="0" skipped="0">'
                    '<testcase classname="S" name="one()" time="0.1"><failure message="flake">no</failure></testcase>'
                    "</testsuite></testsuites>")
            else:
                xunit.write_text(
                    '<?xml version="1.0"?><testsuites><testsuite name="T" tests="2" failures="0" errors="0" skipped="0">'
                    '<testcase classname="S" name="one()" time="0.1"/>'
                    '<testcase classname="S" name="two()" time="0.1"/>'
                    "</testsuite></testsuites>")
            calls.append(command)
            return 0, 0.1

        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)

            def prepare(folder, group, **keywords):
                package = Path(folder) / "package"
                package.mkdir(exist_ok=True)
                return package

            portable = SimpleNamespace(prepare=prepare)
            definition = {"id": "portable-synthetic", "kind": "portable", "scope": "Synthetic.", "group": "synthetic"}
            with patch.object(runner, "execute", side_effect=execute), patch("builtins.print"):
                row = runner.run_check(definition, SimpleNamespace(mode="development", jobs=1, timeout=5), output, portable)
        self.assertEqual((row["status"], len(calls)), ("failed", 1))

    def test_a_failing_run_is_never_retried(self):
        failed = "✘ Test one() recorded an issue: expected value\n✘ Test run with 1 test in 1 suite failed after 0.1 seconds.\n"
        calls = []
        def execute(command, log, timeout, environment=None):
            log.write_text(failed)
            calls.append(command)
            return 1, 0.1
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            def prepare(folder, group, **keywords):
                package = Path(folder) / "package"
                package.mkdir(exist_ok=True)
                return package
            portable = SimpleNamespace(prepare=prepare)
            definition = {"id": "portable-synthetic", "kind": "portable", "scope": "Synthetic.", "group": "synthetic"}
            with patch.object(runner, "execute", side_effect=execute), patch("builtins.print"):
                row = runner.run_check(definition, SimpleNamespace(mode="development", jobs=1, timeout=5), output, portable)
        self.assertEqual((row["status"], len(calls)), ("failed", 1))


class NativeBuildBarrierTests(unittest.TestCase):
    def definitions(self):
        return [{"id": "native-" + name, "kind": "native-fixture", "tier": "native-integration",
                 "scope": "Synthetic runner control-flow fixture only.", "suite": name,
                 "file": "Tests/ZeusAppTests/" + name + ".swift"} for name in ["FirstTests", "SecondTests", "ThirdTests"]]

    def run_matrix(self, output, build_code=0, failed_suite=None, visual_code=0):
        commands = []
        def execute(command, log, timeout, environment=None):
            commands.append(command)
            if command == runner.VISUAL_LIBRARY_COMMAND:
                log.write_text("build-visual-lib: up to date\n" if visual_code == 0 else "error: visual library build failed\n")
                return visual_code, 0.05
            if command[1] == "build":
                log.write_text("error: synthetic compiler failure\n" if build_code else "Build complete! (0.1s)\n")
                return build_code, 0.1
            if failed_suite and any(failed_suite in argument for argument in command):
                log.write_text("✘ Test syntheticCase() recorded an issue: expected value\n")
                return 1, 0.1
            log.write_text("✔ Test syntheticCase() passed after 0.1 seconds.\n✔ Test run with 1 test in 1 suite passed after 0.1 seconds.\n")
            if "--event-stream-output-path" in command:
                Path(command[command.index("--event-stream-output-path") + 1]).write_text("{}\n")
            return 0, 0.1
        result = {"checks": [], "source_snapshot_sha256": "a" * 64}
        with patch.object(runner.platform, "system", return_value="Darwin"), \
             patch.object(runner, "snapshot", return_value={"sha256": "a" * 64}), \
             patch.object(runner, "execute", side_effect=execute), patch("builtins.print"), \
             patch.object(runner, "discover_native", return_value={"status": "passed"}), \
             patch.object(runner.native, "validate_discovery_receipt", return_value={}), \
             patch.object(runner.native, "execution", return_value={"tests": 1, "suites": 1, "parameter_cases": 0,
                          "passed_cases": [{"file": "synthetic", "function": "syntheticCase"}]}):
            runner.run_checks(self.definitions(), SimpleNamespace(mode="full", jobs=2, timeout=10), output, None, result)
        return result, commands

    def test_native_budget_stays_above_the_hosted_core_module(self):
        self.assertEqual(runner.command_timeout(SimpleNamespace(timeout=1800)), 1800)
        self.assertEqual(runner.command_timeout(SimpleNamespace(timeout=10), native=True), 10)
        self.assertEqual(runner.command_timeout(SimpleNamespace(timeout=10, native_timeout=3600), native=True), 3600)
        workflow = (c.ROOT / ".github/workflows/build.yml").read_text()
        feature = workflow.split("\n  feature-map:\n", 1)[1].split("\n  required-checks:\n", 1)[0]
        self.assertIn("\n    timeout-minutes: 180\n", feature)
        self.assertIn(
            'python3 qa/closed-loop/run.py --mode "$ZEUS_FEATURE_MODE" --jobs 4 --native-timeout 3600 '
            '--output "$RUNNER_TEMP/zeus-results/feature-map"',
            feature,
        )
        self.assertLess(feature.index("path: .build"), feature.index("qa/closed-loop/run.py"))
        self.assertIn("~/Library/Caches/org.swift.swiftpm", feature)
        seen = []

        def execute(command, log, timeout, environment=None):
            seen.append((command[1], timeout))
            if command[1] == "scripts/build-visual-lib.sh":
                log.write_text("visual library ready\n")
                return 0, 0.1
            if command[1] == "build":
                log.write_text("Build complete! (0.1s)\n")
                return 0, 0.1
            log.write_text("not a suite\n")
            return 1, 0.1

        args = SimpleNamespace(mode="full", jobs=2, timeout=10, native_timeout=3600)
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            result = {"checks": [], "source_snapshot_sha256": "a" * 64}
            with patch.object(runner.platform, "system", return_value="Darwin"), \
                 patch.object(runner, "snapshot", return_value={"sha256": "a" * 64}), \
                 patch.object(runner, "execute", side_effect=execute), patch("builtins.print"), \
                 patch.object(runner.native, "validate_discovery_receipt", return_value={}):
                runner.run_checks(self.definitions()[:1], args, output, None, result)
            self.assertEqual(seen[:2], [("scripts/build-visual-lib.sh", 3600), ("build", 3600)])
            self.assertGreaterEqual(len(seen), 4)
            self.assertTrue(all(timeout == 3600 for _, timeout in seen))

            def prepare(folder, group, **keywords):
                package = Path(folder) / "package"
                package.mkdir(exist_ok=True)
                return package

            portable_seen = []

            def portable_execute(command, log, timeout, environment=None):
                portable_seen.append(timeout)
                log.write_text("not a suite\n")
                return 1, 0.1

            with patch.object(runner, "execute", side_effect=portable_execute), patch("builtins.print"):
                runner.run_check(
                    {"id": "portable-synthetic", "kind": "portable", "scope": "Synthetic.", "group": "synthetic"},
                    args, output, SimpleNamespace(prepare=prepare))
            self.assertEqual(portable_seen, [10])

    def test_failed_common_build_blocks_every_native_suite_without_executing_tests(self):
        with tempfile.TemporaryDirectory() as directory:
            result, commands = self.run_matrix(Path(directory), build_code=1)
            self.assertEqual(commands, [runner.VISUAL_LIBRARY_COMMAND, ["swift", "build", "--build-tests", "--jobs", "2"]])
            self.assertEqual(result["native_build"]["status"], "failed")
            self.assertEqual(len(result["checks"]), 3)
            for check in result["checks"]:
                self.assertEqual((check["status"], check["blocker"], check["command"], check["tests"], check["artifacts"]),
                                 ("blocked", "native-build", [], 0, []))
            self.assertTrue((Path(directory) / "native-build/build.log").read_text().startswith("error:"))

    def test_one_runtime_failure_keeps_its_failure_and_runs_remaining_suites(self):
        with tempfile.TemporaryDirectory() as directory:
            result, commands = self.run_matrix(Path(directory), failed_suite="SecondTests")
            self.assertEqual(len(commands), 5)
            self.assertEqual(result["native_build"]["status"], "passed")
            self.assertEqual(result["native_build"]["command"], ["swift", "build", "--build-tests", "--jobs", "2"])
            self.assertEqual([c["status"] for c in result["checks"]], ["passed", "failed", "passed"])
            self.assertEqual(["--skip-build" in command for command in commands], [False, False, True, True, True])
            self.assertNotIn("blocker", result["checks"][1])

    def test_native_artifacts_allow_an_aliased_output_root_but_reject_redirected_children(self):
        with tempfile.TemporaryDirectory() as directory:
            parent = Path(directory).resolve()
            actual, alias = parent / "actual", parent / "alias"
            actual.mkdir()
            alias.symlink_to(actual, target_is_directory=True)
            result, _ = self.run_matrix(alias)
            self.assertEqual([row["status"] for row in result["checks"]], ["passed"] * 3)
            self.assertTrue(all(row["artifacts"] for row in result["checks"]))
            (actual / "redirected").symlink_to(actual / "native-FirstTests", target_is_directory=True)
            with self.assertRaises(c.Invalid):
                runner.artifact(alias / "redirected/test.log", alias)
            (actual / "linked.log").symlink_to(actual / "native-FirstTests/test.log")
            with self.assertRaises(c.Invalid):
                runner.artifact(alias / "linked.log", alias)

    def test_changed_source_after_compilation_cannot_execute_skip_build(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            result, _ = self.run_matrix(output)
            with patch.object(runner.platform, "system", return_value="Darwin"), \
                 patch.object(runner, "snapshot", return_value={"sha256": "b" * 64}), \
                 patch.object(runner, "execute") as execute:
                row = runner.run_check({**self.definitions()[0], "id": "native-Changed"},
                                       SimpleNamespace(mode="full", jobs=2, timeout=10), output, None, result["native_build"])
            execute.assert_not_called()
            self.assertEqual((row["status"], row["blocker"], row["command"]), ("blocked", "native-build", []))

    def test_visual_library_failure_blocks_the_compiler_before_swift(self):
        with tempfile.TemporaryDirectory() as directory:
            result, commands = self.run_matrix(Path(directory), visual_code=1)
            self.assertEqual(commands, [runner.VISUAL_LIBRARY_COMMAND])
            self.assertEqual(result["native_build"]["status"], "failed")
            self.assertEqual(result["native_build"]["command"], [])
            self.assertIn("visual library command exited 1", result["native_build"]["reason"])
            self.assertEqual(len(result["checks"]), 3)
            for check in result["checks"]:
                self.assertEqual((check["status"], check["blocker"], check["command"]), ("blocked", "native-build", []))

    def test_development_or_linux_never_attempts_a_native_build(self):
        for mode, host in [("development", "Darwin"), ("full", "Linux")]:
            with self.subTest(mode=mode, host=host), tempfile.TemporaryDirectory() as directory:
                result = {"checks": [], "source_snapshot_sha256": "a" * 64}
                with patch.object(runner.platform, "system", return_value=host), patch.object(runner, "execute") as execute:
                    runner.run_checks(self.definitions(), SimpleNamespace(mode=mode, jobs=2, timeout=10), Path(directory), None, result)
                execute.assert_not_called()
                self.assertNotIn("native_build", result)
                self.assertEqual({r["status"] for r in result["checks"]}, {"not-run" if mode == "development" else "blocked"})


class DeclaredTestCacheTests(unittest.TestCase):
    """The gate asks which tests a file declares once per case, so the answer is kept per file version."""

    def write(self, path, names):
        path.write_text("".join(f"    @Test func {name}() {{}}\n" for name in names))

    def test_second_ask_for_the_same_file_does_not_read_it_again(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "SampleTests.swift"
            self.write(path, ["first", "second"])
            self.assertEqual(c.declared_tests(path), ("first", "second"))
            with patch.object(Path, "read_text", side_effect=AssertionError("read again")):
                self.assertEqual(c.declared_tests(path), ("first", "second"))

    def test_a_changed_file_is_read_and_scanned_again(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "SampleTests.swift"
            self.write(path, ["first"])
            self.assertEqual(c.declared_tests(path), ("first",))
            self.write(path, ["first", "added"])
            self.assertEqual(c.declared_tests(path), ("first", "added"))

    def test_python_files_list_their_test_methods(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "test_sample.py"
            path.write_text("class T:\n    def test_one(self): pass\n    def helper(self): pass\n")
            self.assertEqual(c.declared_tests(path), ("test_one",))


class RegressionsJsonEscapeTests(unittest.TestCase):
    """qa/regressions.json keeps the unicode escapes both merge parents wrote: a merge that rewrites the file
    with ensure_ascii=False turns them into raw characters."""

    def setUp(self):
        self.text = (c.ROOT / "qa/regressions.json").read_text(encoding="utf-8")

    def test_no_raw_non_ascii_character_replaced_an_escape(self):
        raw = sorted({ch for ch in self.text if ord(ch) > 127})
        self.assertEqual(raw, [], "regressions.json holds raw non-ASCII characters: %r" % raw)


if __name__ == "__main__":
    unittest.main(verbosity=2)
