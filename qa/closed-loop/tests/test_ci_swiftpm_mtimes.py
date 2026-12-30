"""Tests for SHA-256-verified SwiftPM mtime restoration used by CI incremental caches."""
from __future__ import annotations

import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("ci_swiftpm_mtimes", REPO / "scripts/ci-swiftpm-mtimes.py")
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


class SwiftPMMtimeCacheTests(unittest.TestCase):
    def _init_repo(self, root: Path) -> None:
        subprocess.run(["git", "init", "-q"], cwd=root, check=True)
        subprocess.run(["git", "config", "user.email", "test@example.com"], cwd=root, check=True)
        subprocess.run(["git", "config", "user.name", "Test"], cwd=root, check=True)
        (root / "Sources/ZeusCore").mkdir(parents=True)
        (root / "Tests/ZeusCoreTests").mkdir(parents=True)
        (root / "Package.swift").write_text("// swift-tools-version: 6.0\n")
        (root / "Sources/ZeusCore/A.swift").write_text("public let a = 1\n")
        (root / "Sources/ZeusCore/B.swift").write_text("public let b = 2\n")
        (root / "Tests/ZeusCoreTests/ATests.swift").write_text("let t = 1\n")
        subprocess.run(["git", "add", "."], cwd=root, check=True)
        subprocess.run(["git", "-c", "commit.gpgsign=false", "commit", "-q", "-m", "init"], cwd=root, check=True)

    def test_restore_applies_cached_mtime_only_when_sha256_matches(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "repo"
            repo.mkdir()
            self._init_repo(repo)
            old_ns = 1_700_000_000_123_456_000
            for rel in ("Package.swift", "Sources/ZeusCore/A.swift", "Sources/ZeusCore/B.swift", "Tests/ZeusCoreTests/ATests.swift"):
                os.utime(repo / rel, ns=(old_ns, old_ns))

            manifest = repo / ".build/.zeus-source-mtimes.json"
            saved = MOD.save_manifest(repo, manifest)
            self.assertEqual(saved["recorded"], 4)

            # Simulate a fresh CI checkout stamping newer mtimes onto every file,
            # while modifying B.swift by one byte.
            new_ns = 1_760_000_000_000_000_000
            (repo / "Sources/ZeusCore/B.swift").write_text("public let b = 3\n")
            for rel in ("Package.swift", "Sources/ZeusCore/A.swift", "Sources/ZeusCore/B.swift", "Tests/ZeusCoreTests/ATests.swift"):
                os.utime(repo / rel, ns=(new_ns, new_ns))

            stats = MOD.restore_manifest(repo, manifest)
            self.assertEqual(stats["restored"], 3)
            self.assertEqual(stats["changed_or_new"], 1)
            self.assertEqual((repo / "Package.swift").stat().st_mtime_ns, old_ns)
            self.assertEqual((repo / "Sources/ZeusCore/A.swift").stat().st_mtime_ns, old_ns)
            self.assertEqual((repo / "Tests/ZeusCoreTests/ATests.swift").stat().st_mtime_ns, old_ns)
            # Modified file MUST keep its newer checkout timestamp so llbuild recompiles it.
            self.assertEqual((repo / "Sources/ZeusCore/B.swift").stat().st_mtime_ns, new_ns)

    def test_missing_or_corrupt_manifest_is_a_clean_cold_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "repo"
            repo.mkdir()
            self._init_repo(repo)
            missing = repo / ".build/.zeus-source-mtimes.json"
            stats = MOD.restore_manifest(repo, missing)
            self.assertEqual(stats.get("missing_manifest"), 1)
            missing.parent.mkdir(parents=True)
            missing.write_text("{broken json")
            stats2 = MOD.restore_manifest(repo, missing)
            self.assertEqual(stats2.get("invalid_manifest"), 1)


if __name__ == "__main__":
    unittest.main()
