# Alpha installer

Version `0.2.0-alpha1` is an experimental installer for the exact macOS and
Xcode builds in `releases/prebuilt-tahoe.json`. It is not a supported Xcode
port and is not ready for public release.

## Included

- English SwiftUI installer and a temporary `.command`-to-Terminal path for
  interactive Apple sign-in and administrator prompts. The app no longer uses
  `NSAppleScript` or Apple Events to open Terminal.
- Checkpointed setup scripts that reuse verified downloads and caches where
  possible.
- A matching prebuilt Hao runtime/archive, tools, 306 scanned Xcode program
  paths, and 305 unique skeleton pairs. These skeletons are embedding/layout
  metadata, not fully translated machine code.
- A combined project/Hao source tree for review and rebuilding.
- Xcode's own System Components UI flow; no manual internal package install.

The installer modifies the Xcode bundle in place and does not create a full
Xcode backup. Keep the original Apple XIP for restoration. The alpha does not
install simulator runtimes, Xcode 26 frameworks, extra standalone developer
tools, local simulator repair scripts, or Apple software. It does not change
SIP, AMFI, NVRAM, or Xcode's private installer service.

## Evidence and limits

On one Intel Mac running macOS 26.7.4 build 25G424, Xcode 27.2 build
25400.63.5 reached the project UI through Hao. Xcode's System Components UI
completed in one run. Settings opened in at least one earlier run but later
crashed again. The iOS 26.5 simulator download remains at Preparing/Installing;
iOS 27.2 was shown as unavailable. A sample project build failed in
`actool`/`ibtoold`. Icon Composer, Instruments, DeviceHub, and `simctl` have
also shown separate runtime/dependency failures. None of those areas is
accepted as working.

The detailed evidence, runtime patch summary, process flow, and failure
analysis are in [TECHNICAL-GUIDE.md](TECHNICAL-GUIDE.md). The current concise
acceptance record is [STATUS.md](STATUS.md). For a clean app rebuild or a
custom problem-fix installer, use [BUILDING-INSTALLER.md](BUILDING-INSTALLER.md).

## Local package and release signature

The `0.2.0-alpha17-preview2` installer app and PKG are signed with Developer
ID, accepted by Apple's notary service, stapled, and accepted by Gatekeeper.
The notarized app ZIP and PKG are in `dist/`; their SHA-256 values are recorded
in [STATUS.md](STATUS.md). The Hao archive is intentionally fetched separately
by the installer because it contains unsigned skeleton Mach-O templates that
Apple rejects when nested inside the app bundle.

The package has not yet been installed and exercised on the second Mac. Keep
the GitHub release unpublished until that installation test and a review of
the current source changes are complete. See
[the signing procedure](TECHNICAL-GUIDE.md#11-signing-and-notarization-for-a-github-download).

## Build a local unsigned preview

Stage checksum-pinned helper binaries first, then build with an explicit
unsigned-development opt-in:

```sh
HAO_PREBUILT_ARCHIVE=/path/to/Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5.tar.gz \
  ALLOW_UNSIGNED_PKG=YES PKG_VERSION=0.2.0-alpha1-previewN \
  ./scripts/package-installer-pkg.sh
```

Place the pinned `xcodes` and `ipsw` executables in `installer/tools/` before
building. The package build validates their hashes against
`releases/tools-lock.json`; it does not install Homebrew or fetch unpinned
helpers.

This local unsigned-build recipe remains available for development. It does
not describe the signed and notarized Alpha17 preview assets above.
