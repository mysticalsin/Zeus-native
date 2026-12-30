"""Isolated transaction/host contracts; never read or change this machine's preferences."""
import contextlib
import io
import json
import os
import re
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ci_motion_profile as profile


class DefaultsFixture:
    def __init__(self, value=True, fault=None):
        self.value, self.fault = value, fault
        self.writes = []

    def run(self, command, **options):
        assert command[0] == "/usr/bin/defaults"
        assert command[2:4] == [profile.DOMAIN, profile.KEY]
        assert options["timeout"] == 5 and options["env"]["LC_ALL"] == "C"
        action = command[1]
        code, output = 0, ""
        if action == "read-type":
            if self.value is None:
                code = 1
            else:
                output = "Type is boolean" if type(self.value) is bool else "Type is string"
        elif action == "read":
            output = "1" if self.value else "0"
        else:
            assert action == "write" and command[4] == "-bool"
            value = command[5] == "true"
            self.writes.append(value)
            if not (self.fault == "ignored-setup" and len(self.writes) == 1
                    or self.fault == "ignored-restore" and len(self.writes) == 2):
                self.value = value
            if (self.fault == "failed-setup" and len(self.writes) == 1
                    or self.fault == "failed-restore" and len(self.writes) == 2):
                code = 1
        return SimpleNamespace(returncode=code, stdout=output, stderr="PRIVATE_DIAGNOSTIC")


