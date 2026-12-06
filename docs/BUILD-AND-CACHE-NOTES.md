# Build, Test, and Layer-Caching Notes

Reusable bottleneck diagnostics, verified measurements, and cache-invalidation rules for `Zeus-native`.

## Verified Before / After Measurements (Linux x86_64 devbox, Python 3.12)

| Workload | Before | After | Speedup | Root Cause Fixed |
|---|---:|---:|---:|---|
| `qa/closed-loop/tests/test_gate.py` (50 tests) | ~450 s | 31.90 s | ~14.1x | Built immutable fixture + read-only `0o444` portable packages + `frozen_policy` once in `setUpClass()`, hardlinking read-only trees in `setUp()`. |
| `qa/closed-loop/tests/test_source_lint.py` (139 tests) | 59.98 s | 9.81 s | 6.1x | Single-pass settings card/page scan (35.30 s -> 0.02 s), `"//" not in line` fast path in `strip_trailing_comment`, read-only `ROOT` file cache (never temp dirs), file-level regex pre-filters. |
| `qa/closed-loop/tests/test_contracts.py` (54 tests) | 32.97 s | 6.16 s | 5.4x | Parent-directory resolve cache (skipping 3,903 redundant `Path.resolve()` calls while preserving symlinked-parent exclusion); parallel SHA-256 over real file bytes; single-pass `validate_map`/`validate_registry`/`case_passed` caches. |
| Full `closed-loop-selftests` (all 34 files, 518 tests) | ~570 s | 58.59 s | ~9.7x | Combined `contracts.py`, `gate.py`, `native_evidence.py`, `test_gate.py`, and `test_source_lint.py` wins with zero weakened assertions. |
| `gate.evaluate()` single call | 9.77 s | 0.57 s | 17.1x | `native.case_index()` O(1) Counter lookup (eliminated O(N^2) scan over 1,636 cases), single-pass `validation-manifest.json` + `@Test` declaration cache, `os.walk` pruning `.build`/`.swiftpm`, shared `load_policy()`. |
| `scripts/build-visual-lib.sh` (unchanged Rust inputs) | full `cargo` + `cp` + `llvm-objcopy` + downstream Swift relink | <0.1 s, 0 mtime mutation | >100x on no-op | Deterministic pre-build SHA-256 stamp (`Sources/CZeusVisual/lib/.zeus-visual.stamp`) skips rebuild and leaves `libzeus_visual.a` mtime intact. |

## Layer-Caching Architecture (`.github/workflows/build.yml`)

Layers are ordered from slowest-changing to fastest-changing so small Swift edits never invalidate expensive lower layers:

1. **Rust / `libzeus_visual.a` layer** (`app` job):
   - Caches `~/.cargo/registry/index`, `~/.cargo/registry/cache`, `~/.cargo/git/db`, `crates/zeus-visual/target`, and `Sources/CZeusVisual/lib`.
   - Primary key prefixes `hashFiles('crates/zeus-visual/Cargo.lock')` before hashing `crates/zeus-visual/Cargo.toml`, `crates/zeus-visual/src/**`, `tools/hide-visual-personality.sh`, `tools/rename-personality-object.py`, and `scripts/build-visual-lib.sh`, so `restore-keys` falls back cleanly on `Cargo.lock` edits.
   - `scripts/build-visual-lib.sh` hashes `uname -sm`, `rustc -vV`, `Cargo.toml`, `Cargo.lock`, the script/tool inputs, and sorted `crates/zeus-visual/src/**/*.rs` into `Sources/CZeusVisual/lib/.zeus-visual.stamp`. It clears the stamp before `cargo build`, captures `BUILD_STAMP` prior to compiling (no post-build TOCTOU), and writes the stamp only after `hide-visual-personality.sh` succeeds. Set `ZEUS_VISUAL_FORCE_REBUILD=1` to bypass the stamp.
2. **SwiftPM package download cache** (`app` and `feature-map` jobs):
   - Caches `~/Library/Caches/org.swift.swiftpm` keyed on `Package.resolved` with OS/arch prefix fallback.
