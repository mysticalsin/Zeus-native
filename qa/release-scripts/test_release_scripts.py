"""Exercise release/install failure paths with fake macOS tools and throwaway bundles.

No real signing, notarization, installation, capture, or user defaults are touched.
Run: python3 qa/release-scripts/test_release_scripts.py
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[2]
MOCK = r'''
import json, os, pathlib, shutil, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
with open(os.environ["ZEUS_TEST_LOG"], "a") as log:
    log.write(json.dumps([name] + args) + "\n")
if name == "codesign" and "--display" in args:
    state = os.environ.get("SIGNATURE_STATE", "valid")
    print("Authority=" + ("Developer ID Application: Test" if state != "adhoc" else "Zeus Local Dev"))
    print("TeamIdentifier=TEST123456")
    print("CodeDirectory v=20500 size=1 flags=" + ("0x10000(runtime)" if state != "no-runtime" else "0x0(none)"))
    if state != "no-timestamp": print("Timestamp=Nov 9, 2026")
elif name == "ditto":
    if os.environ.get("FAIL_BACKUP") == "1" and "Rollbacks" in args[-1]: sys.exit(1)
    if "-c" in args: pathlib.Path(args[-1]).write_text("zip")
    else: shutil.copytree(args[-2], args[-1], dirs_exist_ok=True, copy_function=shutil.copy2)
elif name == "hdiutil":
    if os.environ.get("FAIL_IMAGE") == "1": sys.exit(1)
    pathlib.Path(args[-1]).write_text("new-dmg")
elif name == "xcrun" and args[:2] == ["notarytool", "submit"]:
    print(json.dumps({"status": os.environ.get("NOTARY_STATUS", "Accepted")}))
elif name == "plutil":
    print(json.loads(pathlib.Path(args[-1]).read_text())["status"])
elif name == "pgrep": sys.exit(0 if os.environ.get("APP_RUNNING") == "1" else 1)
elif name == "mv":
    if os.environ.get("FAIL_INSTALL") == "1" and ".zeus-install." in args[-2] and args[-2].endswith("/Zeus.app"):
        sys.exit(1)
    os.execv("/bin/mv", ["mv"] + args)
elif name == "rm":
    # test.sh also removes preference stubs; never touch the real user's home in this harness.
    root = pathlib.Path(os.environ["ZEUS_TEST_ROOT"]).resolve()
    if all(pathlib.Path(a).resolve().is_relative_to(root) for a in args if not a.startswith("-")):
        os.execv("/bin/rm", ["rm"] + args)
elif name == "defaults":
    if args == ["domains"]:
        print("app.zeus.mac, zeus.tests.example.12345678-ABCD-1234-ABCD-123456789ABC, zeus.tests.onboarding.Skip")
elif name == "xcode-select": print("/missing-test-toolchain")
elif name == "swift" and "--show-bin-path" in args: print(os.environ["ZEUS_TEST_BIN"])
'''


class ReleaseScripts(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="zeus-release-tests-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "scripts").mkdir()
        (self.root / "build").mkdir()
        (self.root / "Resources").mkdir()
        for name in ("bundle.sh", "package.sh", "verify-release-signature.sh", "install.sh", "test.sh"):
            shutil.copy2(REPO / "scripts" / name, self.root / "scripts" / name)
        self.log = self.root / "commands.jsonl"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for command in ("codesign", "ditto", "hdiutil", "xcrun", "spctl", "plutil", "pgrep", "mv", "rm", "defaults", "xcode-select", "swift", "npm", "plistbuddy"):
            path = self.bin / command
            path.write_text(f"#!{sys.executable}\n" + MOCK)
            path.chmod(0o755)
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}", ZEUS_TEST_LOG=str(self.log), ZEUS_TEST_ROOT=str(self.root))
        self.env.pop("RELEASE", None)
        self.env.pop("SIGN_IDENTITY", None)
        self.env.pop("NOTARY_PROFILE", None)
        (self.root / "Resources/AppIcon.icns").write_text("icon")

    def run_script(self, name, *args, **env):
        return subprocess.run(["bash", str(self.root / "scripts" / name), *map(str, args)], cwd=self.root,
                              env=dict(self.env, **env), text=True, capture_output=True)

    def commands(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def app(self, path, text):
        binary = path / "Contents/MacOS/Zeus"
        binary.parent.mkdir(parents=True)
        binary.write_text(text)
        binary.chmod(0o755)
        return path

    def package_fixture(self):
        self.app(self.root / "build/Zeus.app", "new-app")
        (self.root / "build/ZEUS.dmg").write_text("previous-good-dmg")
        (self.root / "scripts/bundle.sh").write_text("#!/usr/bin/env bash\nexit 0\n")

    def install_fixture(self):
        source = self.app(self.root / "build/Zeus.app", "new-app")
        target = self.app(self.root / "Applications/Zeus.app", "previous-app")
        self.env["ZEUS_ROLLBACK_DIR"] = str(self.root / "Rollbacks")
        return source, target

    def bundle_fixture(self):
        # Only substitute the macOS-only absolute PlistBuddy path; all shell control flow is original.
        # The temp tree has no Rust crate. The product script always builds it; this stub
        # only records that bundle.sh invoked that step before the Swift compile.
        visual = self.root / "scripts/build-visual-lib.sh"
        visual.write_text("#!/usr/bin/env bash\nprintf '%s\\n' '[\"build-visual-lib\"]' >> \"$ZEUS_TEST_LOG\"\n")
        visual.chmod(0o755)
        bundle = self.root / "scripts/bundle.sh"
        bundle.write_text(bundle.read_text().replace("/usr/libexec/PlistBuddy", "plistbuddy"))
        for name in ("Info.plist", "Logo.png", "Logo.pdf", "MenuBarTemplate.png", "MenuBarTemplate@2x.png", "NOTICES.txt", "Zeus.entitlements"):
            (self.root / "Resources" / name).write_text("fixture")
        (self.root / "LICENSES").mkdir()
        (self.root / "LICENSES" / "jarvis2.0-LICENSE").write_text("fixture")
        for name in ("dist", "icons", "node_modules"):
            (self.root / "extension" / name).mkdir(parents=True)
        for name in ("manifest.json", "popup.html"):
            (self.root / "extension" / name).write_text("fixture")
        output = self.root / "swift-output"
        output.mkdir()
        for name in ("Zeus", "zeus-hook", "zeus-bridge", "zeus-cli"):
            (output / name).write_text("executable")
        self.env["ZEUS_TEST_BIN"] = str(output)

    def test_bundle_builds_the_visual_staticlib_before_linking(self):
        bundle = (REPO / "scripts/bundle.sh").read_text()
        before_swift = bundle.split("swift build", 1)[0]
        self.assertIn("bash scripts/build-visual-lib.sh", before_swift)
        visual = (REPO / "scripts/build-visual-lib.sh").read_text()
        self.assertIn("cargo build --release --manifest-path crates/zeus-visual/Cargo.toml", visual)
        self.assertIn("cp crates/zeus-visual/target/release/libzeus_visual.a Sources/CZeusVisual/lib/", visual)
        self.assertIn("sh tools/hide-visual-personality.sh Sources/CZeusVisual/lib/libzeus_visual.a", visual)
        self.assertIn("Sources/CZeusVisual/lib/", (REPO / ".gitignore").read_text())
        self.bundle_fixture()
        result = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(result.returncode, 0, result.stderr)
        commands = self.commands()
        visual_at = next(i for i, command in enumerate(commands) if command == ["build-visual-lib"])
        swift_at = next(i for i, command in enumerate(commands) if command[0] == "swift")
        self.assertLess(visual_at, swift_at)

    def test_developer_id_bundle_uses_secure_timestamps(self):
        self.bundle_fixture()
        result = self.run_script("bundle.sh", RELEASE="1", SIGN_IDENTITY="Developer ID Application: Test")
        self.assertEqual(result.returncode, 0, result.stderr)
        signatures = [c for c in self.commands() if c[:2] == ["codesign", "--force"]]
        self.assertEqual(len(signatures), 4)
        self.assertTrue(all("--timestamp" in c and "--timestamp=none" not in c for c in signatures))

    def test_ad_hoc_bundle_remains_available_for_local_validation(self):
        self.bundle_fixture()
        result = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(result.returncode, 0, result.stderr)
        signatures = [c for c in self.commands() if c[:2] == ["codesign", "--force"]]
        self.assertEqual(len(signatures), 4)
        self.assertTrue(all("--timestamp=none" in c for c in signatures))

    def test_bundle_strips_symbols_from_app_and_helpers_before_signing(self):
        # Lean install: unstripped binaries were 62 MB of the 194 MB app (language data is not in the bundle at all).
        self.bundle_fixture()
        result = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(result.returncode, 0, result.stderr)
        commands = self.commands()
        stripped = [c[-1] for c in commands if c[:3] == ["xcrun", "strip", "-S"] and "-x" in c]
        self.assertEqual(sorted(Path(p).name for p in stripped), ["Zeus", "zeus", "zeus-bridge", "zeus-hook"])
        first_sign = next(i for i, c in enumerate(commands) if c[:2] == ["codesign", "--force"])
        last_strip = max(i for i, c in enumerate(commands) if c[:3] == ["xcrun", "strip", "-S"])
        self.assertLess(last_strip, first_sign)

    def test_symbols_can_be_kept_for_a_profiling_build(self):
        self.bundle_fixture()
        result = self.run_script("bundle.sh", SIGN_IDENTITY="-", ZEUS_KEEP_SYMBOLS="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([c for c in self.commands() if c[:2] == ["xcrun", "strip"]], [])

    def test_bundle_ships_product_resources_but_never_test_resource_bundles(self):
        # A local QA launch of the CI preview found Zeus_ZeusCoreTests.bundle (test fixtures) inside the app.
        self.bundle_fixture()
        output = Path(self.env["ZEUS_TEST_BIN"])
        for name in ("Zeus_Zeus.bundle", "Zeus_ZeusCoreTests.bundle", "Zeus_ZeusAppTests.bundle"):
            (output / name).mkdir()
            (output / name / "resource.txt").write_text("fixture")
        result = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(result.returncode, 0, result.stderr)
        resources = self.root / "build/Zeus.app/Contents/Resources"
        self.assertTrue((resources / "Zeus_Zeus.bundle/resource.txt").is_file())
        self.assertEqual(sorted(p.name for p in resources.glob("*Tests.bundle")), [])

    def test_release_requires_identity_and_profile_before_build(self):
        self.package_fixture()
        result = self.run_script("package.sh", RELEASE="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.root / "build/ZEUS.dmg").read_text(), "previous-good-dmg")
        self.assertEqual(self.commands(), [])

    def test_failed_image_keeps_previous_dmg(self):
        self.package_fixture()
        result = self.run_script("package.sh", FAIL_IMAGE="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.root / "build/ZEUS.dmg").read_text(), "previous-good-dmg")
        self.assertEqual(list((self.root / "build").glob(".zeus-package.*")), [])

    def test_rejected_notarization_never_staples_or_publishes(self):
        self.package_fixture()
        result = self.run_script("package.sh", RELEASE="1", SIGN_IDENTITY="Developer ID Application: Test",
                                 NOTARY_PROFILE="test", NOTARY_STATUS="Invalid")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.root / "build/ZEUS.dmg").read_text(), "previous-good-dmg")
        self.assertFalse(any(c[:2] == ["xcrun", "stapler"] for c in self.commands()))

    def test_release_assesses_app_and_dmg_before_publication(self):
        self.package_fixture()
        result = self.run_script("package.sh", RELEASE="1", SIGN_IDENTITY="Developer ID Application: Test", NOTARY_PROFILE="test")
        self.assertEqual(result.returncode, 0, result.stderr)
        commands = self.commands()
        assessments = [i for i, c in enumerate(commands) if c[0] == "spctl"]
        publication = next(i for i, c in enumerate(commands) if c[0] == "mv" and c[-1] == "build/ZEUS.dmg")
        self.assertEqual(len(assessments), 2)
        self.assertTrue(all(i < publication for i in assessments))
        self.assertEqual((self.root / "build/ZEUS.dmg").read_text(), "new-dmg")
        self.assertTrue((self.root / "build/ZEUS.dmg.sha256").exists())

    def test_preview_is_explicitly_not_a_release(self):
        self.package_fixture()
        result = self.run_script("package.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("not been notarized", result.stdout)
        self.assertFalse(any(c[0] == "spctl" for c in self.commands()))

    def test_signature_checks_fail_closed(self):
        app = self.app(self.root / "build/Zeus.app", "new-app")
        for state in ("adhoc", "no-runtime", "no-timestamp"):
            with self.subTest(state=state):
                self.assertNotEqual(self.run_script("verify-release-signature.sh", app, SIGNATURE_STATE=state).returncode, 0)
        self.assertEqual(self.run_script("verify-release-signature.sh", app).returncode, 0)

    def test_installer_keeps_verified_rollback(self):
        source, target = self.install_fixture()
        result = self.run_script("install.sh", source, target)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((target / "Contents/MacOS/Zeus").read_text(), "new-app")
        backups = list((self.root / "Rollbacks").glob("*/Zeus.app/Contents/MacOS/Zeus"))
        self.assertEqual([p.read_text() for p in backups], ["previous-app"])

    def test_failed_install_restores_previous_copy(self):
        source, target = self.install_fixture()
        result = self.run_script("install.sh", source, target, FAIL_INSTALL="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((target / "Contents/MacOS/Zeus").read_text(), "previous-app")
        self.assertEqual(len(list((self.root / "Rollbacks").glob("*/Zeus.app"))), 1)

    def test_failed_backup_does_not_replace_installed_copy(self):
        source, target = self.install_fixture()
        result = self.run_script("install.sh", source, target, FAIL_BACKUP="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((target / "Contents/MacOS/Zeus").read_text(), "previous-app")

    def test_running_app_is_not_replaced(self):
        source, target = self.install_fixture()
        result = self.run_script("install.sh", source, target, APP_RUNNING="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((target / "Contents/MacOS/Zeus").read_text(), "previous-app")
        self.assertFalse((self.root / "Rollbacks").exists())

    def test_test_defaults_cleanup_reaches_matching_domains_only(self):
        result = self.run_script("test.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        deletes = [c[2] for c in self.commands() if c[:2] == ["defaults", "delete"]]
        self.assertEqual(deletes, ["zeus.tests.example.12345678-ABCD-1234-ABCD-123456789ABC", "zeus.tests.onboarding.Skip"])

    def test_homebrew_visual_lib_uses_llvm_formula_without_rustup(self):
        # Toto: Homebrew cargo/rustc is present, llvm-objcopy is keg-only, rustup is absent.
        visual = (REPO / "scripts/build-visual-lib.sh").read_text()
        finder = (REPO / "tools/find-llvm-objcopy.sh").read_text()
        hide = (REPO / "tools/hide-visual-personality.sh").read_text()
        readme = (REPO / "README.md").read_text()
        runbook = (REPO / "qa/feature-proof/MAC-RUNBOOK.md").read_text()
        self.assertIn("sh tools/find-llvm-objcopy.sh", visual)
        lines = visual.splitlines()
        component_at = next(i for i, line in enumerate(lines) if line.strip().startswith("rustup component add llvm-tools"))
        guard_at = max(i for i, line in enumerate(lines[:component_at]) if "command -v rustup" in line)
        finder_at = min(i for i, line in enumerate(lines) if "sh tools/find-llvm-objcopy.sh" in line)
        self.assertLess(finder_at, guard_at)
        self.assertLess(guard_at, component_at)
        hide_commands = [line for line in hide.splitlines() if line.strip() and not line.lstrip().startswith("#")]
        self.assertFalse(any("rustup" in line for line in hide_commands))
        code = "\n".join(line for line in finder.splitlines() if not line.lstrip().startswith("#"))
        order = [
            code.index("brew --prefix llvm"),
            code.index("rustc --print sysroot"),
            code.index("command -v llvm-objcopy"),
            code.index("xcrun --find llvm-objcopy"),
        ]
        self.assertEqual(order, sorted(order))
        homebrew_code = code[:code.index("rustc --print sysroot")]
        self.assertIn("/opt/homebrew/opt/llvm", homebrew_code)
        self.assertIn("/usr/local/opt/llvm", homebrew_code)
        self.assertIn("/opt/homebrew/opt/llvm", finder)
        self.assertIn("/usr/local/opt/llvm", finder)
        self.assertIn("brew install llvm", finder)
        for document in (readme, runbook, finder):
            self.assertIn("brew install llvm", document)
            self.assertIn("/opt/homebrew/opt/llvm/bin/llvm-objcopy", document)
            self.assertIn("/usr/local/opt/llvm/bin/llvm-objcopy", document)

        brew_tool = self._llvm_choice("brew")
        sysroot_tool = self._llvm_choice("sysroot")
        sysroot = sysroot_tool.parents[4]
        self.assertEqual(sysroot / "lib/rustlib/aarch64-apple-darwin/bin/llvm-objcopy", sysroot_tool)
        xcrun_tool = self._llvm_choice("xcrun")
        found = self._find_llvm({
            "ZEUS_LLVM_PREFIXES": str(brew_tool.parent.parent),
            "FAKE_HOST": "aarch64-apple-darwin",
            "FAKE_SYSROOT": str(sysroot),
            "XCRUN_LLVM_OBJCOPY": str(xcrun_tool),
        }, extra=self._llvm_fakes(sysroot_tool, path_tool=True, xcrun_tool=xcrun_tool))
        self.assertEqual(found.returncode, 0, found.stderr)
        self.assertEqual(found.stdout.strip(), str(brew_tool))
        self.assertFalse(found.rustup_called)

        sysroot_only = self._find_llvm({
            "ZEUS_LLVM_PREFIXES": str(self._empty_prefix()),
            "FAKE_HOST": "aarch64-apple-darwin",
            "FAKE_SYSROOT": str(sysroot),
            "XCRUN_LLVM_OBJCOPY": str(xcrun_tool),
        }, extra=self._llvm_fakes(sysroot_tool, path_tool=True, xcrun_tool=xcrun_tool))
        self.assertEqual(sysroot_only.stdout.strip(), str(sysroot_tool))
        self.assertFalse(sysroot_only.rustup_called)

        path_only = self._find_llvm({
            "ZEUS_LLVM_PREFIXES": str(self._empty_prefix()),
        }, extra=self._llvm_fakes(None, path_tool=True, xcrun_tool=xcrun_tool))
        self.assertEqual(path_only.stdout.strip(), str(path_only.bin_dir / "llvm-objcopy"))

        xcrun_only = self._find_llvm({
            "ZEUS_LLVM_PREFIXES": str(self._empty_prefix()),
            "XCRUN_LLVM_OBJCOPY": str(xcrun_tool),
        }, extra=self._llvm_fakes(None, path_tool=False, xcrun_tool=xcrun_tool))
        self.assertEqual(xcrun_only.stdout.strip(), str(xcrun_tool))

        # A rustc that fails --print sysroot must not hide a later PATH hit.
        broken_rustc = self._find_llvm({
            "ZEUS_LLVM_PREFIXES": str(self._empty_prefix()),
        }, extra={
            "rustc": """