class CIMotionProfileTests(unittest.TestCase):
    @contextlib.contextmanager
    def context(self, fixture, native, *, system="Darwin", environment=None):
        environment = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted", **(environment or {})}
        with patch.dict(os.environ, environment, clear=True), patch.object(profile.platform, "system", return_value=system), \
             patch.object(profile.subprocess, "run", side_effect=fixture.run) as command, \
             patch.object(profile, "run_native", side_effect=native) as run, \
             patch.object(profile.signal, "signal"), contextlib.redirect_stdout(io.StringIO()) as output:
            yield command, run, output

    def test_local_self_hosted_and_non_mac_runs_never_touch_preferences(self):
        for system, environment in [("Linux", {}), ("Darwin", {"GITHUB_ACTIONS": "false"}),
                                    ("Darwin", {"RUNNER_ENVIRONMENT": "self-hosted"}),
                                    ("Darwin", {"GITHUB_ACTIONS": "false", profile.DISPOSABLE_OPT_IN: "1"}),
                                    ("Linux", {"RUNNER_ENVIRONMENT": "self-hosted", profile.DISPOSABLE_OPT_IN: "1"})]:
            with self.subTest(system=system, environment=environment):
                with self.context(DefaultsFixture(), lambda _: 0, system=system, environment=environment) as (command, run, _):
                    self.assertEqual(profile.main([]), 1)
                    command.assert_not_called()
                    run.assert_not_called()

    def test_disposable_third_party_mac_runner_opt_in_enables_and_restores_profile(self):
        fixture = DefaultsFixture(True)
        env = {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "self-hosted", profile.DISPOSABLE_OPT_IN: "1"}
        with self.context(fixture, lambda _: 0, environment=env):
            self.assertEqual(profile.main([]), 0)
            self.assertIs(fixture.value, True)
            self.assertEqual(fixture.writes, [False, True])
        fixture2 = DefaultsFixture(True)
        with self.context(fixture2, lambda _: 0, environment=env):
            with profile.hosted_normal_motion(profile.FILM_CHECK) as active:
                self.assertTrue(active)
                self.assertIs(fixture2.value, False)
            self.assertIs(fixture2.value, True)
            self.assertEqual(fixture2.writes, [False, True])
        host = (Path(__file__).resolve().parents[3] / "qa/native-app-host/NativeAppTestHost.swift").read_text()
        self.assertIn(f'environment["{profile.DISPOSABLE_OPT_IN}"] == "1"', host)

    def test_original_boolean_marker_and_native_exit_are_preserved(self):
        for initial in (False, True):
            for native_code in (0, 9):
                fixture = DefaultsFixture(initial)
                def native(arguments):
                    self.assertFalse(fixture.value)
                    self.assertEqual(os.environ[profile.MARKER], "1")
                    self.assertEqual(arguments, ["--jobs", "4"])
                    return native_code
                with self.context(fixture, native, environment={profile.MARKER: "original"}):
                    self.assertEqual(profile.main(["--jobs", "4"]), native_code)
                    self.assertIs(fixture.value, initial)
                    self.assertEqual(os.environ[profile.MARKER], "original")
                    self.assertEqual(fixture.writes, [False, initial])

    def test_absent_nonboolean_and_failed_snapshot_are_not_modified(self):
        for value in (None, "unknown"):
            fixture = DefaultsFixture(value)
            with self.context(fixture, lambda _: 0) as (_, run, output):
                self.assertEqual(profile.main([]), 1)
                self.assertEqual(fixture.writes, [])
                run.assert_not_called()
                self.assertNotIn("PRIVATE_DIAGNOSTIC", output.getvalue())
        fixture = DefaultsFixture()
        with self.context(fixture, lambda _: 0) as (_, run, _):
            with patch.object(profile.subprocess, "run", side_effect=profile.subprocess.TimeoutExpired("defaults", 5)):
                self.assertEqual(profile.main([]), 1)
            self.assertEqual(fixture.writes, [])
            run.assert_not_called()

    def test_failed_or_ignored_setup_restores_before_returning_failure(self):
        for fault in ("failed-setup", "ignored-setup"):
            fixture = DefaultsFixture(True, fault)
            with self.context(fixture, lambda _: 0) as (_, run, _):
                self.assertEqual(profile.main([]), 1)
                self.assertTrue(fixture.value)
                self.assertEqual(fixture.writes, [False, True])
                self.assertNotIn(profile.MARKER, os.environ)
                run.assert_not_called()

    def test_native_exception_and_interruption_still_restore(self):
        for error, code in [(RuntimeError("synthetic"), 1), (KeyboardInterrupt(), 130), (SystemExit(0), 1)]:
            fixture = DefaultsFixture()
            with self.context(fixture, error):
                self.assertEqual(profile.main([]), code)
                self.assertTrue(fixture.value)
                self.assertNotIn(profile.MARKER, os.environ)

    def test_failed_restore_never_turns_native_success_into_job_success(self):
        for fault in ("failed-restore", "ignored-restore"):
            for native_code in (0, 9):
                fixture = DefaultsFixture(True, fault)
                with self.context(fixture, lambda _: native_code) as (_, _, output):
                    self.assertEqual(profile.main([]), native_code or 1)
                    self.assertIn("restored=false", output.getvalue())

    def test_harness_injects_reduced_motion_without_touching_defaults(self):
        cases = [
            ("Linux", {}),
            ("Darwin", {"GITHUB_ACTIONS": "false"}),
            ("Darwin", {"RUNNER_ENVIRONMENT": "self-hosted"}),
            ("Darwin", {"GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted"}),
        ]
        for system, environment in cases:
            with self.subTest(system=system, environment=environment):
                fixture = DefaultsFixture(True)
                observed = {}

                def native(arguments, observed=observed):
                    observed["arguments"] = list(arguments)
                    observed["reduced"] = os.environ.get("ZEUS_HARNESS_REDUCE_MOTION")
                    observed["marker"] = os.environ.get(profile.MARKER)
                    return 7

                with self.context(fixture, native, system=system, environment=environment) as (command, run, output):
                    self.assertEqual(profile.main(["--harness", "--jobs", "2"]), 7)
                    command.assert_not_called()
                    run.assert_called_once()
                    self.assertEqual(fixture.writes, [])
                    self.assertEqual(observed["arguments"], ["--jobs", "2"])
                    self.assertEqual(observed["reduced"], "1")
                    self.assertIsNone(observed["marker"])
                    self.assertNotIn("ZEUS_HARNESS_REDUCE_MOTION", os.environ)
                    text = output.getvalue()
                    self.assertNotIn(profile.DOMAIN, text)
                    self.assertNotIn("/usr/bin/defaults", text)
                    self.assertNotIn("defaults_untouched", text)

    def test_hosted_ci_path_does_not_use_the_harness_override(self):
        fixture = DefaultsFixture(True)

        def native(arguments):
            self.assertNotIn("ZEUS_HARNESS_REDUCE_MOTION", os.environ)
            self.assertEqual(os.environ[profile.MARKER], "1")
            self.assertIs(fixture.value, False)
            self.assertEqual(arguments, ["--jobs", "4"])
            return 0

        with self.context(fixture, native) as (command, _, output):
            self.assertEqual(profile.main(["--jobs", "4"]), 0)
            self.assertIs(fixture.value, True)
            self.assertEqual(fixture.writes, [False, True])
            for call in command.call_args_list:
                argv = call.args[0]
                self.assertEqual(argv[0], "/usr/bin/defaults")
                self.assertEqual(argv[2:4], [profile.DOMAIN, profile.KEY])
            text = output.getvalue()
            self.assertIn("original_reduce_motion=true", text)
            self.assertIn("restored=true", text)
            self.assertNotIn("ZEUS_HARNESS_REDUCE_MOTION", text)

    def test_host_applies_harness_reduced_motion_before_loading_tests(self):
        repo = Path(__file__).resolve().parents[3]
        host = (repo / "qa/native-app-host/NativeAppTestHost.swift").read_text()
        key = 'environment["ZEUS_HARNESS_REDUCE_MOTION"] == "1"'
        load = host.index("dlopen(args[2]")
        self.assertLess(host.index(key), load)
        marker = host.index(f'environment["{profile.MARKER}"] == "1"')
        workspace = host.index("!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion")
        self.assertLess(host.index(key), marker)
        self.assertLess(marker, workspace)
        self.assertLess(workspace, load)
        harness_body = host[host.index(key):marker]
        self.assertNotIn("NSWorkspace", harness_body)
        self.assertNotIn("defaults", harness_body)
        self.assertNotIn("universalaccess", harness_body)
        self.assertIn("harness reduced-motion profile applied before loading tests", harness_body)
        motion = (repo / "Sources/Zeus/App/Preferences.swift").read_text()
        reduced = motion[motion.index("static var reduced"):motion.index("static let feedbackDuration")]
        self.assertIn("ZEUS_HARNESS_REDUCE_MOTION", reduced)
        self.assertIn("#if DEBUG", reduced)
        self.assertIn("NSWorkspace.shared.accessibilityDisplayShouldReduceMotion", reduced)
        film = (repo / "Sources/Zeus/Onboarding/OnboardingVisuals.swift").read_text()
        self.assertIn("motionReduction || Motion.reduced", film)
        self.assertIn("let systemReduction = Motion.reduced", film)

    def test_reduce_motion_reads_go_through_motion_only(self):
        repo = Path(__file__).resolve().parents[3]
        allowed = repo / "Sources/Zeus/App/Preferences.swift"
        offenders = []
        for path in (repo / "Sources/Zeus").rglob("*.swift"):
            if path.resolve() == allowed.resolve():
                continue
            for number, line in enumerate(path.read_text().splitlines(), 1):
                stripped = line.strip()
                if stripped.startswith("//"):
                    continue
                if "accessibilityReduceMotion" in line or "accessibilityDisplayShouldReduceMotion" in line:
                    offenders.append(f"{path.relative_to(repo)}:{number}")
        self.assertEqual(offenders, [])

    def test_bundle_refuses_release_without_release_config(self):
        script = (Path(__file__).resolve().parents[3] / "scripts/bundle.sh").read_text()
        before_build = script.split("swift build", 1)[0]
        self.assertIn("Release builds must use CONFIG=release", before_build)
        self.assertIn('[ "$CONFIG" != release ]', before_build)

    def test_harness_does_not_claim_an_unchecked_defaults_result(self):
        fixture = DefaultsFixture(True)
        with self.context(fixture, lambda _: 0, system="Linux", environment={}) as (command, _, output):
            self.assertEqual(profile.main(["--harness"]), 0)
            text = output.getvalue()
            writes = [call.args[0] for call in command.call_args_list if "write" in call.args[0]]
            self.assertEqual(writes, [])
            if "defaults_untouched=true" in text:
                reads = [call.args[0] for call in command.call_args_list if call.args[0][1] in {"read", "read-type"}]
                self.assertGreaterEqual(len(reads), 2)
                self.assertNotIn("write", " ".join(" ".join(argv) for argv in (call.args[0] for call in command.call_args_list)))
            else:
                self.assertNotIn("defaults_untouched", text)

    def test_harness_override_requires_the_test_host_marker(self):
        repo = Path(__file__).resolve().parents[3]
        motion = (repo / "Sources/Zeus/App/Preferences.swift").read_text()
        reduced = motion[motion.index("static var reduced"):motion.index("static let feedbackDuration")]
        self.assertIn("ZEUS_MOTION_HARNESS_ACTIVE", reduced)
        self.assertIn("ZEUS_HARNESS_REDUCE_MOTION is ignored outside the test host", reduced)
        host = (repo / "qa/native-app-host/NativeAppTestHost.swift").read_text()
        self.assertLess(host.index('setenv("ZEUS_MOTION_HARNESS_ACTIVE", "1", 1)'), host.index("dlopen(args[2]"))

    def test_fresh_host_requires_real_normal_motion_before_loading_tests(self):
        repo = Path(__file__).resolve().parents[3]
        host = (repo / "qa/native-app-host/NativeAppTestHost.swift").read_text()
        self.assertIn(f'environment["{profile.MARKER}"] == "1"', host)
        self.assertIn('environment["RUNNER_ENVIRONMENT"] == "github-hosted"', host)
        self.assertIn("!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion", host)
        self.assertLess(host.index("!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion"), host.index("dlopen(args[2]"))
        workflow = (repo / ".github/workflows/build.yml").read_text()
        self.assertIn("python3 qa/closed-loop/ci_motion_profile.py --output", workflow)

    def test_feature_map_film_suite_uses_hosted_normal_motion_and_restores_it(self):
        import run as runner
        repo = Path(__file__).resolve().parents[3]
        feature_map = json.loads((repo / "qa/feature-map.json").read_text())
        film = next(row for row in feature_map["checks"] if row["id"] == profile.FILM_CHECK)
        self.assertEqual(film["suite"], "OnboardingFilmLifecycleTests")
        self.assertIn("hosted_normal_motion(definition[\"id\"])", (repo / "qa/closed-loop/run.py").read_text())
        non_mac = DefaultsFixture(True)
        with self.context(non_mac, lambda _: 0, system="Linux") as (command, _, _), \
             patch.object(runner.platform, "system", return_value="Linux"):
            blocked = runner.run_native_check(self.film_definition(), SimpleNamespace(mode="full", jobs=1, timeout=5),
                                               Path("/unused"), {"status": "passed"}, {"status": "passed"}, [self.film_definition()])
            command.assert_not_called()
        self.assertEqual((blocked["status"], blocked["command"], non_mac.writes), ("blocked", [], []))

        refused = [
            ("Linux", {}),
            ("Darwin", {"GITHUB_ACTIONS": "false"}),
            ("Darwin", {"RUNNER_ENVIRONMENT": "self-hosted"}),
        ]
        for system, environment in refused:
            fixture = DefaultsFixture(True)
            with self.context(fixture, lambda _: 0, system=system, environment=environment) as (command, _, _):
                with profile.hosted_normal_motion(profile.FILM_CHECK) as active:
                    self.assertFalse(active)
                command.assert_not_called()
                self.assertIs(fixture.value, True)
                self.assertEqual(fixture.writes, [])

        holding = DefaultsFixture(True)
        with self.context(holding, lambda _: 0, environment={profile.MARKER: "1"}) as (command, _, _):
            with profile.hosted_normal_motion(profile.FILM_CHECK) as active:
                self.assertFalse(active)
                self.assertEqual(os.environ.get(profile.MARKER), "1")
            command.assert_not_called()
            self.assertEqual(holding.writes, [])
            self.assertIs(holding.value, True)
            self.assertEqual(os.environ.get(profile.MARKER), "1")

        passed = self.run_hosted_film(DefaultsFixture(True))
        self.assertEqual(passed["status"], "passed")
        self.assertEqual(passed["during"], [{"marker": "1", "reduced": False}])
        self.assertEqual(passed["after_marker"], None)
        self.assertIs(passed["fixture"].value, True)
        self.assertEqual(passed["fixture"].writes, [False, True])
        self.assertEqual(passed["later_during"], [{"marker": None, "reduced": True}])
        self.assertEqual(passed["fixture"].writes, [False, True])
        self.assertNotIn("defaults", " ".join(passed["command"]))
        self.assertIn("original_reduce_motion=true", passed["output"])
        self.assertIn("restored=true", passed["output"])
        self.assertIn("native-OnboardingFilmLifecycleTests: passed", passed["output"])

        missing = self.run_hosted_film(DefaultsFixture(None), execute=False)
        self.assertEqual(missing["status"], "failed")
        self.assertIn("existing boolean preference could not be read", missing["reason"])
        self.assertEqual(missing["during"], [])
        self.assertEqual(missing["fixture"].writes, [])
        self.assertIsNone(missing["after_marker"])

        unrestored = self.run_hosted_film(DefaultsFixture(True, "ignored-restore"))
        self.assertEqual(unrestored["status"], "failed")
        self.assertIn("CI motion profile restoration failed", unrestored["reason"])
        self.assertEqual(unrestored["during"], [{"marker": "1", "reduced": False}])
        self.assertEqual(unrestored["fixture"].writes, [False, True])
        self.assertIs(unrestored["fixture"].value, False)
        self.assertIsNone(unrestored["after_marker"])
        self.assertIn("restored=false", unrestored["output"])
        self.assertNotIn("native-OnboardingFilmLifecycleTests: passed", unrestored["output"])

    def film_definition(self, ident=None):
        return {"id": ident or profile.FILM_CHECK, "kind": "native-fixture", "tier": "native-integration",
                "scope": "Synthetic film profile fixture.", "suite": "OnboardingFilmLifecycleTests",
                "file": "Tests/ZeusAppTests/OnboardingFilmLifecycleTests.swift"}

    def run_hosted_film(self, fixture, execute=True):
        import run as runner
        observed = []

        def run_command(selection, jobs, output, ident, repo):
            return ["swift", "test", ident]

        def fake_execute(command, log, timeout, environment=None):
            observed.append({"marker": os.environ.get(profile.MARKER), "reduced": fixture.value})
            log.write_text("✔ Test actualPlayerPausesForMiniaturizationHiddenAppAndOrderedOutWindow() passed after 0.1 seconds.\n"
                           "✔ Test run with 1 test in 1 suite passed after 0.1 seconds.\n")
            return 0, 0.1

        metrics = {"tests": 1, "suites": 1, "parameter_cases": 0,
                   "passed_cases": [{"file": self.film_definition()["file"], "function": "actualPlayerPausesForMiniaturizationHiddenAppAndOrderedOutWindow"}]}
        with tempfile.TemporaryDirectory() as directory, self.context(fixture, lambda _: 0) as (_, _, output), \
             patch.object(runner.platform, "system", return_value="Darwin"), \
             patch.object(runner, "snapshot", return_value={"sha256": "a" * 64}), \
             patch.object(runner, "validate_native_build"), \
             patch.object(runner.native, "validate_discovery_receipt", return_value={}), \
             patch.object(runner.native, "run_command", side_effect=run_command), \
             patch.object(runner.native, "execution", return_value=metrics), \
             patch.object(runner.native.native_app_host, "selected", return_value=False), \
             patch.object(runner, "execute", side_effect=fake_execute):
            film = self.film_definition()
            args = SimpleNamespace(mode="development", jobs=1, timeout=5, native_timeout=30)
            skipped = runner.run_native_check(film, args, Path(directory), {"status": "passed"}, {"status": "passed"}, [film])
            self.assertEqual(skipped["status"], "not-run")
            self.assertEqual(fixture.writes, [])
            args.mode = "full"
            if not execute:
                row = runner.run_native_check(film, args, Path(directory), {"status": "passed"}, {"status": "passed"}, [film])
                return {"status": row["status"], "reason": row.get("reason", ""), "during": observed,
                        "fixture": fixture, "after_marker": os.environ.get(profile.MARKER), "command": row["command"],
                        "output": output.getvalue()}
            row = runner.run_native_check(film, args, Path(directory), {"status": "passed"}, {"status": "passed"}, [film])
            during = list(observed)
            other = self.film_definition("native-AudioSamplesConversionTests")
            later = runner.run_native_check(other, args, Path(directory), {"status": "passed"}, {"status": "passed"}, [other])
            self.assertEqual(later["status"], "passed", later.get("reason"))
            return {"status": row["status"], "reason": row.get("reason", ""), "during": during,
                    "later_during": observed[len(during):], "fixture": fixture,
                    "after_marker": os.environ.get(profile.MARKER), "command": row["command"], "output": output.getvalue()}

    def test_style_make_body_tracks_motion_through_one_modifier(self):
        repo = Path(__file__).resolve().parents[3]
        sample = "struct ExampleStyle: ButtonStyle {\n    func makeBody(configuration: Configuration) -> some View {\n        let copied = Motion.reduced\n        return configuration.label.opacity(copied ? 0 : 1)\n    }\n}\n"
        self.assertEqual(style_make_body_offenders(sample), ["ExampleStyle"])
        clean = sample.replace("Motion.reduced", "forced")
        self.assertEqual(style_make_body_offenders(clean), [])
        motion = (repo / "Sources/Zeus/App/Preferences.swift").read_text()
        self.assertEqual(motion.count("struct MotionEffect: ViewModifier"), 1)
        effect = motion[motion.index("struct MotionEffect: ViewModifier"):]
        effect = effect[:effect.index("\nstruct ") if "\nstruct " in effect else len(effect)]
        self.assertIn("func body", effect)
        self.assertIn("Motion.reduced", effect)
        self.assertIn("scaleEffect", effect)
        self.assertIn(".animation(", effect)
        bodies = {}
        offenders = []
        for path in (repo / "Sources/Zeus").rglob("*.swift"):
            for name, body in style_make_bodies(path.read_text()):
                self.assertNotIn(name, bodies)
                bodies[name] = (path.relative_to(repo).as_posix(), body)
                hits = [token for token in ("Motion.reduced", "Glass.quick", "Glass.spring", "TopBarStyle.pageSpring") if token in body]
                if hits:
                    offenders.append(f"{name}: {hits}")
        self.assertEqual(offenders, [])
        for name in ("GlassButtonStyle", "GlassToggleStyle", "PressableStyle", "OBToggleStyle", "GlassHoverRowStyle"):
            self.assertIn("MotionEffect", bodies[name][1])
        backdrop = (repo / "Sources/Zeus/TopBar/HomeBackdrops.swift").read_text()
        self.assertNotIn("= Motion.reduced", backdrop)
        self.assertIn("reduceMotion ?? Motion.reduced", backdrop)


