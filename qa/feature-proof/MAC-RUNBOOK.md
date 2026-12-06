# Toto Mac runbook

Run this on a logged-in Mac. Do not set `CI` or `GITHUB_ACTIONS`. Do not script
a permission dialog. Do not install over the copy of Zeus the person already uses.
Build into a scratch directory and keep the previous app until this run is done.

The pull request body has a lock: `tip`, `tree`, and `digest`. The tip and the
tree must match this checkout. The digest matches only when the row text matches
too. A different Mac path must not change the row text.

## 1. Check out the locked tip

```sh
git fetch origin cursor/e2e-feature-proof-ae47
git checkout --detach <tip from the pull request>
git status --porcelain
git rev-parse HEAD
git rev-parse 'HEAD^{tree}'
```

`git status --porcelain` prints nothing. `HEAD` equals the tip. `HEAD^{tree}` equals the tree.

## 2. Decision twins

Swift 6.2 is required (`swiftc` on `PATH`).

```sh
bash qa/feature-proof/run.sh --output "$HOME/AI-Brain-build/zeus-feature-proof/run-$(date +%Y%m%d-%H%M%S)"
```

Expect exit 0. The printed tip and tree match step 1. Fifteen rows are `pass`.
Six rows are `pending-mac`. Four rows are `not-executed`. Exit 0 does not pass
the pending rows. The `canopy.notch.pixels` evidence says a notch call exists and
this lane still has no pixel receipt, so that row is not a pass.

If the tree is dirty, the command exits 2 and writes nothing. Do not delete
files to force a second story for the same tip. Commit the real change, then run
once on that new tip.

## 3. Canopy notch pixels

```sh
bash scripts/canopy-notch-proof.sh
```

Expect exit 2. `Sources/Zeus/TopBar/CanopyNotchOffer.swift` calls `CanopySlot.offer`,
and the script still accepts no pixel receipt. Exit 2 is not a pass. Exit 3 would
mean the call disappeared. Do not grant Bluetooth for this step. The decision proof
in step 2 already ran without a radio.

## 4. HeyClicky device receipt

Build an app in the scratch tree. This does not replace an installed Zeus.

```sh
SCRATCH="$HOME/AI-Brain-build/zeus-feature-proof/app-$(git rev-parse --short=12 HEAD)"
git worktree add "$SCRATCH" HEAD
cd "$SCRATCH"
ZEUS_POINTING_SYMBOLS=1 bash scripts/bundle.sh
```

`ZEUS_POINTING_SYMBOLS=1` is still `swift build -c release`. It adds `-g`, skips
`strip -x`, and writes `build/Zeus.app.dSYM` beside the app, not inside it.
If `--pointing-selftest` still aborts, the trap names the real function instead
of the nearest export (`LiveLockSpace`). Symbolicate a raw address with:

```sh
atos -o build/Zeus.app.dSYM/Contents/Resources/DWARF/Zeus -arch arm64 -l <slide> <address>
```

`<slide>` is the runtime load address of the Zeus image minus the dSYM's
preferred load address (`otool -l` segment `__TEXT` vmaddr). A plain
`bash scripts/bundle.sh` still strips, and that report cannot name the function.

`scripts/bundle.sh` writes `build/Zeus.app` in that worktree. Before it compiles
the app it runs `scripts/build-visual-lib.sh`. That script builds
`crates/zeus-visual` with `cargo build --release`, copies `libzeus_visual.a`
into `Sources/CZeusVisual/lib`, and runs `tools/hide-visual-personality.sh` on
that archive. The `lib` directory is gitignored, so a new worktree has no
archive until this step writes it. When `cargo` is absent, the script installs
a minimal stable Rust toolchain the same way the macOS app job does. That job
runs this script before its own Swift build.

The rename needs `llvm-objcopy`. `tools/find-llvm-objcopy.sh` checks the
Homebrew `llvm` formula, the rustc sysroot, `PATH`, and `xcrun`. Homebrew's
`llvm` formula is keg-only. Install it with `brew install llvm`. The binary
stays at `$(brew --prefix llvm)/bin/llvm-objcopy` (also
`/opt/homebrew/opt/llvm/bin/llvm-objcopy` and
`/usr/local/opt/llvm/bin/llvm-objcopy`). A Homebrew `rust` install such as
rustc 1.96.0 ships `cargo` and `rustc`. `rustup component add llvm-tools` runs
when `rustup` is already on `PATH` and the four lookups missed. If the tool is
still missing, the script prints those paths and exits before `swift build`.

