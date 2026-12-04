# Intel-Hao-Xcode27

## Xcode 27 on Intel macOS 26 Tahoe

An experimental, local installer and launcher for running Xcode 27 on an
Intel Mac with macOS Tahoe 26, using the open-source [Hao runtime](https://github.com/lythka/hao-runtime).

**Status: experimental prototype; not a finished installer.** On one Intel
Mac running macOS 26.7.4 (25G424), Xcode 27.2 has launched through Hao to its
visible project UI. The user has opened Settings and installed Xcode System
Components through Xcode itself; the previous `DisableLV` installation-service
error is no longer blocking that flow. Components → Info has also opened
without the earlier crash in a later run.

The remaining simulator path is still broken: an Intel-compatible iOS 26.5
runtime download stays at “Preparing”, and the CoreSimulatorService connection
has been observed to drop. The iOS 27.2 simulator is shown as unavailable on
this Intel host. No successful simulator-runtime installation or boot, reliable
project build, or general installer release has been demonstrated. See
[the dated status log](docs/STATUS.md) for what is confirmed and what remains
unresolved.

## What the installer is intended to do

1. Check that the host is an Intel Mac running macOS 26.
2. Find Xcode 27.2 or download it through the official `xcodes` CLI, bundled
   with the release installer and requiring no Homebrew. It authenticates with
   the user's Apple Developer account and stores credentials in the macOS
   keychain. A completed XIP is retained in the user's Application Support
   cache and reused on later attempts; an XIP already in `~/Downloads` is
   adopted instead of downloaded again.
3. Use our prebuilt, versioned Hao runtime package and verify its SHA-256
   manifest. The final `.pkg` can contain this release archive. End users do
   not compile Hao. A developer-only build script produces reviewed releases.
4. Reuse a local arm64e guest cache, or fetch only its file extents from Apple's
   restore image with the bundled `ipsw` helper and ranged APFS reads. The full
   IPSW and disk image are not saved. Neither helper is fetched from Homebrew.
5. Embed Hao into Xcode's universal launcher and all required ARM-only program
   files. For supported Xcode/Tahoe builds, use precomputed stub skeletons so
   the target does not need to link them. The OS shared cache is never copied
   into this repository or shipped by the installer.
6. Build and install a visible `Xcode 27 via Hao.app` launcher in
   `/Applications`, then hide the pristine Xcode bundle. If the same-version
   Hao-modified bundle no longer carries Apple's Team ID, remove it only after
   the fresh XIP is cached. If macOS cannot verify a bundle that still carries
   Apple's Team ID, preserve it and stop instead of deleting the only Xcode.
7. Collect diagnostics and provide an unhide/restore helper.

The target deliverable is one signed `.pkg` that installs and opens a GUI
installer, obtains the user's Xcode through Apple's authenticated flow,
prepares Hao, installs the launcher, and hides the original Xcode bundle. The
package never contains Apple's Xcode download. The current SwiftUI app and
`.pkg` build scripts provide the entry point, but remain experimental and
gated on a matching Hao release. Read [the implementation status](docs/STATUS.md)
first.

## Important limits

- Hao is pre-alpha and its upstream project targets a modified macOS 27 system.
  This project experiments with a single Xcode app on Tahoe; that is a
  different, unproven integration.
- No kernel extension, SIP/NVRAM change, Apple M-chip spoof, or system-volume
  modification is part of this installer design.
- The app is modified in place. There is no Xcode backup; if embedding fails,
  download Xcode again with `xcodes`.
- Xcode's System Components flow has worked through Hao. The user has also
  reached the project UI and Settings, and a later Components → Info attempt
  stayed open. Simulator-runtime installation from Settings → Components is
  still unresolved: the Intel host lacks x86_64 slices in parts of the Xcode
  27 CoreSimulator host stack. The installer does not invoke a separate
  simulator downloader or silently install internal packages.
- Command-line builds, XPC helpers, plugins, previews, signing and simulator
  services each need separate end-to-end verification.

## Quick start (prototype)

```sh
git clone https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26.git
cd Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26
./scripts/check-host.sh
./scripts/inspect-xcode.sh
```

To build a local unsigned development package:

```sh
ALLOW_UNSIGNED_PKG=YES ./scripts/package-installer-pkg.sh
```

The installer app currently displays the release gate because no Hao release
has passed the Continue-flow acceptance step.

The full installer is intentionally gated until the open issues in
`docs/STATUS.md` and the acceptance cases in `docs/TEST_PLAN.md` are resolved.
Installer reruns reuse validated artifacts in the persistent work directory.
See [resuming an interrupted run](docs/INSTALLER-FLOW.md#resuming-an-interrupted-run)
for the exact limits on resuming network transfers.

## CLI status

The experiment machine has also run `xcodebuild -version` and
`xcodebuild -showsdks` through `scripts/xcodebuild-hao.sh`. The wrapper uses the
prebuilt Hao runtime installed under `~/Library/Application Support/Intel-Hao-Xcode27`
and reads guest-cache paths from the launcher. For a local runtime build, set
`HAO_BIN`; to target another Xcode bundle, set `XCODE_APP_PATH`. This verifies
CLI startup and SDK discovery only; a project build and compiler subprocesses
remain unverified.

## Documentation

- [Current status and known failures](docs/STATUS.md)
- [Installer flow and file changes](docs/INSTALLER-FLOW.md)
- [Hao build and embedding design](docs/HAO-INTEGRATION.md)
- [Test and acceptance plan](docs/TEST_PLAN.md)
- [Licensing and distribution boundaries](docs/LICENSING.md)
- [AI support prompt](docs/AI_SUPPORT_PROMPT.md)
- [MCP support roadmap](docs/MCP_ROADMAP.md)

## Source and third-party code

Installer source is under MIT. Hao remains upstream at
[`lythka/hao-runtime`](https://github.com/lythka/hao-runtime), also MIT; this
repository pins a base commit and carries a patch instead of duplicating the
whole upstream tree. See `third_party/licenses/hao-runtime-MIT.txt`.
The installer package also carries checksum-pinned `xcodes` and Intel-only
`ipsw` helpers with their MIT notices; maintainers stage these with
`scripts/stage-installer-tools.sh`. The binaries are excluded from Git.

Apple Xcode, macOS images, dyld shared caches, SDKs, runtimes, and internal
`.pkg` files are not included. Each user obtains Apple's software through
Apple's authenticated download flow.