import sys
raise SystemExit(1)
""",
            "llvm-objcopy": "#!/bin/sh\nexit 0\n",
        })
        self.assertEqual(broken_rustc.returncode, 0, broken_rustc.stderr)
        self.assertEqual(broken_rustc.stdout.strip(), str(broken_rustc.bin_dir / "llvm-objcopy"))

        # brew --prefix is the production lookup. The fake formula wins before
        # the Apple Silicon and Intel opt paths, including when those exist.
        via_brew = self._find_llvm({
            "FAKE_LLVM_PREFIX": str(brew_tool.parent.parent),
            "BREW_LOG": "SET",
        }, extra=self._llvm_fakes(None, path_tool=True, xcrun_tool=None), brew=True)
        self.assertEqual(via_brew.stdout.strip(), str(brew_tool), via_brew.stderr)
        self.assertIn("--prefix llvm", via_brew.brew_log)
        self.assertFalse(via_brew.rustup_called)

        built = self._run_visual_lib(brew_tool, with_rustup=True)
        self.assertEqual(built.returncode, 0, built.stderr)
        self.assertIn(f"build-visual-lib: llvm-objcopy {brew_tool}", built.stdout)
        self.assertIn("renamed rust_eh_personality", built.stdout)
        self.assertIn(f"{brew_tool} --redefine-sym rust_eh_personality=zeus_visual_eh_personality", built.objcopy_log)
        self.assertFalse(built.rustup_called)
        copied = built.root / "Sources/CZeusVisual/lib/libzeus_visual.a"
        self.assertTrue(copied.is_file())
        copied_nm = subprocess.check_output(["nm", "-g", str(copied)], text=True)
        self.assertNotIn("rust_eh_personality", copied_nm)
        self.assertIn(" T zeus_visual_eh_personality", copied_nm)

        missing = self._run_visual_lib(None, with_rustup=False)
        self.assertEqual(missing.returncode, 1, missing.stderr)
        self.assertIn("brew install llvm", missing.stderr)
        self.assertIn("/opt/homebrew/opt/llvm/bin/llvm-objcopy", missing.stderr)
        self.assertNotIn("command not found", missing.stderr)
        self.assertNotIn("renamed rust_eh_personality", missing.stdout)
        self.assertTrue((missing.root / "Sources/CZeusVisual/lib/libzeus_visual.a").is_file())
        self.assertFalse(missing.rustup_called)

    def test_homebrew_llvm_prefix_supplies_nm_without_rustup(self):
        # REG-1020. Toto: llvm-objcopy already resolves from the Homebrew llvm
        # keg, rustup is absent, and Apple nm cannot read LLVM 22.1.6 objects.
        visual = (REPO / "scripts/build-visual-lib.sh").read_text()
        hide = (REPO / "tools/hide-visual-personality.sh").read_text()
        finder = (REPO / "tools/find-llvm-nm.sh").read_text()
        readme = (REPO / "README.md").read_text()
        runbook = (REPO / "qa/feature-proof/MAC-RUNBOOK.md").read_text()
        lines = visual.splitlines()
        component_at = next(i for i, line in enumerate(lines) if "rustup component add llvm-tools" in line)
        nm_at = max(i for i, line in enumerate(lines) if "find-llvm-nm.sh" in line)
        self.assertGreater(nm_at, component_at)
        hide_commands = [line for line in hide.splitlines() if line.strip() and not line.lstrip().startswith("#")]
        self.assertFalse(any("rustup" in line for line in hide_commands))
        self.assertIn("find-llvm-nm.sh", hide)
        self.assertFalse(any("nm -g" in line for line in hide_commands))
        code = "\n".join(line for line in finder.splitlines() if not line.lstrip().startswith("#"))
        order = [
            code.index('$(dirname "$resolved_objcopy")/llvm-nm'),
            code.index("brew --prefix llvm"),
            code.index("rustc --print sysroot"),
            code.index("command -v llvm-nm"),
            code.index("xcrun --find llvm-nm"),
            code.index("command -v nm"),
        ]
        self.assertEqual(order, sorted(order))
        homebrew_code = code[:code.index("rustc --print sysroot")]
        self.assertIn("/opt/homebrew/opt/llvm", homebrew_code)
        self.assertIn("/usr/local/opt/llvm", homebrew_code)
        self.assertNotIn("rustup", code)
        for document in (readme, runbook, finder):
            self.assertIn("/opt/homebrew/opt/llvm/bin/llvm-nm", document)
            self.assertIn("/usr/local/opt/llvm/bin/llvm-nm", document)

        brew_tool = self._llvm_choice("nm-keg")
        apple_only = self._run_visual_lib(brew_tool, with_rustup=False, path_nm="fail")
        self.assertNotEqual(apple_only.returncode, 0, apple_only.stdout)
        self.assertIn("Unknown attribute kind (105)", apple_only.stderr)
        self.assertIn("LLVM22.1.6", apple_only.stderr)
        self.assertIn("LLVM APPLE_1_2100.4.1.1_0", apple_only.stderr)
        self.assertIn(f"build-visual-lib: llvm-objcopy {brew_tool}", apple_only.stdout)
        self.assertIn(f"build-visual-lib: nm {apple_only.root / 'bin' / 'nm'}", apple_only.stdout)
        self.assertNotIn("renamed rust_eh_personality", apple_only.stdout)
        self.assertEqual(apple_only.objcopy_log, "")
        self.assertNotEqual(apple_only.apple_nm_log, "")
        self.assertEqual(apple_only.sibling_nm_log, "")
        self.assertEqual(apple_only.path_llvm_nm_log, "")
        self.assertFalse(apple_only.rustup_called)
        self.assertIn("rust_eh_personality", subprocess.check_output(
            ["nm", "-g", str(apple_only.root / "Sources/CZeusVisual/lib/libzeus_visual.a")], text=True))

        # The same Apple nm failure is skipped when llvm-nm sits beside llvm-objcopy.
        # A failing llvm-nm earlier on PATH must not win over that sibling.
        keg = self._llvm_choice("nm-sibling")
        built = self._run_visual_lib(
            keg, with_rustup=False, sibling_nm=True, path_nm="fail", path_llvm_nm="fail")
        sibling = keg.parent / "llvm-nm"
        self.assertEqual(built.returncode, 0, built.stderr)
        self.assertIn(f"build-visual-lib: llvm-objcopy {keg}", built.stdout)
        self.assertIn(f"build-visual-lib: nm {sibling}", built.stdout)
        self.assertIn("renamed rust_eh_personality", built.stdout)
        self.assertIn(f"{keg} --redefine-sym rust_eh_personality=zeus_visual_eh_personality", built.objcopy_log)
        self.assertGreaterEqual(built.sibling_nm_log.count("\n"), 2)
        self.assertIn("-g", built.sibling_nm_log)
        self.assertEqual(built.path_llvm_nm_log, "")
        self.assertEqual(built.apple_nm_log, "")
        self.assertFalse(built.rustup_called)
        copied = built.root / "Sources/CZeusVisual/lib/libzeus_visual.a"
        copied_nm = subprocess.check_output(["nm", "-g", str(copied)], text=True)
        self.assertNotIn("rust_eh_personality", copied_nm)
        self.assertIn(" T zeus_visual_eh_personality", copied_nm)

    def test_redefine_clears_public_personality_in_every_member(self):
        # REG-1021. Toto: llvm-objcopy --redefine-sym on the .a exited 0 and
        # left T rust_eh_personality in place. The fake objcopy does that for
        # archives and only renames symbols inside object files.
        duplicate = self._personality_archive("duplicate")
        thin = self._personality_archive("thin")
        bsd = self._personality_archive("bsd")
        for label, archive, members, external in (
            ("duplicate", duplicate, 4, None),
            ("thin", thin, 2, thin.parent / "a" / "def.o"),
            ("bsd", bsd, 3, None),
        ):
            with self.subTest(label=label):
                external_before = external.read_bytes() if external is not None else None
                result = self._hide_personality(archive)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("renamed rust_eh_personality", result.stdout)
                self.assertEqual(result.objcopy_log.count("--redefine-sym "), members)
                self.assertNotIn(".a ", result.objcopy_log)
                self.assertNotRegex(result.objcopy_log, r"\.a\n")
                text = subprocess.check_output(["nm", "-g", str(archive)], text=True)
                self.assertNotIn("rust_eh_personality", text)
                self.assertEqual(self._symbol_lines(text, "T", "zeus_visual_eh_personality"), 1)
                self.assertEqual(self._symbol_lines(text, "U", "zeus_visual_eh_personality"), 1)
                self.assertEqual(self._symbol_lines(text, "T", "rust_eh_personality"), 0)
                self.assertEqual(self._symbol_lines(text, "U", "rust_eh_personality"), 0)
                self.assertEqual(self._symbol_lines(text, "T", "other"), 1)
                if label == "duplicate":
                    self.assertEqual(self._symbol_lines(text, "T", "keeper"), 1)
                    self.assertEqual(self._symbol_lines(text, "T", "keeper_long"), 1)
                if label == "bsd":
                    self.assertEqual(self._symbol_lines(text, "T", "keeper"), 1)
                if external is not None:
                    self.assertEqual(external.read_bytes(), external_before)
                    self.assertIn("rust_eh_personality", subprocess.check_output(["nm", "-g", str(external)], text=True))

    def _symbol_lines(self, text, kind, name):
        suffix = f" {kind} {name}"
        return sum(1 for line in text.splitlines() if line.endswith(suffix))

    def _hide_personality(self, archive):
        tool = self._llvm_choice("redefine")
        tool.write_text(f"#!{sys.executable}\n" + self._OBJCOPY)
        tool.chmod(0o755)
        log = tool.parent / "objcopy.log"
        env = {
            "PATH": "/usr/bin:/bin",
            "HOME": str(tool.parent),
            "LANG": "C",
            "ZEUS_LLVM_OBJCOPY": str(tool),
            "ZEUS_LLVM_NM": "/usr/bin/nm",
            "LLVM_OBJCOPY_LOG": str(log),
        }
        result = subprocess.run(
            ["sh", str(REPO / "tools/hide-visual-personality.sh"), str(archive)],
            env=env, text=True, capture_output=True)
        result.objcopy_log = log.read_text() if log.exists() else ""
        return result

    def _personality_archive(self, kind):
        root = Path(tempfile.mkdtemp(prefix=f"zeus-personality-{kind}-"))
        self.addCleanup(lambda: shutil.rmtree(root, ignore_errors=True))
        sources = {
            "def": "void rust_eh_personality(void) {}\n",
            "keep": "void keeper(void) {}\n",
            "use": "void rust_eh_personality(void);\nvoid other(void) { rust_eh_personality(); }\n",
            "long": "void keeper_long(void) {}\n",
        }
        objects = {}
        for name, body in sources.items():
            src = root / f"{name}.c"
            obj = root / f"{name}.o"
            src.write_text(body)
            subprocess.check_call(["cc", "-c", "-o", str(obj), str(src)])
            objects[name] = obj
        if kind == "duplicate":
            one = root / "one"
            two = root / "two"
            one.mkdir()
            two.mkdir()
            shutil.copy(objects["keep"], one / "foo.o")
            shutil.copy(objects["def"], two / "foo.o")
            long = root / "this_is_a_very_long_object_name_for_the_archive_member.o"
            shutil.copy(objects["long"], long)
            archive = root / "libzeus_visual.a"
            subprocess.check_call(["ar", "rcs", str(archive), str(one / "foo.o"), str(two / "foo.o"), str(objects["use"]), str(long)])
            return archive
        if kind == "thin":
            member_a = root / "a"
            member_b = root / "b"
            member_a.mkdir()
            member_b.mkdir()
            shutil.copy(objects["def"], member_a / "def.o")
            shutil.copy(objects["use"], member_b / "use.o")
            archive = root / "libzeus_visual.a"
            subprocess.check_call(["ar", "rcsT", str(archive), "a/def.o", "b/use.o"], cwd=root)
            return archive
        if kind == "bsd":
            archive = root / "libzeus_visual.a"
            archive.write_bytes(self._bsd_archive([
                (b"keeper.o", objects["keep"].read_bytes()),
                (b"personality.o", objects["def"].read_bytes()),
                (b"use.o", objects["use"].read_bytes()),
            ]))
            return archive
        raise AssertionError(kind)

    def _bsd_archive(self, members):
        chunks = [b"!<arch>\n"]
        for name, data in members:
            payload = name + data
            header = f"#1/{len(name)}".encode().ljust(16)
            header += f"{0:<12}".encode()
            header += f"{0:<6}".encode()
            header += f"{0:<6}".encode()
            header += f"{644:<8}".encode()
            header += f"{len(payload):<10}".encode()
            header += b"`\n"
            if len(header) != 60:
                raise AssertionError(len(header))
            blob = header + payload
            if len(payload) % 2:
                blob += b"\n"
            chunks.append(blob)
        return b"".join(chunks)

    def test_visual_lib_adds_llvm_tools_when_rustup_is_installed(self):
        # CI and a rustup install still receive llvm-tools when the four lookups miss.
        sysroot = self._empty_prefix() / "sysroot"
        host = "x86_64-unknown-linux-gnu"
        tool = sysroot / "lib/rustlib" / host / "bin/llvm-objcopy"
        built = self._run_visual_lib(None, with_rustup="install", sysroot=sysroot, host=host)
        self.assertEqual(built.returncode, 0, built.stderr)
        self.assertIn("component add llvm-tools", built.rustup_log)
        self.assertIn(f"build-visual-lib: llvm-objcopy {tool}", built.stdout)
        self.assertIn(f"{tool} --redefine-sym rust_eh_personality=zeus_visual_eh_personality", built.objcopy_log)
        failed = self._run_visual_lib(None, with_rustup="fail")
        self.assertEqual(failed.returncode, 1, failed.stderr)
        self.assertIn("component add llvm-tools", failed.rustup_log)
        self.assertIn("rustup component add llvm-tools failed", failed.stderr)
        self.assertIn("brew install llvm", failed.stderr)

    def _empty_prefix(self):
        directory = Path(tempfile.mkdtemp(prefix="zeus-llvm-prefix-"))
        self.addCleanup(lambda: shutil.rmtree(directory, ignore_errors=True))
        return directory

    def _llvm_choice(self, name):
        directory = Path(tempfile.mkdtemp(prefix=f"zeus-llvm-{name}-"))
        self.addCleanup(lambda: shutil.rmtree(directory, ignore_errors=True))
        if name == "sysroot":
            path = directory / "lib/rustlib/aarch64-apple-darwin/bin/llvm-objcopy"
        else:
            path = directory / "bin/llvm-objcopy"
        path.parent.mkdir(parents=True)
        path.write_text("#!/bin/sh\nexit 0\n")
        path.chmod(0o755)
        return path

    def _llvm_fakes(self, sysroot_tool, path_tool, xcrun_tool):
        fakes = {}
        if sysroot_tool is not None:
            fakes["rustc"] = """