_STYLE_DECL = re.compile(
    r"^(?:(?:public|private|fileprivate|internal|open|final)\s+)*struct\s+(\w+)[^{]*\b(?:ButtonStyle|ToggleStyle|LabelStyle)\b"
)
_MAKE_BODY = re.compile(r"^    func makeBody\b")
_NEXT_MEMBER = re.compile(r"^    (?:func |private |fileprivate |public |var |@|init\b|static )")
_BANNED_IN_MAKE_BODY = ("Motion.reduced", "Glass.quick", "Glass.spring", "TopBarStyle.pageSpring")


def style_make_bodies(text):
    lines = text.splitlines()
    bodies = []
    struct_name = None
    is_style = False
    index = 0
    while index < len(lines):
        line = lines[index]
        if line.strip().startswith("//"):
            index += 1
            continue
        match = _STYLE_DECL.match(line)
        if match:
            struct_name = match.group(1)
            is_style = True
        elif re.match(r"^(?:(?:public|private|fileprivate|internal|open|final)\s+)*(?:struct|class|enum|extension|actor)\s+", line):
            is_style = False
            struct_name = None
        if is_style and _MAKE_BODY.match(line):
            body = [line]
            index += 1
            while index < len(lines) and lines[index] != "}" and not _NEXT_MEMBER.match(lines[index]):
                body.append(lines[index])
                index += 1
            bodies.append((struct_name, "\n".join(body)))
            continue
        index += 1
    return bodies


def style_make_body_offenders(text):
    return [name for name, body in style_make_bodies(text) if any(token in body for token in _BANNED_IN_MAKE_BODY)]


if __name__ == "__main__":
    unittest.main()