The symbol scan uses `llvm-nm` from the same prefix as that `llvm-objcopy`
(`$(brew --prefix llvm)/bin/llvm-nm`,
`/opt/homebrew/opt/llvm/bin/llvm-nm`, and
`/usr/local/opt/llvm/bin/llvm-nm`), then the rustc sysroot, `PATH`, and
`xcrun`. `nm` is used only when those miss. Apple `nm` stops on Homebrew
rustc 1.96 / LLVM 22.1.6 objects with `Unknown attribute kind (105)`. When
`llvm-objcopy` already resolves from the Homebrew `llvm` keg, `llvm-nm` is
beside it. Do not run `brew install llvm` again for that scan.

The share runs on each object in the archive, then rebuilds
`libzeus_visual.a`. ld64 compact unwind encodes at most three personality
routines. A second global name for the visual copy is a fourth, beside
FluidAudio's `_rust_eh_personality`, `___objc_personality_v0`, and
`___gxx_personality_v0`, and the product link stops before `Zeus.app`. The
script drops the visual definition and leaves every reference undefined
under `_rust_eh_personality`, so FluidAudio's definition is the one Rust
personality. `llvm-objcopy` on the archive file can exit 0 while `llvm-nm`
still shows `T _rust_eh_personality`. A dashed address
(`---------------- T _rust_eh_personality`) is the embedded
`__LLVM,__bitcode` copy. The script removes that section so the bitcode
cannot put the definition back, then clears a native definition that
remains. macOS `llvm-ar` puts the symbol index first, as a BSD `#1/N` member
named `__.SYMDEF` (or `__.SYMDEF SORTED`). That member is not an object.
Rewriting it made `llvm-nm` say `The file was not recognized as a valid
object file` on `out/m000001.o` and stopped the share. The script skips the
index and `ar s` rebuilds it. A thin archive is rewritten as a normal
archive. A universal archive is split with `llvm-lipo` beside
`llvm-objcopy`. The bundle still stops when a defined `rust_eh_personality`
remains in the visual archive.

A green hide prints `shared rust_eh_personality in Sources/CZeusVisual/lib/libzeus_visual.a`.
`llvm-nm -g` on that archive shows `U _rust_eh_personality` and does not show
`T _rust_eh_personality` or `_zeus_visual_eh_personality`. The product link
does not print `Too many personality routines`, and `build/Zeus.app` exists.

If the bundle step cannot sign, stop and record
the script's stderr. Do not point the self-test at a different app than this tip.

The self-test refuses to run when `CI` or `GITHUB_ACTIONS` is set. It opens
Zeus's own fixture windows. Missing Screen Recording or Accessibility is a
blocked row, not a scripted grant.

```sh
RECEIPT="$HOME/AI-Brain-build/zeus-feature-proof/pointing-$(date +%Y%m%d-%H%M%S).json"
bash scripts/pointing-selftest.sh "$SCRATCH/build/Zeus.app" --receipt "$RECEIPT"
python3 -I qa/closed-loop/pointing_receipt.py "$RECEIPT" --rc $?
```

Read both exits:

| pointing-selftest.sh | Meaning |
| --- | --- |
| 0 | Every required check passed. `pointing_receipt.py` must also exit 0. |
| 3 | The receipt is valid and at least one required check is blocked on a privacy pane. The pane name is in the receipt. The person opens that pane themselves. |
| 1 | The receipt is missing, failed, or rejected. This is a failure. |
| 78 | The script saw `CI` or `GITHUB_ACTIONS` and refused. Unset them and run again. |
| 64 | The app path or the receipt path is wrong. The receipt path has to be absolute. |

`pointing_receipt.py` exits 0 when every required check passed, 3 when the only
gaps are permission blocks, and 1 when the receipt is rejected. A blocked
capture or Accessibility row stays `pending-mac` in the feature-proof matrix
until this receipt shows that check `passed`.

## 5. What to bring back

Copy `matrix.json` from step 2 and, if step 4 wrote one, the pointing receipt.
Report the tip, the tree, the two exits, and which receipt rows are `passed`
versus `blocked`. Do not edit a `pending-mac` row into `pass` because the app launched.

## 6. After a Hydra merge

Several pull requests landing on `main` leave the previous scratch Zeus running.
`bash scripts/totos-respawn.sh` fetches `origin/main`, signals only scratch
binaries under `$HOME/AI-Brain-build`, rebuilds a detached worktree at that
tip, and respawns. A result counts only when the pid is new and its text inode
is the binary just built. `--soft-digest` is void. The helper does not cancel
the tip-exact Actions `app` job. Exit 0 is not product acceptance. The steps
are in `docs/TOTOS-RESPAWN.md`.