import os, sys
if sys.argv[1] == "-vV":
    print("host: " + os.environ["FAKE_HOST"])
    raise SystemExit(0)
if sys.argv[1:3] == ["--print", "sysroot"]:
    print(os.environ["FAKE_SYSROOT"])
    raise SystemExit(0)
raise SystemExit(1)
"""
        if path_tool:
            fakes["llvm-objcopy"] = "#!/bin/sh\nexit 0\n"
        if xcrun_tool is not None:
            fakes["xcrun"] = """
import os, sys
if sys.argv[1:3] == ["--find", "llvm-objcopy"]:
    print(os.environ["XCRUN_LLVM_OBJCOPY"])
    raise SystemExit(0)
raise SystemExit(1)
"""
        return fakes

    def _find_llvm(self, env, extra, brew=False):
        bin_dir = Path(tempfile.mkdtemp(prefix="zeus-llvm-bin-"))
        self.addCleanup(lambda: shutil.rmtree(bin_dir, ignore_errors=True))
        rustup_log = bin_dir / "rustup.log"
        brew_log = bin_dir / "brew.log"
        self._py(bin_dir, "rustup", """
import os, pathlib, sys
pathlib.Path(os.environ["RUSTUP_LOG"]).write_text(" ".join(sys.argv) + "\\n")
raise SystemExit(127)
""")
        if brew:
            self._py(bin_dir, "brew", """
