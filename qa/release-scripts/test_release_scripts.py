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
    else:
        shutil.copytree(args[-2], args[-1], dirs_exist_ok=True, copy_function=shutil.copy2)
        staged = args[-1].replace("\\", "/")
        if os.environ.get("FAIL_STAGE_MISMATCH") == "1" and "/.zeus-install." in staged and staged.endswith("/Zeus.app"):
            pathlib.Path(args[-1], "Contents/MacOS/Zeus").write_text("tampered-app")
elif name == "hdiutil":
    if os.environ.get("FAIL_IMAGE") == "1": sys.exit(1)
    pathlib.Path(args[-1]).write_text("new-dmg")
elif name == "xcrun" and args[:2] == ["notarytool", "submit"]:
    print(json.dumps({"status": os.environ.get("NOTARY_STATUS", "Accepted")}))
elif name == "plutil":
    print(json.loads(pathlib.Path(args[-1]).read_text())["status"])
elif name == "pgrep": sys.exit(0 if os.environ.get("APP_RUNNING") == "1" else 1)
elif name == "mv":
    staged = args[-2].replace("\\", "/")
    parent = staged.rsplit("/", 1)[0]
    leaf = parent.rsplit("/", 1)[-1]
    if os.environ.get("FAIL_INSTALL") == "1" and leaf.startswith(".zeus-install.") and staged.endswith("/Zeus.app"):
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

    def test_pointing_symbol_build_keeps_locals_and_writes_a_dsym(self):
        # Release optimization stays. -g and dsymutil name an exclusivity trap; strip -x would hide it again.
        self.bundle_fixture()
        result = self.run_script("bundle.sh", SIGN_IDENTITY="-", ZEUS_POINTING_SYMBOLS="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        commands = self.commands()
        swift = next(c for c in commands if c[0] == "swift" and "build" in c)
        self.assertIn("-Xswiftc", swift)
        self.assertIn("-g", swift)
        self.assertIn("-c", swift)
        self.assertIn("release", swift)
        self.assertEqual([c for c in commands if c[:2] == ["xcrun", "strip"]], [])
        dsym = next(c for c in commands if c[:2] == ["xcrun", "dsymutil"])
        self.assertEqual(dsym[-1], "build/Zeus.app.dSYM")
        self.assertNotIn("Contents", dsym[-1])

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

    def test_bundle_extension_stamp_skips_unchanged_and_rebuilds_on_source_or_lock_change(self):
        self.bundle_fixture()
        ext = self.root / "extension"
        (ext / "src").mkdir(parents=True, exist_ok=True)
        (ext / "src/bg.ts").write_text("export const version = 1;\n")
        (ext / "package.json").write_text('{"name":"zeus-ext","version":"1.0.0"}\n')
        (ext / "package-lock.json").write_text('{"lockfileVersion":3,"packages":{"":{"version":"1.0.0"}}}\n')
        (ext / "tsconfig.json").write_text('{"compilerOptions":{"strict":true}}\n')
        # Replace mock npm with one that simulates npm ci and npm run build outputs + optional failure.
        npm_mock = self.bin / "npm"
        npm_mock.write_text(f"#!{sys.executable}\n" + r'''
import json, os, pathlib, sys
args = sys.argv[1:]
with open(os.environ["ZEUS_TEST_LOG"], "a") as log:
    log.write(json.dumps(["npm"] + args) + "\n")
if args[:1] == ["ci"]:
    pathlib.Path("node_modules").mkdir(parents=True, exist_ok=True)
elif args[:1] == ["run"] and "build" in args:
    if os.environ.get("FAIL_NPM_BUILD") == "1":
        sys.exit(1)
    pathlib.Path("dist").mkdir(parents=True, exist_ok=True)
    pathlib.Path("dist/background.js").write_text("built")
''')
        npm_mock.chmod(0o755)
        shutil.rmtree(ext / "node_modules")

        def npm_calls():
            return [c for c in self.commands() if c[0] == "npm"]

        # 1. Cold build runs npm ci + npm run build and stamps node_modules without shipping stamps into Zeus.app.
        first = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(npm_calls(), [["npm", "ci", "--silent"], ["npm", "run", "-s", "build"]])
        self.assertTrue((ext / "node_modules/.zeus-extension.stamp").is_file())
        self.assertTrue((ext / "node_modules/.zeus-lock.stamp").is_file())
        shipped_ext = self.root / "build/Zeus.app/Contents/Resources/ChromeExtension"
        self.assertTrue((shipped_ext / "dist/background.js").is_file())
        self.assertFalse((shipped_ext / "node_modules").exists())

        # 2. Unchanged second build skips both npm ci and npm run build.
        self.log.unlink()
        second = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("bundle: extension up to date", second.stdout)
        self.assertEqual(npm_calls(), [])

        # 3. Source-only change runs npm run build without rerunning npm ci.
        self.log.unlink()
        (ext / "src/bg.ts").write_text("export const version = 2;\n")
        third = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(third.returncode, 0, third.stderr)
        self.assertEqual(npm_calls(), [["npm", "run", "-s", "build"]])

        # 4. Lockfile change runs both npm ci and npm run build.
        self.log.unlink()
        (ext / "package-lock.json").write_text('{"lockfileVersion":3,"packages":{"":{"version":"1.0.1"}}}\n')
        fourth = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(fourth.returncode, 0, fourth.stderr)
        self.assertEqual(npm_calls(), [["npm", "ci", "--silent"], ["npm", "run", "-s", "build"]])

        # 5. Failed npm run build clears any stale stamp so the next run never trusts stale dist/.
        self.log.unlink()
        (ext / "src/bg.ts").write_text("export const version = 3;\n")
        failed = self.run_script("bundle.sh", SIGN_IDENTITY="-", FAIL_NPM_BUILD="1")
        self.assertNotEqual(failed.returncode, 0)
        self.assertFalse((ext / "node_modules/.zeus-extension.stamp").exists())

        # 6. Recovery build after failure rebuilds and re-writes the extension stamp without rerunning npm ci.
        self.log.unlink()
        recovered = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(recovered.returncode, 0, recovered.stderr)
        self.assertEqual(npm_calls(), [["npm", "run", "-s", "build"]])
        self.assertTrue((ext / "node_modules/.zeus-extension.stamp").is_file())

        # 7. Deleting dist/ forces a rebuild even when stamps match.
        self.log.unlink()
        shutil.rmtree(ext / "dist")
        rebuilt = self.run_script("bundle.sh", SIGN_IDENTITY="-")
        self.assertEqual(rebuilt.returncode, 0, rebuilt.stderr)
        self.assertEqual(npm_calls(), [["npm", "run", "-s", "build"]])
        self.assertTrue((ext / "dist/background.js").is_file())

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

    def test_package_refuses_a_symlinked_build_directory(self):
        self.package_fixture()
        real = self.root / "build-real"
        real.mkdir()
        (real / "ZEUS.dmg").write_text("outside-dmg")
        build = self.root / "build"
        shutil.rmtree(build)
        build.symlink_to(real, target_is_directory=True)
        result = self.run_script("package.sh")
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("real directory", result.stderr)
        self.assertEqual((real / "ZEUS.dmg").read_text(), "outside-dmg")
        self.assertEqual(list(real.glob(".zeus-package.*")), [])
        self.assertFalse((real / "Zeus.app").exists())

    def test_package_refuses_to_publish_over_a_symlinked_disk_image(self):
        self.package_fixture()
        outside = self.root / "outside-dmg"
        outside.write_text("outside-dmg")
        link = self.root / "build/ZEUS.dmg"
        link.unlink()
        link.symlink_to(outside)
        result = self.run_script("package.sh")
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("redirected disk image", result.stderr)
        self.assertEqual(outside.read_text(), "outside-dmg")
        self.assertTrue(link.is_symlink())
        self.assertEqual(list((self.root / "build").glob(".zeus-package.*")), [])

    def test_installer_refuses_a_symlinked_rollback_directory(self):
        source, target = self.install_fixture()
        outside = self.root / "outside-rollback"
        outside.mkdir()
        link = self.root / "Rollbacks"
        link.symlink_to(outside, target_is_directory=True)
        result = self.run_script("install.sh", source, target)
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("rollback folder", result.stderr)
        self.assertEqual((target / "Contents/MacOS/Zeus").read_text(), "previous-app")
        self.assertEqual(list(outside.iterdir()), [])

    def test_installer_refuses_a_symlinked_destination_parent(self):
        source = self.app(self.root / "build/Zeus.app", "new-app")
        outside = self.root / "outside-apps"
        outside_app = self.app(outside / "Zeus.app", "outside-app")
        link = self.root / "Applications"
        link.symlink_to(outside, target_is_directory=True)
        self.env["ZEUS_ROLLBACK_DIR"] = str(self.root / "Rollbacks")
        result = self.run_script("install.sh", source, link / "Zeus.app")
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("destination parent", result.stderr)
        self.assertEqual((outside_app / "Contents/MacOS/Zeus").read_text(), "outside-app")
        self.assertEqual(list(outside.glob(".zeus-install.*")), [])
        self.assertFalse((self.root / "Rollbacks").exists())

    def test_installer_refuses_a_staged_app_that_does_not_match_the_source(self):
        source, target = self.install_fixture()
        result = self.run_script("install.sh", source, target, FAIL_STAGE_MISMATCH="1")
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("does not match", result.stderr)
        self.assertEqual((target / "Contents/MacOS/Zeus").read_text(), "previous-app")
        self.assertEqual((source / "Contents/MacOS/Zeus").read_text(), "new-app")
        self.assertFalse((self.root / "Rollbacks").exists())
        self.assertEqual(list((self.root / "Applications").glob(".zeus-install.*")), [])

    def test_installer_refuses_windows_drive_unc_and_backslash_paths(self):
        source, target = self.install_fixture()
        previous = (target / "Contents/MacOS/Zeus").read_text()
        refused = (
            r"C:\repo\Zeus.app",
            "C:/repo/Zeus.app",
            "C:Zeus.app",
            r"\\server\share\Zeus.app",
            "//server/share/Zeus.app",
        )
        for foreign in refused:
            with self.subTest(foreign=foreign):
                as_source = self.run_script("install.sh", foreign, target)
                self.assertNotEqual(as_source.returncode, 0, as_source.stderr)
                self.assertIn("Windows", as_source.stderr)
                as_destination = self.run_script("install.sh", source, foreign)
                self.assertNotEqual(as_destination.returncode, 0, as_destination.stderr)
                self.assertIn("Windows", as_destination.stderr)
                self.assertEqual((target / "Contents/MacOS/Zeus").read_text(), previous)
        rollback = self.run_script("install.sh", source, target, ZEUS_ROLLBACK_DIR=r"C:\Users\me\Rollbacks")
        self.assertNotEqual(rollback.returncode, 0, rollback.stderr)
        self.assertIn("Windows", rollback.stderr)
        self.assertEqual((target / "Contents/MacOS/Zeus").read_text(), previous)
        self.assertFalse((self.root / "Rollbacks").exists())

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
        self.assertIn("shared rust_eh_personality", built.stdout)
        self.assertIn(f"{brew_tool} --remove-section=.llvmbc", built.objcopy_log)
        self.assertNotIn("--redefine-sym", built.objcopy_log)
        self.assertFalse(built.rustup_called)
        copied = built.root / "Sources/CZeusVisual/lib/libzeus_visual.a"
        self.assertTrue(copied.is_file())
        copied_nm = subprocess.check_output(["nm", "-g", str(copied)], text=True)
        sym = self._c_sym("rust_eh_personality")
        self.assertNotIn(f" T {sym}", copied_nm)
        self.assertNotIn("zeus_visual_eh_personality", copied_nm)
        self.assertIn(f" U {sym}", copied_nm)

        missing = self._run_visual_lib(None, with_rustup=False)
        self.assertEqual(missing.returncode, 1, missing.stderr)
        self.assertIn("brew install llvm", missing.stderr)
        self.assertIn("/opt/homebrew/opt/llvm/bin/llvm-objcopy", missing.stderr)
        self.assertNotIn("command not found", missing.stderr)
        self.assertNotIn("shared rust_eh_personality", missing.stdout)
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
        self.assertNotIn("shared rust_eh_personality", apple_only.stdout)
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
        self.assertIn("shared rust_eh_personality", built.stdout)
        self.assertIn(f"{keg} --remove-section=.llvmbc", built.objcopy_log)
        self.assertNotIn("--redefine-sym", built.objcopy_log)
        self.assertGreaterEqual(built.sibling_nm_log.count("\n"), 2)
        self.assertIn("-g", built.sibling_nm_log)
        self.assertEqual(built.path_llvm_nm_log, "")
        self.assertEqual(built.apple_nm_log, "")
        self.assertFalse(built.rustup_called)
        copied = built.root / "Sources/CZeusVisual/lib/libzeus_visual.a"
        copied_nm = subprocess.check_output(["nm", "-g", str(copied)], text=True)
        sym = self._c_sym("rust_eh_personality")
        self.assertNotIn(f" T {sym}", copied_nm)
        self.assertNotIn("zeus_visual_eh_personality", copied_nm)
        self.assertIn(f" U {sym}", copied_nm)

    def test_build_visual_lib_skips_unchanged_inputs_and_rebuilds_on_edit(self):
        keg = self._llvm_choice("cache-guard")
        built = self._run_visual_lib(keg, with_rustup=False, sibling_nm=True)
        self.assertEqual(built.returncode, 0, built.stderr)
        crate = built.root / "crates/zeus-visual"
        (crate / "src").mkdir(parents=True, exist_ok=True)
        (crate / "Cargo.toml").write_text('[package]\nname = "zeus-visual"\nversion = "0.1.0"\n')
        (crate / "Cargo.lock").write_text("version = 3\n")
        src = crate / "src/lib.rs"
        src.write_text("pub fn v() -> u32 { 1 }\n")
        env = {
            "PATH": f"{built.root / 'bin'}:/usr/bin:/bin",
            "HOME": str(built.root),
            "LANG": "C",
            "ZEUS_LLVM_PREFIXES": str(keg.parent.parent),
            "LLVM_OBJCOPY_LOG": str(built.root / "objcopy.log"),
            "RUSTUP_LOG": str(built.root / "rustup.log"),
            "CARGO_LOG": str(built.root / "cargo.log"),
            "OBJCOPY_TEMPLATE": str(built.root / "objcopy.py"),
            "SIBLING_NM_LOG": str(built.root / "sibling-nm.log"),
            "PATH_LLVM_NM_LOG": str(built.root / "path-llvm-nm.log"),
            "APPLE_NM_LOG": str(built.root / "apple-nm.log"),
        }
        # First stamped build populates .zeus-visual.stamp.
        first = subprocess.run(["bash", str(built.root / "scripts/build-visual-lib.sh")], cwd=built.root, env=env, text=True, capture_output=True)
        self.assertEqual(first.returncode, 0, first.stderr)
        archive = built.root / "Sources/CZeusVisual/lib/libzeus_visual.a"
        mtime_before = archive.stat().st_mtime_ns
        (built.root / "cargo.log").unlink()
        (built.root / "objcopy.log").unlink()
        # Second build with identical inputs skips cargo + objcopy and leaves mtime untouched.
        second = subprocess.run(["bash", str(built.root / "scripts/build-visual-lib.sh")], cwd=built.root, env=env, text=True, capture_output=True)
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertIn("build-visual-lib: up to date", second.stdout)
        self.assertFalse((built.root / "cargo.log").exists())
        self.assertFalse((built.root / "objcopy.log").exists())
        self.assertEqual(archive.stat().st_mtime_ns, mtime_before)
        # Editing a Rust source file invalidates the stamp and triggers a rebuild.
        src.write_text("pub fn v() -> u32 { 2 }\n")
        third = subprocess.run(["bash", str(built.root / "scripts/build-visual-lib.sh")], cwd=built.root, env=env, text=True, capture_output=True)
        self.assertEqual(third.returncode, 0, third.stderr)
        self.assertTrue((built.root / "cargo.log").exists())
        self.assertTrue((built.root / "objcopy.log").exists())
        # ZEUS_VISUAL_FORCE_REBUILD=1 bypasses a matching stamp.
        (built.root / "cargo.log").unlink()
        (built.root / "objcopy.log").unlink()
        forced = subprocess.run(
            ["bash", str(built.root / "scripts/build-visual-lib.sh")],
            cwd=built.root, env={**env, "ZEUS_VISUAL_FORCE_REBUILD": "1"}, text=True, capture_output=True,
        )
        self.assertEqual(forced.returncode, 0, forced.stderr)
        self.assertTrue((built.root / "cargo.log").exists())
        self.assertTrue((built.root / "objcopy.log").exists())
        # A failed forced rebuild clears the old stamp so the next normal run rebuilds.
        stamp_file = built.root / "Sources/CZeusVisual/lib/.zeus-visual.stamp"
        self.assertTrue(stamp_file.exists())
        failed_env = {**env, "ZEUS_VISUAL_FORCE_REBUILD": "1", "ZEUS_LLVM_PREFIXES": str(built.root / "no-llvm")}
        failed = subprocess.run(
            ["bash", str(built.root / "scripts/build-visual-lib.sh")],
            cwd=built.root, env=failed_env, text=True, capture_output=True,
        )
        self.assertNotEqual(failed.returncode, 0)
        self.assertFalse(stamp_file.exists())
        (built.root / "cargo.log").unlink(missing_ok=True)
        recovered = subprocess.run(
            ["bash", str(built.root / "scripts/build-visual-lib.sh")],
            cwd=built.root, env=env, text=True, capture_output=True,
        )
        self.assertEqual(recovered.returncode, 0, recovered.stderr)
        self.assertTrue((built.root / "cargo.log").exists())
        self.assertTrue(stamp_file.exists())

    def test_redefine_clears_public_personality_in_every_member(self):
        # REG-1021. Toto: llvm-objcopy on the .a exited 0 and left
        # T rust_eh_personality in place. Objcopy runs on each member, not on
        # the archive. The member rewriter clears that definition. Callers
        # keep an undefined reference, and no second personality name is added.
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
                self.assertIn("shared rust_eh_personality", result.stdout)
                self.assertEqual(result.objcopy_log.count("--remove-section=.llvmbc "), members)
                self.assertNotIn("--redefine-sym", result.objcopy_log)
                self.assertNotIn(".a ", result.objcopy_log)
                self.assertNotRegex(result.objcopy_log, r"\.a\n")
                text = subprocess.check_output(["nm", str(archive)], text=True)
                self.assertNotIn("zeus_visual_eh_personality", text)
                self.assertEqual(self._symbol_lines(text, "T", "rust_eh_personality"), 0)
                self.assertEqual(self._symbol_lines(text, "t", "rust_eh_personality"), 0)
                self.assertEqual(self._symbol_lines(text, "U", "rust_eh_personality"), 2)
                self.assertEqual(self._symbol_lines(text, "T", "other"), 1)
                if label == "duplicate":
                    self.assertEqual(self._symbol_lines(text, "T", "keeper"), 1)
                    self.assertEqual(self._symbol_lines(text, "T", "keeper_long"), 1)
                if label == "bsd":
                    self.assertEqual(self._symbol_lines(text, "T", "keeper"), 1)
                if external is not None:
                    self.assertEqual(external.read_bytes(), external_before)
                    self.assertIn(f" T {self._c_sym('rust_eh_personality')}", subprocess.check_output(["nm", "-g", str(external)], text=True))

    def test_defining_personality_object_actually_changes(self):
        # REG-1022. Toto on b4f1a72e: per-member llvm-objcopy exited 0 and
        # llvm-nm still showed `---------------- T _rust_eh_personality` plus
        # U refs. The dashes are the embedded bitcode symbol. The defining
        # object's own symbol table has to change, including when llvm-objcopy
        # copies the member unchanged. The defined symbol becomes an undefined
        # reference of the same name.
        sym = self._c_sym("rust_eh_personality")
        archive, original = self._defining_archive(bitcode=False)
        noop = self._hide_personality(archive, objcopy=self._OBJCOPY_NOOP)
        self.assertEqual(noop.returncode, 0, noop.stderr)
        self.assertIn("shared rust_eh_personality", noop.stdout)
        self.assertGreaterEqual(noop.objcopy_log.count("--remove-section=.llvmbc "), 3)
        defined = self._shared_definition_member(archive)
        self.assertNotEqual(defined.read_bytes(), original)
        text = subprocess.check_output(["nm", str(archive)], text=True)
        self.assertNotIn("zeus_visual_eh_personality", text)
        self.assertEqual(self._symbol_lines(text, "T", "keeper"), 1)
        self.assertEqual(self._symbol_lines(text, "T", "rust_eh_personality"), 0)
        self.assertEqual(self._symbol_lines(text, "t", "rust_eh_personality"), 0)
        self.assertEqual(self._symbol_lines(text, "U", "rust_eh_personality"), 2)
        defined_text = subprocess.check_output(["nm", str(defined)], text=True)
        self.assertIn(f" U {sym}", defined_text)
        self.assertEqual(self._symbol_lines(defined_text, "T", "rust_eh_personality"), 0)
        self.assertEqual(self._symbol_lines(defined_text, "t", "rust_eh_personality"), 0)

        # ELF-only string-table suffix and GNU objcopy/readelf bitcode coverage
        # runs on Linux; Mach-O coverage runs below on every platform.
        if original[:4] == b"\x7fELF":
            # rustc stores the defining st_name as a suffix of a longer string
            # (.rela.rodata.rust_eh_personality). A pass that only walks
            # NUL-terminated string starts leaves that T symbol unchanged.
            shared = self._defining_archive(bitcode=False, suffix=True)
            shared_archive, shared_original = shared
            shared_nm = subprocess.check_output(["nm", "-g", str(shared_archive)], text=True)
            self.assertEqual(self._symbol_lines(shared_nm, "T", "rust_eh_personality"), 1)
            shared_result = self._hide_personality(shared_archive, objcopy=self._OBJCOPY_NOOP)
            self.assertEqual(shared_result.returncode, 0, shared_result.stderr)
            shared_defined = self._shared_definition_member(shared_archive)
            self.assertNotEqual(shared_defined.read_bytes(), shared_original)
            shared_text = subprocess.check_output(["nm", str(shared_defined)], text=True)
            self.assertIn(f" U {sym}", shared_text)
            self.assertEqual(self._symbol_lines(shared_text, "T", "rust_eh_personality"), 0)
            self.assertEqual(self._symbol_lines(shared_text, "t", "rust_eh_personality"), 0)
            self.assertNotIn("zeus_visual_eh_personality", shared_text)

            bitcode_archive, bitcode_original = self._defining_archive(bitcode=True)
            kept = self._hide_personality(bitcode_archive, objcopy=self._OBJCOPY_KEEP_BITCODE)
            self.assertEqual(kept.returncode, 0, kept.stderr)
            bitcode_defined = self._shared_definition_member(bitcode_archive)
            self.assertNotEqual(bitcode_defined.read_bytes(), bitcode_original)
            sections = subprocess.check_output(["readelf", "-S", str(bitcode_defined)], text=True)
            self.assertNotIn(".llvm.lto", sections)
            self.assertNotIn(".llvmbc", sections)
            bitcode_text = subprocess.check_output(["nm", str(bitcode_defined)], text=True)
            self.assertIn(f" U {sym}", bitcode_text)
            self.assertEqual(self._symbol_lines(bitcode_text, "T", "rust_eh_personality"), 0)
            self.assertNotIn("zeus_visual_eh_personality", bitcode_text)

        macho = self._macho_personality_object()
        rewritten = macho.parent / "rewritten.o"
        subprocess.check_call([
            sys.executable, str(REPO / "tools/rename-personality-object.py"),
            "--share", "_rust_eh_personality", str(macho), str(rewritten),
        ])
        symbols = self._macho_symbols(rewritten.read_bytes())
        self.assertEqual(symbols["_rust_eh_personality"], {0x01})
        self.assertNotIn("_zeus_visual_eh_personality", symbols)
        self.assertEqual(symbols["_keeper"], {0x0F})
        self.assertNotIn(b"__bitcode", rewritten.read_bytes())
        self.assertIn(b"__nobitcd", rewritten.read_bytes())
        self.assertNotIn(b"BC\xc0\xde", rewritten.read_bytes())
        self.assertIn(b"\xc0\x03\x5f\xd6", rewritten.read_bytes())
        self.assertIn(b"_rust_eh_personality", rewritten.read_bytes())
        self.assertTrue(rewritten.read_bytes().startswith(b"\xcf\xfa\xed\xfe"))
        llvm_nm = self._find_llvm_nm()
        if llvm_nm is not None:
            listed = subprocess.run([llvm_nm, "-g", str(rewritten)], text=True, capture_output=True)
            self.assertEqual(listed.returncode, 0, listed.stderr)
            self.assertNotIn("not recognized", listed.stderr)
            self.assertIn("U _rust_eh_personality", listed.stdout)
            self.assertNotIn("T _rust_eh_personality", listed.stdout)
            self.assertNotIn("_zeus_visual_eh_personality", listed.stdout)

    def test_bsd_symbol_index_is_not_an_object(self):
        # REG-1023. Toto on b6d01511: after the per-member rewrite, llvm-nm
        # failed on out/m000001.o with "The file was not recognized as a valid
        # object file". macOS llvm-ar stores the symbol index as a BSD #1/N
        # member whose payload name is __.SYMDEF. That body is not a Mach-O.
        # Hide aborted before it could share rust_eh_personality.
        archive = self._personality_archive("symdef")
        result = self._hide_personality(archive, objcopy=self._OBJCOPY_NOOP)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("shared rust_eh_personality", result.stdout)
        self.assertEqual(result.objcopy_log.count("--remove-section=.llvmbc "), 3)
        text = subprocess.check_output(["nm", str(archive)], text=True)
        self.assertIn(f" U {self._c_sym('rust_eh_personality')}", text)
        self.assertEqual(self._symbol_lines(text, "T", "rust_eh_personality"), 0)
        self.assertNotIn("zeus_visual_eh_personality", text)
        self.assertEqual(self._symbol_lines(text, "T", "keeper"), 1)
        dest = archive.parent / "rebuilt-members"
        dest.mkdir()
        subprocess.check_call(["ar", "x", str(archive)], cwd=dest)
        members = [path for path in dest.iterdir() if path.is_file() and not path.name.startswith("__.SYMDEF")]
        self.assertEqual(len(members), 3, dest)
        for member in members:
            listed = subprocess.run(["nm", "-g", str(member)], text=True, capture_output=True)
            self.assertEqual(listed.returncode, 0, f"{member.name}: {listed.stderr}")
            self.assertNotIn("not recognized", listed.stderr)
            self.assertNotIn("file format not recognized", listed.stderr)

    def test_shared_personality_stays_one_routine(self):
        # REG-1024. Toto on cc3086d3: the visual personality was renamed, then
        # ld64 rejected four compact-unwind personalities. The visual archive
        # must not define the routine and must not invent a second name.
        hide = (REPO / "tools/hide-visual-personality.sh").read_text()
        commands = [line for line in hide.splitlines() if line.strip() and not line.lstrip().startswith("#")]
        self.assertFalse(any("zeus_visual_eh_personality" in line or "--redefine-sym" in line for line in commands))
        self.assertNotIn("zeus_visual_eh_personality", hide)
        self.assertIn("shared rust_eh_personality", hide)
        runbook = (REPO / "qa/feature-proof/MAC-RUNBOOK.md").read_text()
        self.assertIn("shared rust_eh_personality in Sources/CZeusVisual/lib/libzeus_visual.a", runbook)
        self.assertIn("U _rust_eh_personality", runbook)
        self.assertIn("Too many personality routines", runbook)

        archive, original = self._defining_archive(bitcode=False)
        result = self._hide_personality(archive, objcopy=self._OBJCOPY_NOOP)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("shared rust_eh_personality", result.stdout)
        text = subprocess.check_output(["nm", str(archive)], text=True)
        self.assertEqual(self._symbol_lines(text, "T", "rust_eh_personality"), 0)
        self.assertEqual(self._symbol_lines(text, "t", "rust_eh_personality"), 0)
        self.assertGreaterEqual(self._symbol_lines(text, "U", "rust_eh_personality"), 1)
        self.assertNotIn("zeus_visual_eh_personality", text)
        defined = self._shared_definition_member(archive)
        self.assertNotEqual(defined.read_bytes(), original)
        untouched = archive.parent / "keeper-only.o"
        untouched.write_bytes(self._object_bytes("void keeper(void) {}\n"))
        copied = untouched.parent / "keeper-copy.o"
        subprocess.check_call([
            sys.executable, str(REPO / "tools/rename-personality-object.py"),
            "--share", "rust_eh_personality", str(untouched), str(copied),
        ])
        self.assertEqual(copied.read_bytes(), untouched.read_bytes())

        module = self._personality_module()
        ir = (
            "define dso_local void @rust_eh_personality(i32 %v) {\n"
            "  ret void\n"
            "}\n"
            "define void @user() {\n"
            "  call void @rust_eh_personality(i32 0)\n"
            "  ret void\n"
            "}\n"
            "define void @rust_eh_personality_impl() {\n"
            "  ret void\n"
            "}\n"
        )
        shared_ir = module._share_ir(ir, "rust_eh_personality")
        self.assertIn("declare dso_local void @rust_eh_personality(i32 %v)", shared_ir)
        self.assertNotIn("define dso_local void @rust_eh_personality(", shared_ir)
        self.assertIn("call void @rust_eh_personality(i32 0)", shared_ir)
        self.assertIn("define void @rust_eh_personality_impl()", shared_ir)

        macho = self._macho_personality_object()
        rewritten = macho.parent / "shared.o"
        subprocess.check_call([
            sys.executable, str(REPO / "tools/rename-personality-object.py"),
            "--share", "_rust_eh_personality", str(macho), str(rewritten),
        ])
        entries = self._macho_entries(rewritten.read_bytes())
        personalities = [entry for entry in entries if entry[0] == "_rust_eh_personality"]
        self.assertEqual(len(personalities), 2)
        for _name, n_type, n_sect, n_value in personalities:
            self.assertEqual(n_type, 0x01)
            self.assertEqual(n_sect, 0)
            self.assertEqual(n_value, 0)
        self.assertTrue(any(entry[0] == "_keeper" and entry[1] == 0x0F for entry in entries))
        self.assertFalse(any("zeus_visual" in entry[0] for entry in entries))

    def _defining_archive(self, bitcode, suffix=False):
        root = Path(tempfile.mkdtemp(prefix="zeus-defining-"))
        self.addCleanup(lambda: shutil.rmtree(root, ignore_errors=True))
        objects = {}
        sources = {
            "def": "void rust_eh_personality(void) {}\n",
            "use": "void rust_eh_personality(void);\nvoid other(void) { rust_eh_personality(); }\n",
            "keep": "void keeper(void) {}\n",
        }
        for name, body in sources.items():
            src = root / f"{name}.c"
            obj = root / f"{name}.o"
            src.write_text(body)
            subprocess.check_call(["cc", "-c", "-o", str(obj), str(src)])
            objects[name] = obj
        original = objects["def"].read_bytes()
        if bitcode:
            payload = root / "lto.bin"
            payload.write_bytes(b"BC\xc0\xde" + b"rust_eh_personality\x00")
            stamped = root / "def-bitcode.o"
            subprocess.check_call([
                "objcopy", "--add-section", f".llvm.lto={payload}", str(objects["def"]), str(stamped),
            ], stderr=subprocess.DEVNULL)
            objects["def"] = stamped
            original = stamped.read_bytes()
        if suffix:
            self._share_personality_suffix(objects["def"])
            original = objects["def"].read_bytes()
        archive = root / "libzeus_visual.a"
        # The fake .llvm.lto payload is not real bitcode. ranlib's LLVM plugin
        # reports that once while it indexes the archive.
        ar_stderr = subprocess.DEVNULL if bitcode else None
        subprocess.check_call([
            "ar", "rcs", str(archive), str(objects["def"]), str(objects["use"]), str(objects["keep"]),
        ], stdout=ar_stderr, stderr=ar_stderr)
        return archive, original

    def _share_personality_suffix(self, obj):
        # Point the defining symbol at the tail of tail.rust_eh_personality.
        data = bytearray(obj.read_bytes())
        self.assertEqual(data[:4], b"\x7fELF")
        self.assertEqual(data[4], 2)
        endian = "little"

        def read(offset, size):
            return int.from_bytes(data[offset:offset + size], endian)

        def write(offset, value, size):
            data[offset:offset + size] = value.to_bytes(size, endian)

        e_shoff = read(40, 8)
        e_shentsize = read(58, 2)
        e_shnum = read(60, 2)
        symbol_at = None
        str_index = None
        old_tab = b""
        tab_off = tab_size = 0
        for index in range(e_shnum):
            base = e_shoff + index * e_shentsize
            if read(base + 4, 4) != 2:
                continue
            sym_off = read(base + 24, 8)
            sym_size = read(base + 32, 8)
            str_index = read(base + 40, 4)
            link = e_shoff + str_index * e_shentsize
            tab_off = read(link + 24, 8)
            tab_size = read(link + 32, 8)
            old_tab = bytes(data[tab_off:tab_off + tab_size])
            for number in range(sym_size // 24):
                at = sym_off + number * 24
                st_name = read(at, 4)
                end = old_tab.find(b"\x00", st_name)
                if old_tab[st_name:end] == b"rust_eh_personality":
                    symbol_at = at
                    break
            break
        self.assertIsNotNone(symbol_at)
        prefix = b"tail."
        addition = prefix + b"rust_eh_personality\x00"
        new_off = len(data)
        data.extend(old_tab + addition)
        suffix_at = len(old_tab) + len(prefix)
        link = e_shoff + str_index * e_shentsize
        write(link + 24, new_off, 8)
        write(link + 32, len(old_tab) + len(addition), 8)
        write(symbol_at, suffix_at, 4)
        obj.write_bytes(data)
        text = subprocess.check_output(["nm", "-g", str(obj)], text=True)
        self.assertIn(" T rust_eh_personality", text)

    def _shared_definition_member(self, archive):
        dest = archive.parent / "shared-definition"
        if dest.exists():
            shutil.rmtree(dest)
        dest.mkdir()
        subprocess.check_call(["ar", "x", str(archive)], cwd=dest)
        found = []
        for member in dest.iterdir():
            if not member.is_file() or member.name.startswith("__.SYMDEF"):
                continue
            text = subprocess.check_output(["nm", str(member)], text=True)
            if self._symbol_lines(text, "U", "rust_eh_personality") == 0:
                continue
            if self._symbol_lines(text, "T", "other") or self._symbol_lines(text, "T", "keeper"):
                continue
            if "keeper_long" in text:
                continue
            found.append(member)
        self.assertEqual(
            len(found), 1,
            [(path.name, subprocess.check_output(["nm", str(path)], text=True))
             for path in dest.iterdir() if path.is_file() and not path.name.startswith("__.SYMDEF")],
        )
        return found[0]

    def _object_bytes(self, source):
        root = Path(tempfile.mkdtemp(prefix="zeus-one-object-"))
        self.addCleanup(lambda: shutil.rmtree(root, ignore_errors=True))
        src = root / "one.c"
        obj = root / "one.o"
        src.write_text(source)
        subprocess.check_call(["cc", "-c", "-o", str(obj), str(src)])
        return obj.read_bytes()

    def _personality_module(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location(
            "rename_personality_object", REPO / "tools/rename-personality-object.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def _macho_personality_object(self):
        root = Path(tempfile.mkdtemp(prefix="zeus-macho-"))
        self.addCleanup(lambda: shutil.rmtree(root, ignore_errors=True))
        path = root / "personality.o"
        path.write_bytes(self._macho_object_bytes())
        return path

    def _macho_object_bytes(self):
        # Little-endian Mach-O 64. One defined external personality, one
        # undefined reference, one unrelated defined symbol, and an embedded
        # __LLVM,__bitcode section whose contents are the IR copy llvm-nm reads.
        text = b"\xc0\x03\x5f\xd6"
        bitcode = b"BC\xc0\xde" + b"_rust_eh_personality\x00"
        strings = b"\x00_rust_eh_personality\x00_keeper\x00"
        # nlist_64: strx, type, sect, desc, value
        defined = (1).to_bytes(4, "little") + bytes([0x0F, 1, 0, 0]) + (0).to_bytes(8, "little")
        undefined = (1).to_bytes(4, "little") + bytes([0x01, 0, 0, 0]) + (0).to_bytes(8, "little")
        keeper_at = strings.index(b"_keeper")
        keeper = keeper_at.to_bytes(4, "little") + bytes([0x0F, 1, 0, 0]) + (0).to_bytes(8, "little")
        symbols = defined + undefined + keeper
        header = 32
        # segment_command_64 is 72, two section_64 are 160, symtab is 24.
        sizeofcmds = 72 + 160 + 24
        content = header + sizeofcmds
        text_off = content
        bit_off = text_off + len(text)
        sym_off = bit_off + len(bitcode)
        str_off = sym_off + len(symbols)

        def section(sect, seg, addr, size, offset):
            blob = sect.encode().ljust(16, b"\x00")
            blob += seg.encode().ljust(16, b"\x00")
            blob += addr.to_bytes(8, "little")
            blob += size.to_bytes(8, "little")
            blob += offset.to_bytes(4, "little")
            blob += (2).to_bytes(4, "little")  # align 4
            blob += (0).to_bytes(4, "little")
            blob += (0).to_bytes(4, "little")
            blob += (0x80000400).to_bytes(4, "little")
            blob += (0).to_bytes(12, "little")
            return blob

        segment = (0x19).to_bytes(4, "little")
        segment += (72 + 160).to_bytes(4, "little")
        segment += b"\x00" * 16
        segment += (0).to_bytes(8, "little")
        segment += (len(text) + len(bitcode)).to_bytes(8, "little")
        segment += text_off.to_bytes(8, "little")
        segment += (len(text) + len(bitcode)).to_bytes(8, "little")
        segment += (7).to_bytes(4, "little")
        segment += (7).to_bytes(4, "little")
        segment += (2).to_bytes(4, "little")
        segment += (0).to_bytes(4, "little")
        segment += section("__text", "__TEXT", 0, len(text), text_off)
        segment += section("__bitcode", "__LLVM", len(text), len(bitcode), bit_off)
        symtab = (0x2).to_bytes(4, "little") + (24).to_bytes(4, "little")
        symtab += sym_off.to_bytes(4, "little") + (3).to_bytes(4, "little")
        symtab += str_off.to_bytes(4, "little") + len(strings).to_bytes(4, "little")
        # MH_CIGAM_64. arm64 macOS objects use this little-endian magic.
        mach_header = b"\xcf\xfa\xed\xfe"
        mach_header += (0x0100000C).to_bytes(4, "little")  # CPU_TYPE_ARM64
        mach_header += (0).to_bytes(4, "little")
        mach_header += (1).to_bytes(4, "little")  # MH_OBJECT
        mach_header += (2).to_bytes(4, "little")  # ncmds
        mach_header += sizeofcmds.to_bytes(4, "little")
        mach_header += (0).to_bytes(4, "little")
        mach_header += (0).to_bytes(4, "little")
        return mach_header + segment + symtab + text + bitcode + symbols + strings

    def _find_llvm_nm(self):
        found = shutil.which("llvm-nm")
        if found:
            return found
        for folder in ("/usr/lib/llvm-18/bin", "/usr/lib/llvm-20/bin", "/opt/homebrew/opt/llvm/bin"):
            candidate = Path(folder) / "llvm-nm"
            if candidate.is_file() and os.access(candidate, os.X_OK):
                return str(candidate)
        return None

    def _macho_symbols(self, data):
        self.assertEqual(data[:4], b"\xcf\xfa\xed\xfe")
        ncmds = int.from_bytes(data[16:20], "little")
        cursor = 32
        sym = None
        for _ in range(ncmds):
            cmd = int.from_bytes(data[cursor:cursor + 4], "little")
            cmdsize = int.from_bytes(data[cursor + 4:cursor + 8], "little")
            if cmd == 0x2:
                sym = {
                    "symoff": int.from_bytes(data[cursor + 8:cursor + 12], "little"),
                    "nsyms": int.from_bytes(data[cursor + 12:cursor + 16], "little"),
                    "stroff": int.from_bytes(data[cursor + 16:cursor + 20], "little"),
                    "strsize": int.from_bytes(data[cursor + 20:cursor + 24], "little"),
                }
            cursor += cmdsize
        self.assertIsNotNone(sym)
        table = data[sym["stroff"]:sym["stroff"] + sym["strsize"]]
        found = {}
        for number in range(sym["nsyms"]):
            at = sym["symoff"] + number * 16
            name_at = int.from_bytes(data[at:at + 4], "little")
            name = table[name_at:].split(b"\x00", 1)[0].decode()
            n_type = data[at + 4]
            found.setdefault(name, set()).add(n_type)
        return found

    def _macho_entries(self, data):
        self.assertEqual(data[:4], b"\xcf\xfa\xed\xfe")
        ncmds = int.from_bytes(data[16:20], "little")
        cursor = 32
        sym = None
        for _ in range(ncmds):
            cmd = int.from_bytes(data[cursor:cursor + 4], "little")
            cmdsize = int.from_bytes(data[cursor + 4:cursor + 8], "little")
            if cmd == 0x2:
                sym = {
                    "symoff": int.from_bytes(data[cursor + 8:cursor + 12], "little"),
                    "nsyms": int.from_bytes(data[cursor + 12:cursor + 16], "little"),
                    "stroff": int.from_bytes(data[cursor + 16:cursor + 20], "little"),
                    "strsize": int.from_bytes(data[cursor + 20:cursor + 24], "little"),
                }
            cursor += cmdsize
        self.assertIsNotNone(sym)
        table = data[sym["stroff"]:sym["stroff"] + sym["strsize"]]
        entries = []
        for number in range(sym["nsyms"]):
            at = sym["symoff"] + number * 16
            name_at = int.from_bytes(data[at:at + 4], "little")
            name = table[name_at:].split(b"\x00", 1)[0].decode()
            n_type = data[at + 4]
            n_sect = data[at + 5]
            n_value = int.from_bytes(data[at + 8:at + 16], "little")
            entries.append((name, n_type, n_sect, n_value))
        return entries

    def _c_sym(self, name):
        return f"_{name}" if sys.platform == "darwin" else name

    def _symbol_lines(self, text, kind, name):
        suffix = f" {kind} {self._c_sym(name)}"
        return sum(1 for line in text.splitlines() if line.endswith(suffix))

    def _hide_personality(self, archive, objcopy=None):
        tool = self._llvm_choice("redefine")
        tool.write_text(f"#!{sys.executable}\n" + (objcopy or self._OBJCOPY))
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
        if kind == "symdef":
            # llvm-ar on macOS: #1/12 and the name __.SYMDEF\0\0\0, then a
            # second index some ranlib builds name __.SYMDEF SORTED. Neither
            # body is an object. The bytes after the name are the index.
            archive = root / "libzeus_visual.a"
            index = b"\x20\x00\x00\x00" + b"\x00" * 32
            archive.write_bytes(self._bsd_archive([
                (b"__.SYMDEF\x00\x00\x00", index),
                (b"__.SYMDEF SORTED\x00\x00\x00\x00", index),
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
        self.assertIn(f"{tool} --remove-section=.llvmbc", built.objcopy_log)
        self.assertNotIn("--redefine-sym", built.objcopy_log)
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
        for rel in ("scripts/build-visual-lib.sh", "tools/find-llvm-objcopy.sh", "tools/find-llvm-nm.sh", "tools/hide-visual-personality.sh", "tools/rename-personality-object.py"):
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
        self._py(bin_dir, "xcrun", "raise SystemExit(1)\n")
        self._py(bin_dir, "brew", "raise SystemExit(1)\n")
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
    # Mac .a. Object inputs lose the named sections; the personality symbol
    # is cleared by rename-personality-object.py, not by this objcopy.
    _OBJCOPY = """
import os, pathlib, subprocess, sys
with open(os.environ["LLVM_OBJCOPY_LOG"], "a") as handle:
    handle.write(" ".join(sys.argv) + "\\n")
if "--remove-section" not in " ".join(sys.argv):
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

    # Copies every input unchanged. This is the Mac failure mode where
    # llvm-objcopy exits 0 and the defining symbol is still the old name.
    _OBJCOPY_NOOP = r"""
import os, pathlib, sys
with open(os.environ["LLVM_OBJCOPY_LOG"], "a") as handle:
    handle.write(" ".join(sys.argv) + "\n")
if "--remove-section" not in " ".join(sys.argv):
    raise SystemExit(2)
paths = [arg for arg in sys.argv[1:] if not arg.startswith("-") and "=" not in arg]
source = pathlib.Path(paths[0])
dest = pathlib.Path(paths[1]) if len(paths) > 1 else source
if source != dest:
    dest.write_bytes(source.read_bytes())
raise SystemExit(0)
"""

    # Copies with the system objcopy but ignores --remove-section, so an
    # embedded bitcode section stays until the member rewriter clears it.
    _OBJCOPY_KEEP_BITCODE = r"""
import os, pathlib, subprocess, sys
args = []
skip = False
for arg in sys.argv[1:]:
    if skip:
        skip = False
        continue
    if arg == "--remove-section" or arg.startswith("--remove-section="):
        if arg == "--remove-section":
            skip = True
        continue
    args.append(arg)
with open(os.environ["LLVM_OBJCOPY_LOG"], "a") as handle:
    handle.write(" ".join(sys.argv) + "\n")
if "--remove-section" not in " ".join(sys.argv):
    raise SystemExit(2)
paths = [arg for arg in args if not arg.startswith("-") and "=" not in arg]
source = pathlib.Path(paths[0])
header = source.read_bytes()[:8]
if header.startswith(b"!<arch>\n") or header.startswith(b"!<thin>\n"):
    if len(paths) > 1 and paths[0] != paths[1]:
        pathlib.Path(paths[1]).write_bytes(source.read_bytes())
    raise SystemExit(0)
subprocess.check_call(["/usr/bin/objcopy", *args], stderr=subprocess.DEVNULL)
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