3. **SwiftPM incremental `.build` layer** (`app` and `feature-map` jobs):
   - Caches `.build` separately. The primary key is `Package.swift`, `Package.resolved`, the source and test hashes used by the app job, and the Xcode 26.3 / OS / arch prefix. `restore-keys` fall back to the same package manifest, then to that prefix, so a source edit can reuse a previous compile of unchanged files.
4. **Portable-core incremental scratch layer** (`feature-map` job):
   - Caches `~/Library/Caches/zeus-portable-scratch` keyed on `qa/portable-core/prepare.py` + `github.sha` with `prepare.py`-hash fallback.
   - `qa/closed-loop/run.py` honors `ZEUS_PORTABLE_SCRATCH_ROOT` only when the resolved group scratch path neither sits inside nor encloses `ROOT` or `output`, passing `--scratch-path <scratch>/<group>` to `swift test --package-path <package>`. The generated portable package tree and `validation-manifest.json` remain untouched and strictly verified.
   - Full-mode feature-map passes `--native-timeout 3600` and `--jobs 4`. Portable checks keep the 1800s `--timeout`. The feature-map job limit is 180 minutes. The hosted app job already passes `--timeout 3600` for the Core module. On `f808aa66` that module passed in 1544.14s ([run 47654838223](https://github.com/mysticalsin/Zeus-native/actions/runs/47654838223)); the same run's feature-map job blocked every native check because the compiler barrier could not link `zeus_visual` after 685.557s. This timeout does not build `libzeus_visual.a`. Unimplemented device obligations still fail the gate.

## SwiftPM Module-Boundary Rules

- **No nested target paths**: SwiftPM rejects nested target directories even when listed in `exclude:`. Separate targets must live as sibling directories under `Sources/`.
- **`ZeusWhisperKit` isolation (`Sources/ZeusWhisperKit/`)**: Isolates `WhisperKitEngine`, `WhisperKitEngineError`, and `HubModelDownloader` behind their own target depending on `ZeusCore` + `WhisperKit` (`argmax-oss-swift`). Editing ordinary `Sources/Zeus/` UI or controller files no longer forces Swift to re-import the WhisperKit / CoreML / Hub module graph in every `Zeus` compilation unit.
- **Future candidate (`ZeusPresentCatalog` / data-driven consolidation)**: The 587 `*Draw.swift` files in `Sources/ZeusCore/Present/` (~80.6k LOC, ~50% of `ZeusCore`) have zero references from the rest of `ZeusCore` and only 13 callers in `Sources/Zeus/`. Consolidating or extracting them removes ~50% of `ZeusCore` compile work on every core edit.

## Invariants That Must Never Be Weakened for Speed

- **Never stat-cache mutable source hashes**: `contracts.source_snapshot()` hashes real file bytes on every call. `contracts.declared_tests()` keeps `path` in its bounded LRU version key for writable files (preserving `DeclaredTestCacheTests`) and only shares cross-path inode entries for strictly read-only files (`st_mode & 0o222 == 0`). In `test_source_lint.py`, `_read_text()` and `code_lines()` cache only immutable repository paths under `ROOT` and always read temp directories directly from disk.
- **Hardlinked test fixtures must be read-only (`0o444`)**: In `test_gate.py`, shared pre-prepared portable packages are `chmod 0o444` so any test mutating a manifest or source file must unlink/replace its own copy and can never corrupt the class-level template.
- **Lossless state keys in `VoiceKeyWalkTests.swift`**: `KeyBitSet` (`lo`/`hi: UInt64` for keycodes `< 128` + `extra: Set<UInt16>?` overflow) and `WakeBitSet` (64-bit mask for unique wake deltas `-1...62` + `pastCount: UInt8` for clamped `-2` multiplicity + `extra: [Int]?` overflow) eliminate per-transition heap allocations while remaining 100% isomorphic to the original `Set<UInt16>` and `[Int]` state keys.
- **Keep `qa/portable-core/prepare.py` in sync with `*Box.swift` splits**: Whenever a `ZeusCore` file extracts a `*Box.swift` helper, add the `*Box.swift` file to every `prepare.py` group (`GROUPS` and `DARWIN_GROUPS`) that includes the caller.
