# Totos respawn after a Hydra merge

A Hydra merge lands several pull requests on `main`. The scratch Zeus already
running on the Totos Mac is still the pre-merge process. A smoke that only
checks that a process named Zeus exists reports that old pid.

`scripts/totos-respawn.sh` is the kill, rebuild, and respawn helper for that
moment. Run it on the logged-in Totos Mac, from a checkout that can fetch this
repository. It refuses `CI` and `GITHUB_ACTIONS`.

```sh
bash scripts/totos-respawn.sh
bash scripts/totos-respawn.sh --tip <40-hex origin/main>
```

## What it does

1. `git fetch origin main`. If the fetch fails, it does not rebuild the
   checkout it already had.
2. Requires the scratch `HEAD` to be that fetched commit, with a clean tree.
   `--tip` is accepted only when it is the same commit. A pull-request head is
   not the post-merge tip.
3. Adds a detached worktree at
   `$HOME/AI-Brain-build/zeus-totos-respawn/<tip>` when that directory is
   absent. It does not move the branch you already have checked out.
4. Reads process text identities with `lsof` (`device:inode`), not `pgrep`.
5. Signals only Zeus binaries under the respawn root, which defaults to
   `$HOME/AI-Brain-build`. An Applications directory is never a kill target.
   If a Zeus is running outside the root, the helper signals nothing and
   writes `blocked-other-zeus`. Quit that copy yourself, then run the helper
   again.
6. Waits until every scratch pid it signalled is gone. A survivor is
   `kill-incomplete`. It does not launch over a live pre-merge pid.
7. Runs `scripts/bundle.sh` in the scratch worktree. That writes
   `build/Zeus.app` there. It does not install over the copy in Applications
   and it does not notarize.
8. Launches that scratch binary and waits until one pid is absent from the
   pre-kill set and its text inode is the binary just built.

The receipt is `$HOME/AI-Brain-build/zeus-totos-respawn/receipts/<utc>-<tip>.json`.

| Status | Exit | Meaning |
| --- | --- | --- |
| `new-pid-observed` | 0 | The pid is new and its text inode is the binary just built. |
| `stale-pid` | 1 | The process is a pre-kill pid, or it still maps an older inode. |
| `kill-incomplete` | 1 | A scratch pid was still alive after kill. |
| `not-observed` | 1 | No scratch pid mapped the built binary. |
| `ambiguous-pid` | 1 | More than one process mapped the built binary. |
| `blocked-other-zeus` | 2 | A Zeus outside the scratch root is running. It was not signalled. |
| `tip-mismatch` | 2 | The checkout is not the fetched `origin/main` tip. |
| `dirty-tree` | 2 | The scratch tree is dirty. |
| `soft-digest-void` | 2 | `--soft-digest` was passed. Nothing was killed or built. |
| `refused` | 2 or 78 | The helper stopped. 78 means `CI` or `GITHUB_ACTIONS` is set. |
| `not-executed` | 2 | This host is not the logged-in Mac, so Zeus was not launched. |
| `kill-planned` | 10 | Internal only. The shell may signal scratch pids. It is not a smoke result. |

Exit 0 is not product acceptance. The receipt says `"product_acceptance": "unpaid"`.
Do not copy the observation into a feature row, a regression resolution, or a
merge decision.

## Soft digests

A digest carried in a pull-request body, a model note, or `--soft-digest` does
not identify the built binary. Soft digests are void. The helper drops the
value and does not kill, build, or launch. The receipt records
`"digest": null` and `"digest_class": "void"`. The binary sha256 in a live
receipt is computed from the file the helper just built.

## Tip-exact app jobs

The GitHub Actions `app` job checks out `github.sha` and the workflow sets
`cancel-in-progress: false`. Leave those runs. This helper does not call the
Actions API and does not cancel them. A green app job is the hosted build and
test receipt for that sha. It is not this Mac pid observation, and this pid
observation is not the app job.

## What a live receipt is

`launch_attempted: true` means the helper forked the scratch binary on the
Mac. `launch_attempted: false` means it did not. A decision fixture, a Linux
run, and `not-executed` are not a live smoke. This repository does not store a
live receipt; the Totos Mac writes one under `AI-Brain-build`, outside git.

The scratch app uses the bundle id `app.zeus.mac`, so it shares the single
instance and the settings domain with an installed Zeus. The helper will not
signal the installed copy. Launching the scratch app can show the usual macOS
permission prompts. Answer those yourself. The script does not click them, does
not request the microphone, and does not take a screenshot.