import os, sys
open(os.environ["BREW_LOG"], "a").write(" ".join(sys.argv) + "\\n")
if sys.argv[1:3] == ["--prefix", "llvm"]:
    print(os.environ["FAKE_LLVM_PREFIX"])
    raise SystemExit(0)
raise SystemExit(1)
""")
        for name, body in extra.items():
            if body.startswith("#!"):
                path = bin_dir / name
                path.write_text(body)
                path.chmod(0o755)
            else:
                self._py(bin_dir, name, body)
        run_env = {
            "PATH": f"{bin_dir}:/usr/bin:/bin",
            "HOME": str(bin_dir),
            "LANG": "C",
            "RUSTUP_LOG": str(rustup_log),
            "BREW_LOG": str(brew_log),
        }
        run_env.update(env)
        if run_env.get("BREW_LOG") == "SET":
            run_env["BREW_LOG"] = str(brew_log)
        result = subprocess.run(["sh", str(REPO / "tools/find-llvm-objcopy.sh")], env=run_env, text=True, capture_output=True)
        result.rustup_called = rustup_log.exists()
        result.brew_log = brew_log.read_text() if brew_log.exists() else ""
        result.bin_dir = bin_dir
        return result

    def _run_visual_lib(self, brew_tool, with_rustup, sysroot=None, host=None, sibling_nm=False, path_nm="system", path_llvm_nm=False):
        root = Path(tempfile.mkdtemp(prefix="zeus-visual-pack-"))
        self.addCleanup(lambda: shutil.rmtree(root, ignore_errors=True))
        for rel in ("scripts/build-visual-lib.sh", "tools/find-llvm-objcopy.sh", "tools/find-llvm-nm.sh", "tools/hide-visual-personality.sh"):
            dest = root / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(REPO / rel, dest)
            dest.chmod(0o755)
        bin_dir = root / "bin"
        bin_dir.mkdir()
        objcopy_log = root / "objcopy.log"
        rustup_log = root / "rustup.log"
        cargo_log = root / "cargo.log"
        template = root / "objcopy.py"
        template.write_text(f"#!{sys.executable}\n" + self._OBJCOPY)
        template.chmod(0o755)
        self._py(bin_dir, "cargo", self._CARGO)
        prefix = brew_tool.parent.parent if brew_tool is not None else self._empty_prefix()
        if brew_tool is not None:
            # The formula binary is the fake that rewrites the archive.
            brew_tool.write_text(template.read_text())
            brew_tool.chmod(0o755)
            sibling = brew_tool.parent / "llvm-nm"
            if sibling_nm:
                self._py(brew_tool.parent, "llvm-nm", self._SIBLING_NM)
            elif sibling.exists():
                sibling.unlink()
        if path_llvm_nm == "fail":
            self._py(bin_dir, "llvm-nm", self._PATH_LLVM_NM_FAIL)
        elif path_llvm_nm:
            self._py(bin_dir, "llvm-nm", self._SIBLING_NM.replace("SIBLING_NM_LOG", "PATH_LLVM_NM_LOG"))
        if path_nm == "fail":
            self._py(bin_dir, "nm", self._APPLE_NM_FAIL)
        if with_rustup == "install":
            self._py(bin_dir, "rustup", self._RUSTUP_INSTALL)
            self._py(bin_dir, "rustc", self._RUSTC)
        elif with_rustup == "fail":
            self._py(bin_dir, "rustup", """
