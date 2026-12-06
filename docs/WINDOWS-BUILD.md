# Mac and Windows share limits

Written from tip `f808aa660e778c5aecc8c0e64328ca9e9a8651ea` (`f808aa66`, "Add Roadster fixture A and speech-synced visual marks"). This note does not record a tip-exact PASS of that commit. Soft digests are void: a hash of a previous run, a shortened digest, or a sentence that says PASS is not evidence for this tip. Pull request 754 is a separate program. It is not this path and it is not linked into the Zeus app target.

The macOS app stays the macOS app. Two Windows checks run on `windows-latest` in `.github/workflows/build.yml`, beside the tip-exact `app` and `feature-map` jobs on `macos-15`. The Windows job does not `needs` those Mac jobs. Workflow concurrency stays `cancel-in-progress: false`. There is no extra `macos-15` job for this slice.

A result on Windows is not a result for the Mac jobs. A cancelled or queued Mac job stays failed. This note does not record a tip-exact PASS.

## Support folder

`Sources/ZeusCore/ZeusPaths.swift` is the shared source. The macOS app target compiles it inside `ZeusCore`. The Windows validation package copies those same bytes. `ZEUS_SUPPORT_DIR`, when set and non-empty, replaces the folder on either host. The readout says Home or Moved and does not speak the path.

| | Mac | Windows |
| --- | --- | --- |
| Support root | `~/Library/Application Support/Zeus` | roaming application support plus `Zeus` (`%APPDATA%\Zeus`) |
| Interior names | `bin`, `ChromeExtension`, `runs`, `zeus.sock`, `chrome.sock`, `insomnia-journal.json`, `hands-commands.log`, `learned-shortcuts.json` | the same names |
| Chrome native host | file under `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/` | registry value `HKCU\Software\Google\Chrome\NativeMessagingHosts\com.zeus.bridge`. This code does not write that key |
| Socket transport | POSIX sockets in the app | file names only. `UnixSocket.swift` is not in the Windows package |

## What Windows cannot share with the macOS app target

The production `Package.swift` is macOS 14.2 and is unchanged. Its executable product `Zeus` is `Sources/Zeus`. That target links `ZeusFling`, `ZeusObjCGuard`, `ZeusWhisperKit`, `CZeusVisual`, and FluidAudio. SwiftPM has no Windows member in `platforms`, so a manifest that lists only `.macOS("14.2")` does not build on Windows. The Windows validation package therefore omits `platforms`. Linux and Mac portable runs of the same group keep the macOS floor, because those hosts are not the Windows package.

The Windows package does not compile `Sources/Zeus`, `ZeusFling`, `ZeusObjCGuard`, `ZeusWhisperKit`, `CZeusVisual`, or the Unix-socket transport. Every other portable group is refused on Windows, including groups whose imports happen to look portable. They are not called built.

## Packaging paths

Receipt names stored by the Linux gate are POSIX-relative. On Linux, `C:\...` and `C:/...` are not absolute, so the gate rejects a drive letter, a UNC path, and a backslash before `Path.is_absolute()`. A Windows string check keeps a package stage on the same drive and inside its parent. That check does not create a Windows package.

`scripts/package.sh` stages under `build/.zeus-package.`. `scripts/install.sh` stages under the destination parent as `.zeus-install.`. The install-failure mock matches `Zeus.app` with either separator. Neither script contains a drive path or a UNC path.

The Windows job runs those path tests and then `qa/windows-build/run.py`. It installs Swift 6.2.4 from swift.org. It does not build `Zeus.app`.

The Windows packaging smoke does not share, and does not satisfy:

| Mac release evidence | Windows job |
| --- | --- |
| Developer ID signature | not run |
| notarization | not run |
| staple | not run |
| Gatekeeper assessment | not run |
| `Zeus.app` bundle | not produced |
| S06.2 native release fixture | still missing |
| S06.3 device proof | still missing |

S06.1 remains the release-script mocks. S06.4 is the shared support layout. Neither one is signed packaging.

## How to run the slice

From a checkout, with Python 3.11+:

```sh
python3 -m unittest discover -s qa/closed-loop/tests -p test_packaging_paths.py -v
python3 -m unittest discover -s qa/closed-loop/tests -p test_windows_share.py -v
python3 qa/windows-build/run.py --output /tmp/zeus-windows-path-NEW
```

The output directory must be new. On Windows the same commands use `python`. The runner selects `darwin`, `linux`, or `win32` from the host. `win32` is the only platform that omits the macOS deployment floor, and it prepares only `windows-path`.

The receipt names a SHA only when `git status` is clean. A dirty worktree leaves `tested_sha` empty. `tip_exact_pass` stays false. `soft_digests` stays `void`. `group_tests_completed` means this host ran the windows-path tests. It is not a tip-exact PASS of `f808aa66`.

This repository's closed loop still accepts feature-map receipts only from `linux` and `darwin`. A Windows feature-map run is not a substitute for the Mac gate. Full mode remains red until the existing native and device obligations are actually executed. This Windows slice does not clear them.
