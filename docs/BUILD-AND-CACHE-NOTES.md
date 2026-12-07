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

1. **Rust / `libzeus_visual.a` layer** (`app` and `feature-map` jobs):
   - Caches `~/.cargo/registry/index`, `~/.cargo/registry/cache`, `~/.cargo/git/db`, `crates/zeus-visual/target`, and `Sources/CZeusVisual/lib`.
   - Primary key prefixes `hashFiles('crates/zeus-visual/Cargo.lock')` before hashing `crates/zeus-visual/Cargo.toml`, `crates/zeus-visual/src/**`, `tools/hide-visual-personality.sh`, `tools/rename-personality-object.py`, and `scripts/build-visual-lib.sh`, so `restore-keys` falls back cleanly on `Cargo.lock` edits.
   - `scripts/build-visual-lib.sh` hashes `uname -sm`, `rustc -vV`, `Cargo.toml`, `Cargo.lock`, the script/tool inputs, and sorted `crates/zeus-visual/src/**/*.rs` into `Sources/CZeusVisual/lib/.zeus-visual.stamp`. It clears the stamp before `cargo build`, captures `BUILD_STAMP` prior to compiling (no post-build TOCTOU), and writes the stamp only after `hide-visual-personality.sh` succeeds. Set `ZEUS_VISUAL_FORCE_REBUILD=1` to bypass the stamp.
2. **SwiftPM package download cache** (`app` and `feature-map` jobs):
   - Caches `~/Library/Caches/org.swift.swiftpm` keyed on `Package.resolved` with OS/arch prefix fallback.
3. **SwiftPM incremental `.build` layer** (`app` and `feature-map` jobs):
   - Caches `.build` separately. The primary key is `Package.swift`, `Package.resolved`, the source and test hashes used by the app job, and the Xcode 26.3 / OS / arch prefix. `restore-keys` fall back to the same package manifest, then to that prefix, so a source edit can reuse a previous compile of unchanged files.
4. **Portable-core incremental scratch layer (`feature-map` job)**:
   - On PRs (`ZEUS_FEATURE_MODE == 'development'`), `feature-map` skips the Rust, visual-lib, SwiftPM package, and `.build` caches (`if: env.ZEUS_FEATURE_MODE == 'full'`). Previously restoring/saving `.build` untouched on PRs wasted ~134 s and poisoned the shared exact-key `.build` cache before the `app` job finished.
   - The `zeus-portable-scratch` cache had 0/39 hits on fresh temporary directories while costing ~128 s in tar/untar; `run.py` retains `ZEUS_PORTABLE_SCRATCH_ROOT` support for local runs, while `development` mode now runs independent portable/Python checks concurrently (`ThreadPoolExecutor`, up to 3 workers) preserving exact map order.
   - Full-mode `feature-map` passes `--native-timeout 3600` and `--jobs 4` and builds the visual staticlib + native caches before running `run.py`.
5. **Unified `--build-tests` flag across `app` build / test / preview bundle**:
   - `app`'s `Native build` step runs `swift build --build-tests --jobs 4` (verified by `gate.py compiler-log`), matching `native.py`'s `compile_native()` invocation so `compile_native` is an incremental no-op instead of recompiling 347 `FluidAudio` files.
   - `Bundle local preview` passes `ZEUS_BUNDLE_BUILD_TESTS=1` (honored by `scripts/bundle.sh` ONLY when `CONFIG=debug` and `RELEASE=0`), preventing a third dependency recompile while `bundle.sh` continues excluding `*Tests.bundle` from `Zeus.app`.
   - `Cache SwiftPM incremental build layer` splits `restore-keys` into `Package.resolved` -> `Sources/ZeusCore/** + ZeusFling + ZeusObjCGuard + ZeusWhisperKit + Rust` -> `Sources/**` -> `Tests/**`, and caches `crates/zeus-utils/target` alongside `crates/zeus-visual/target`.

## Wave 1 Profiling Breakdown (Hosted `macos-15` Run `47739377491`, 88.1 min `app` baseline)