import os, pathlib, sys
pathlib.Path(os.environ["RUSTUP_LOG"]).write_text(" ".join(sys.argv) + "\\n")
raise SystemExit(1)
""")
        elif with_rustup:
            self._py(bin_dir, "rustup", """
import os, pathlib, sys
pathlib.Path(os.environ["RUSTUP_LOG"]).write_text(" ".join(sys.argv) + "\\n")
raise SystemExit(127)
""")
        env = {
            "PATH": f"{bin_dir}:/usr/bin:/bin",
            "HOME": str(root),
            "LANG": "C",
            "ZEUS_LLVM_PREFIXES": str(prefix),
            "LLVM_OBJCOPY_LOG": str(objcopy_log),
            "RUSTUP_LOG": str(rustup_log),
            "CARGO_LOG": str(cargo_log),
            "OBJCOPY_TEMPLATE": str(template),
        }
        if sysroot is not None:
            env["FAKE_SYSROOT"] = str(sysroot)
            env["FAKE_HOST"] = host
        env["SIBLING_NM_LOG"] = str(root / "sibling-nm.log")
        env["PATH_LLVM_NM_LOG"] = str(root / "path-llvm-nm.log")
        env["APPLE_NM_LOG"] = str(root / "apple-nm.log")
        result = subprocess.run(["bash", str(root / "scripts/build-visual-lib.sh")], cwd=root, env=env, text=True, capture_output=True)
        result.root = root
        result.objcopy_log = objcopy_log.read_text() if objcopy_log.exists() else ""
        result.rustup_log = rustup_log.read_text() if rustup_log.exists() else ""
        result.rustup_called = rustup_log.exists()
        result.sibling_nm_log = (root / "sibling-nm.log").read_text() if (root / "sibling-nm.log").exists() else ""
        result.path_llvm_nm_log = (root / "path-llvm-nm.log").read_text() if (root / "path-llvm-nm.log").exists() else ""
        result.apple_nm_log = (root / "apple-nm.log").read_text() if (root / "apple-nm.log").exists() else ""
        return result

    def _py(self, directory, name, body):
        path = directory / name
        path.write_text(f"#!{sys.executable}\n{body}")
        path.chmod(0o755)
        return path

    _CARGO = """
