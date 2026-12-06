# Windows path and Windows build

Written from tip `f808aa660e778c5aecc8c0e64328ca9e9a8651ea` (`f808aa66`, "Add Roadster fixture A and speech-synced visual marks"). This note does not record a tip-exact PASS of that commit. Soft digests are void: a hash of a previous run, a shortened digest, or a sentence that says PASS is not evidence for this tip. Pull request 754 is a separate program. It is not this path and it is not linked into the Zeus app target.

The macOS app stays the macOS app. The Windows build is a second package that compiles one shared source file and its tests. It does not produce `Zeus.app`.

## What runs on Mac and on Windows

`qa/windows-build/run.py` prepares the portable group `windows-path` and runs `swift test` in that package. `.github/workflows/windows-path.yml` runs that command on `macos-15` and on `windows-latest`.

The Mac job uses the Xcode 26.3 Swift that the rest of Zeus uses. The Windows job installs Swift `6.2-RELEASE` from swift.org with `compnerd/gha-setup-swift` at `v0.5.1`. `swift-actions/setup-swift` at the current `v2` tag reports that version `6.2` is not available on `windows-latest`, so that action is not the Windows installer.

The same tests are also a closed-loop portable check, `portable-windows-path`, so the Mac feature map runs them inside the existing development and full gates. That Mac run is the contract on the Mac toolchain. The Windows job is the contract on the Windows toolchain. A green result on one host is not a result for the other, and neither result is a tip-exact PASS of `f808aa66`.

The receipt written by the runner names a SHA only when `git status` is clean. A dirty worktree leaves `tested_sha` empty so the parent commit cannot inherit the run. `tip_exact_pass` stays false. `soft_digests` stays `void`.

## What Windows shares with the macOS app target

One source file is shared: `Sources/ZeusCore/ZeusPaths.swift`.

The macOS app target compiles that file as part of `ZeusCore`, which the `Zeus` executable links. The Windows validation package copies the same bytes into an isolated Swift package named `ZeusPortableValidation`. The copy is the portable recipe in `qa/portable-core/prepare.py`. The production `Package.swift` is not the Windows manifest.

Shared support-folder children, on both hosts:

| Name | Role |
| --- | --- |
| `bin` | Helper copies |
| `ChromeExtension` | Unpacked extension for Load unpacked |
| `runs` | One directory per brain turn |
| `zeus.sock` | Socket file name |
| `chrome.sock` | Chrome bridge socket file name |
| `insomnia-journal.json` | Lid-closed recovery journal |
| `hands-commands.log` | Local hands log |
| `learned-shortcuts.json` | Saved shortcuts |

`ZEUS_SUPPORT_DIR`, when set and non-empty, replaces the whole support folder on either host. The spoken readout stays `Home` or `Moved`. It does not speak the path.

## What Windows cannot share with the macOS app target

The production manifest is macOS 14.2. Its executable product `Zeus` is the app target `Sources/Zeus`. That target links `ZeusFling`, `ZeusObjCGuard`, `ZeusWhisperKit`, `CZeusVisual`, and FluidAudio, and it copies the app resources. SwiftPM has no Windows member in `platforms`, so a manifest that lists only `.macOS("14.2")` does not build on Windows. The Windows validation package therefore omits `platforms`. The production manifest is unchanged and still lists macOS 14.2.

The Windows package does not compile:

| Piece | Why it stays on the Mac |
| --- | --- |
| `Sources/Zeus` and the `Zeus` executable | AppKit, SwiftUI, the notch, the menu bar, and the app resources |
| `ZeusFling` | Network.framework |
| `ZeusObjCGuard` | Objective-C exception catcher |
| `ZeusWhisperKit` and FluidAudio | Apple speech stacks and their package dependencies |
| `CZeusVisual` | The Rust visual static library linked into the app |
| `UnixSocket.swift` and the socket transport | POSIX sockets. The shared layout only keeps the file names `zeus.sock` and `chrome.sock` |
| Chrome native-host file under `~/Library/Application Support/Google/Chrome/` | Windows Chrome reads `HKCU\Software\Google\Chrome\NativeMessagingHosts\com.zeus.bridge`. This code does not write that key |
| Portable groups that import Darwin, Glibc, CoreGraphics, Accelerate, CryptoKit, or FoundationNetworking | The Windows recipe refuses every group except `windows-path` |

A portable group whose sources happen to import none of those modules is still outside this Windows job. Adding it requires a Windows toolchain log for that group. This note does not call those groups built.

`locatedSupportDirectory` on a macOS or Linux compile of the shared file still appends `Library/Application Support/Zeus` to the home directory. That is the app target's folder. The Windows branch appends `Zeus` to the roaming application-support directory (`%APPDATA%\Zeus` when Foundation returns it). The display helper `supportDisplayPath` uses backslashes for Windows on every toolchain, so the Mac tests can state the Windows string without a Windows URL.

## How to run the slice

From a checkout, with Python 3.11+ and Swift 6 on `PATH`:

```sh
python3 qa/windows-build/run.py --output /tmp/zeus-windows-path-NEW
```

The output directory must be new. On Windows the same command uses `python`. The script selects `darwin`, `linux`, or `win32` from the host. `win32` is the only platform that omits the macOS deployment floor, and it prepares only `windows-path`.

This repository's closed loop still accepts feature-map receipts only from `linux` and `darwin`. A Windows feature-map run is not a substitute for the Mac gate. Full mode remains red until the existing native and device obligations are actually executed. This Windows slice does not clear them.