| Component | Baseline | Root Cause Fixed |
|---|---:|---|
| `VoiceKeyWalkTests` (8.02M states / 105.9M moves) | 1,808.9 s (30.1 m) | Replaced heap `Set<UInt16>` in `ShortcutState` & `TileKeyMatcher` with stack-only `KeyCodeBitSet`; zero-alloc `KeyFacts`/`VoiceKeyMachine`/`TalkKeyPair`; stack-only `WakeSet`, packed SplitMix64 `FastStateHasher`, concrete `IntHashSet`, empty-wait fast-forward in `restCheck`, reused `[Move]` buffer, 8 s warmup + `.default` QoS. |
| Redundant Python validation in `native.py`/`run.py`/`native_app_host.py` | 795.4 s (13.3 m) | Pre-validated `native_build`, `native_discovery`, and AppKit host provenance once before the 119-partition loop; cached compiled selector regexes and scoped per-call file `@Test` parses; used O(1) `case_index()` in `native.py` & `native_evidence.py`. |
| Triple SwiftPM build + `feature-map` cache poisoning | ~15–20 m across `app` + `feature-map` | Unified `--build-tests --jobs 4`, gated `feature-map` native caches on `full` mode, removed 0%-hit portable scratch cache, parallelized `development` mode checks. |
| 3 long `ZeusAppTests` sleeps (`FlingSecurityTests`, `ExplanationControllerTests`, `MascotMotionTests`) | ~45 s | Test-only `FlingTestHooks.handshakeTimeoutSeconds`, injectable `ExplanationController` `saveDebounce`, and same-duration probe expiry in `MascotMotionTests`. |

## SwiftPM Module-Boundary Rules

- **No nested target paths**: SwiftPM rejects nested target directories even when listed in `exclude:`. Separate targets must live as sibling directories under `Sources/`.
- **`ZeusWhisperKit` isolation (`Sources/ZeusWhisperKit/`)**: Isolates `WhisperKitEngine`, `WhisperKitEngineError`, and `HubModelDownloader` behind their own target depending on `ZeusCore` + `WhisperKit` (`argmax-oss-swift`). Editing ordinary `Sources/Zeus/` UI or controller files no longer forces Swift to re-import the WhisperKit / CoreML / Hub module graph in every `Zeus` compilation unit.
- **Future candidate (`ZeusPresentCatalog` / data-driven consolidation)**: The 587 `*Draw.swift` files in `Sources/ZeusCore/Present/` (~80.6k LOC, ~50% of `ZeusCore`) have zero references from the rest of `ZeusCore` and only 13 callers in `Sources/Zeus/`. Consolidating or extracting them removes ~50% of `ZeusCore` compile work on every core edit.

## Invariants That Must Never Be Weakened for Speed

- **Never stat-cache mutable source hashes**: `contracts.source_snapshot()` hashes real file bytes on every call. `contracts.declared_tests()` keeps `path` in its bounded LRU version key for writable files (preserving `DeclaredTestCacheTests`) and only shares cross-path inode entries for strictly read-only files (`st_mode & 0o222 == 0`). In `test_source_lint.py`, `_read_text()` and `code_lines()` cache only immutable repository paths under `ROOT` and always read temp directories directly from disk. In `native_evidence.py`, `_file_cache` is strictly scoped to a single validation call and never persisted across calls.
- **Hardlinked test fixtures must be read-only (`0o444`)**: In `test_gate.py`, shared pre-prepared portable packages are `chmod 0o444` so any test mutating a manifest or source file must unlink/replace its own copy and can never corrupt the class-level template.
- **Lossless state keys in `VoiceKeyWalkTests.swift` and `ShortcutState`**: `KeyCodeBitSet` (`lo`/`hi: UInt64` for keycodes `< 128` + canonical nil-when-empty `extra: Set<UInt16>?`), `WakeSet` (inline 4-slot set + canonical nil-when-empty overflow), `FastStateHasher` (lossless SplitMix64 encoding of every field of the search key), and `IntHashSet` (lossless `hasZero` handling) eliminate per-move heap allocations while remaining 100% isomorphic to the original state graph and preserving all 8,022,974 states and 105,896,554 moves.
- **Keep `qa/portable-core/prepare.py` in sync with `*Box.swift` splits**: Whenever a `ZeusCore` file extracts a `*Box.swift` helper, add the `*Box.swift` file to every `prepare.py` group (`GROUPS` and `DARWIN_GROUPS`) that includes the caller.