import os, pathlib, subprocess
pathlib.Path(os.environ["CARGO_LOG"]).write_text("cargo\\n")
dest = pathlib.Path.cwd() / "crates/zeus-visual/target/release"
dest.mkdir(parents=True, exist_ok=True)
src = dest / "personality.c"
src.write_text("void rust_eh_personality(void) {}\\n")
obj = dest / "personality.o"
subprocess.check_call(["cc", "-c", "-o", str(obj), str(src)])
subprocess.check_call(["ar", "rcs", str(dest / "libzeus_visual.a"), str(obj)])
"""

    _SIBLING_NM = """
import os, sys
with open(os.environ["SIBLING_NM_LOG"], "a") as handle:
    handle.write(" ".join(sys.argv) + "\\n")
os.execv("/usr/bin/nm", ["/usr/bin/nm", *sys.argv[1:]])
"""

    _PATH_LLVM_NM_FAIL = """
import os, sys
with open(os.environ["PATH_LLVM_NM_LOG"], "a") as handle:
    handle.write(" ".join(sys.argv) + "\\n")
sys.stderr.write("Unknown attribute kind (105) (Producer: 'LLVM22.1.6' Reader: 'LLVM APPLE_1_2100.4.1.1_0')\\n")
raise SystemExit(1)
"""

    _APPLE_NM_FAIL = """
