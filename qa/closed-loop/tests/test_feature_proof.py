"""Fail-closed checks for the Canopy and HeyClicky feature-proof lane."""

import json
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
import importlib.util

SPEC = importlib.util.spec_from_file_location("feature_proof", ROOT / "qa/feature-proof/runner.py")
runner = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(runner)


def passing_payloads():
    groups = {"canopy": [], "heyclicky": []}
    for case_id in runner.LINUX_CASES:
        surface = case_id.split(".", 1)[0]
        groups[surface].append({"id": case_id, "ok": True, "evidence": "measured"})
    return {
        surface: {"surface": surface, "ok": True, "cases": cases}
        for surface, cases in groups.items()
    }


class FeatureProofTests(unittest.TestCase):
    def test_earbuds_part_is_declared_once(self):
        found = []
        for path in (ROOT / "Sources/ZeusCore").rglob("*.swift"):
            for line in path.read_text(encoding="utf-8").splitlines():
                if re.match(r"public enum EarbudsPart\b", line):
                    found.append(str(path.relative_to(ROOT)))
        self.assertEqual(found, ["Sources/ZeusCore/Earbuds/EarbudsBattery.swift"])

    def test_a_pass_without_evidence_is_rejected(self):
        payloads = passing_payloads()
        payloads["canopy"]["cases"][0]["evidence"] = "  "
        rows, problems = runner.judge(payloads, {"canopy": 0, "heyclicky": 0}, notch_wired_now=False)
        self.assertTrue(any("no evidence" in problem for problem in problems))
        failed = [row for row in rows if row["status"] == "fail"]
        self.assertTrue(failed)
        self.assertNotIn("pass", {row["status"] for row in failed})

    def test_a_pending_mac_case_cannot_be_certified(self):
        payloads = passing_payloads()
        payloads["canopy"]["cases"].append({
            "id": "canopy.notch.pixels", "ok": True, "evidence": "pixels looked fine",
        })
        _rows, problems = runner.judge(payloads, {"canopy": 0, "heyclicky": 0}, notch_wired_now=False)
        self.assertTrue(any("held-out" in problem for problem in problems))

    def test_the_digest_is_the_full_sha256_of_the_canonical_body(self):
        rows, problems = runner.judge(passing_payloads(), {"canopy": 0, "heyclicky": 0}, notch_wired_now=False)
        self.assertEqual(problems, [])
        body = {"schema": 1, "tip": "a" * 40, "tree": "b" * 40, "rows": rows}
        document = runner.lock(body)
        self.assertEqual(len(document["digest"]), 64)
        self.assertNotEqual(len(document["digest"]), 16)
        self.assertTrue(runner.verify(document))
        short = dict(document)
        short["digest"] = document["digest"][:16]
        self.assertFalse(runner.verify(short))
        tampered = json.loads(json.dumps(document))
        tampered["rows"][0]["status"] = "pending-mac"
        self.assertFalse(runner.verify(tampered))

    def test_an_existing_output_directory_is_refused(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(runner.ProofError) as caught:
                runner.ensure_new_output(Path(directory))
        self.assertEqual(caught.exception.code, 2)

    def test_canopy_notch_proof_exits_pending(self):
        completed = subprocess.run(
            ["bash", str(ROOT / "scripts/canopy-notch-proof.sh")],
            cwd=ROOT, capture_output=True, text=True,
        )
        # Exit 2: the TopBar call exists, and this script still accepts no pixel receipt.
        self.assertEqual(completed.returncode, 2, completed.stdout + completed.stderr)
        self.assertNotEqual(completed.returncode, 0)
        self.assertIn("No pixel receipt", completed.stderr)
        self.assertTrue(runner.notch_wired(ROOT))
        rows, problems = runner.judge(
            passing_payloads(), {"canopy": 0, "heyclicky": 0}, notch_wired_now=True
        )
        self.assertEqual(problems, [])
        pixels = next(row for row in rows if row["id"] == "canopy.notch.pixels")
        self.assertEqual(pixels["status"], "pending-mac")
        self.assertIn("not a pass", pixels["evidence"])

    def test_tasks_name_every_linux_case(self):
        text = (ROOT / "qa/feature-proof/tasks.md").read_text(encoding="utf-8")
        for case_id in runner.LINUX_CASES:
            self.assertIn(case_id, text)
        for case_id, _surface, _evidence in runner.PENDING_MAC:
            self.assertIn(case_id, text)

    def test_heyclicky_twin_compiles_pointer_guide_plan(self):
        sources = runner.TWINS["heyclicky"]
        required = [
            "Sources/ZeusCore/Pointing/PointingSession.swift",
            "Sources/ZeusCore/Pointing/PointerGuidePlan.swift",
            "Sources/ZeusCore/Present/CompanionMotion.swift",
            "Sources/ZeusCore/Present/CompanionMotionBox.swift",
            "Sources/ZeusCore/Present/CompanionPointing.swift",
            "Sources/ZeusCore/Present/CoordinateMapper.swift",
            "Sources/ZeusCore/BuddyVisibility.swift",
        ]
        for path in required:
            self.assertIn(path, sources)
            self.assertTrue((ROOT / path).is_file(), path)
        self.assertEqual(runner.LINUX_COREGRAPHICS_SOURCE, "@_exported import Foundation\n")
        self.assertNotIn("CGContext", runner.LINUX_COREGRAPHICS_SOURCE)

    def test_speak_hooks_are_main_actor_isolated(self):
        hooks = {
            "Sources/ZeusCore/Home/HomeWidgets.swift": ("speakHome", "speakStyles"),
            "Sources/ZeusCore/Sound/SoundCatalog.swift": ("speakCues",),
            "Sources/ZeusCore/TopBar/HaloKit.swift": ("speakLight",),
            "Sources/ZeusCore/TopBar/SystemHUD.swift": ("speakLights",),
            "Sources/ZeusCore/TopBar/TopBarLayout.swift": ("liveTitles", "speakTabs"),
        }
        for path, names in hooks.items():
            text = (ROOT / path).read_text(encoding="utf-8")
            for name in names:
                self.assertIn(f"@MainActor public static var {name}:", text)
                self.assertNotIn(f"nonisolated(unsafe) public static var {name}:", text)

    def test_app_speak_hook_statics_are_main_actor(self):
        # Stored speak/live hooks under Sources/Zeus are the same #MutableGlobalVariable
        # class as the seven ZeusCore hooks. A @MainActor type already isolates its statics.
        type_re = re.compile(
            r"^(?:(?:public|private|fileprivate|internal|open|final)\s+)*(?:struct|class|enum|extension|actor)\s+\w+\b"
        )
        missed = []
        annotated = 0
        named = 0
        for path in (ROOT / "Sources/Zeus").rglob("*.swift"):
            lines = path.read_text(encoding="utf-8").splitlines()
            depth = 0
            stack = []
            for index, line in enumerate(lines):
                stripped = line.strip()
                code = re.sub(r"//.*", "", line)
                is_type = type_re.match(stripped) if not stripped.startswith("//") else None
                if is_type and ((not stack and depth == 0) or (stack and depth == stack[-1][0] + 1)):
                    isolated = "@MainActor" in line
                    if not isolated:
                        for earlier in range(index - 1, -1, -1):
                            token = lines[earlier].strip()
                            if token.startswith("@MainActor"):
                                isolated = True
                                break
                            if token and not token.startswith(("//", "@", "#")):
                                break
                    stack.append([depth, isolated])
                if "static var " in stripped and not stripped.startswith("//"):
                    head = stripped.split("{", 1)[0]
                    stored = "=" in head
                    if stored and stripped.startswith("@MainActor"):
                        annotated += 1
                    if stored and re.search(r"\bstatic var (?:speak|live)\w*\b", stripped):
                        named += 1
                        on_type = bool(stack) and stack[-1][1]
                        if not stripped.startswith("@MainActor") and not on_type:
                            missed.append(f"{path.relative_to(ROOT)}:{index + 1}: {stripped}")
                depth += code.count("{") - code.count("}")
                while stack and depth <= stack[-1][0]:
                    stack.pop()
        self.assertEqual(missed, [])
        self.assertGreaterEqual(named, 400)
        self.assertGreaterEqual(annotated, 619)


if __name__ == "__main__":
    unittest.main()
