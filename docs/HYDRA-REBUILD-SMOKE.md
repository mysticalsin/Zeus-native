# Smoke a Zeus rebuild after a Hydra merge

When Toto rebuilds `Zeus.app` from a Hydra merge, the smoke subject is a new
pid. The pid recorded before the rebuild is a different image. macOS keeps
that image mapped until the process exits. The path on disk can already be
the new file.

The checker is `qa/closed-loop/hydra_rebuild_pid.py`. It reads three JSON
records and compares them. It does not sign, strip, copy, install, or launch
the app. Signing stays in `scripts/bundle.sh` for the scratch rebuild.

`admitted pid=<n> tip=<sha>` means this pid started after that rebuild and
carries that rebuild's image id. It is not a tip-exact PASS. A unit test on
another machine is not that line. An older receipt does not admit a later
rebuild.

Run this on the Mac that built the bundle. Use a scratch worktree. Leave the
installed copy in `/Applications` alone.

## 1. Record Zeus before the rebuild

`before.json`:

```json
{
  "processes": [
    {
      "pid": 100,
      "executable": "/Applications/Zeus.app/Contents/MacOS/Zeus",
      "image_id": "cdhash:0123456789abcdef0123456789abcdef01234567",
      "alive": true,
      "started_at": 1700000000
    }
  ]
}
```

`processes` is an array. An empty array means no Zeus was running. Each row
is one Zeus pid. `started_at` is unix seconds. `executable` is the canonical
absolute path of that process (`proc_pidpath` / the real path), with no `.`
or `..` segments.

The image id of a live process is the CDHash of the mapped image:

```sh
codesign --display --verbose=4 --pid "$PID"
```

Copy the `CDHash=` value as `cdhash:` plus the hex in lowercase. That display
reads the signature already on the process. A hash of the file at the path,
taken after a replacement, is the new file and can hide the old mapped image.

## 2. Clear the rebuild path

The scratch executable is the only path this rebuild may write. Example:
`$SCRATCH/build/Zeus.app/Contents/MacOS/Zeus`.

```sh
python3 -I qa/closed-loop/hydra_rebuild_pid.py path-check \
  --executable "$SCRATCH/build/Zeus.app/Contents/MacOS/Zeus" \
  --live "$EV/before.json"
```

Stdout `path-clear` means no live row has that executable. A live row at that
path exits 2 and names the pid. Quit that scratch process, record `before.json`
again, and rerun the check. A Zeus under `/Applications` is a different path
and stays up. The checker refuses a rebuild executable under `/Applications`.

## 3. Rebuild in the scratch tree

`scripts/bundle.sh` in the scratch worktree writes `build/Zeus.app` and signs
it. This page does not run a second seal.

## 4. Record the rebuilt image

After the bundle script returns:

```sh
codesign --display --verbose=4 -- "$SCRATCH/build/Zeus.app/Contents/MacOS/Zeus"
```

`rebuild.json`:

```json
{
  "kind": "hydra-rebuild",
  "tip": "<git rev-parse HEAD>",
  "executable": "<scratch>/build/Zeus.app/Contents/MacOS/Zeus",
  "image_id": "cdhash:<CDHash from the display above>",
  "finished_at": 1700000100
}
```

`tip` is 40 lowercase hex characters from `git rev-parse HEAD` in that
worktree. `finished_at` is unix seconds after the bundle script and the
display have both returned. `kind` is `hydra-rebuild`.

Use the same image-id scheme on the file and on the smoke pid. `cdhash:` is
the scheme for this Mac. `inode:` and `sha256:` exist so a host that can read
the mapped file (Linux `/proc/<pid>/exe`) can exercise the same rule. Both
sides of one admit call use one scheme.

## 5. Launch and admit

Launch the scratch app. Write `after.json` for the new pid. `image_id` comes
from `codesign --display --verbose=4 --pid` on that pid. `started_at` is later
than `finished_at`. `alive` is true. The executable is the scratch path.

```sh
python3 -I qa/closed-loop/hydra_rebuild_pid.py admit \
  --before "$EV/before.json" \
  --after "$EV/after.json" \
  --rebuild "$EV/rebuild.json" \
  --tip "$(git rev-parse HEAD)"
```

Exit 0 prints `admitted pid=<pid> tip=<tip>`. Exit 2 is a well formed record
that fails the rule: the pid was already in `before.json`, the process
started before `finished_at`, the executable differs, or the image id
differs. Exit 64 means the JSON itself is unusable.

The pre-rebuild pid stays in `before.json` so a later smoke cannot point at
it. Pid reuse of that same number is still a refusal. Launch again so the
smoke pid is a different number, then admit that pid.