import os, sys
with open(os.environ["APPLE_NM_LOG"], "a") as handle:
    handle.write(" ".join(sys.argv) + "\\n")
sys.stderr.write("Unknown attribute kind (105) (Producer: 'LLVM22.1.6' Reader: 'LLVM APPLE_1_2100.4.1.1_0')\\n")
raise SystemExit(1)
"""

    # Archive inputs stay unchanged, matching Homebrew llvm-objcopy on the
    # Mac .a. Object inputs are renamed by the system objcopy.
    _OBJCOPY = """
import os, pathlib, subprocess, sys
with open(os.environ["LLVM_OBJCOPY_LOG"], "a") as handle:
    handle.write(" ".join(sys.argv) + "\\n")
if "--redefine-sym" not in sys.argv:
    raise SystemExit(2)
paths = [arg for arg in sys.argv[1:] if not arg.startswith("-") and "=" not in arg]
source = pathlib.Path(paths[0])
header = source.read_bytes()[:8]
if header.startswith(b"!<arch>\\n") or header.startswith(b"!<thin>\\n"):
    if len(paths) > 1 and paths[0] != paths[1]:
        pathlib.Path(paths[1]).write_bytes(source.read_bytes())
    raise SystemExit(0)
subprocess.check_call(["/usr/bin/objcopy", *sys.argv[1:]])
"""

    _RUSTC = """
import os, sys
if len(sys.argv) > 1 and sys.argv[1] == "-vV":
    print("host: " + os.environ["FAKE_HOST"])
    raise SystemExit(0)
if sys.argv[1:3] == ["--print", "sysroot"]:
    print(os.environ["FAKE_SYSROOT"])
    raise SystemExit(0)
raise SystemExit(1)
"""

    _RUSTUP_INSTALL = """
import os, pathlib, shutil, sys
pathlib.Path(os.environ["RUSTUP_LOG"]).write_text(" ".join(sys.argv) + "\\n")
if sys.argv[1:4] != ["component", "add", "llvm-tools"]:
    raise SystemExit(1)
dest = pathlib.Path(os.environ["FAKE_SYSROOT"]) / "lib/rustlib" / os.environ["FAKE_HOST"] / "bin/llvm-objcopy"
dest.parent.mkdir(parents=True, exist_ok=True)
shutil.copy2(os.environ["OBJCOPY_TEMPLATE"], dest)
dest.chmod(0o755)
"""


if __name__ == "__main__":
    unittest.main(verbosity=2)
