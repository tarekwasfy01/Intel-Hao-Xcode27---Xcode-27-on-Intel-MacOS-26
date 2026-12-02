# Intel-Hao-Xcode27

## Xcode 27 on Intel macOS 26 Tahoe

An experimental, local installer and launcher for running Xcode 27 on an
Intel Mac with macOS Tahoe 26, using the open-source [Hao runtime](https://github.com/lythka/hao-runtime).

**Status: experimental prototype.** Xcode 27.2 has reached its onboarding UI
through Hao on one Tahoe 26.7.2 machine. Continue in the onboarding flow has
crashed, and the cause is not yet established. This repository does not claim
that Xcode builds projects reliably or that the installer is ready for general
use.

## What the installer is intended to do

1. Check that the host is an Intel Mac running macOS 26.
2. Find Xcode 27.2 or download it through the official, checksum-pinned
   `xcodes` CLI release, which authenticates with
   the user's Apple Developer account and stores credentials in the macOS
   keychain.
3. Use our prebuilt, versioned Hao runtime package and verify its SHA-256
   manifest. The final `.pkg` can contain this release archive. End users do
   not compile Hao. A developer-only build script produces reviewed releases.
4. Embed Hao into Xcode's universal launcher and all required ARM-only program
   files. For supported Xcode/Tahoe builds, use precomputed stub skeletons so
   the target does not need to link them. The OS shared cache is never copied
   into this repository or shipped by the installer.
5. Build and install a visible `Xcode 27 via Hao.app` launcher in
   `/Applications`, then hide the original Xcode bundle without deleting it.
6. Collect diagnostics and provide an unhide/restore helper.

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
- Xcode's component installer and the crash after Continue are unresolved.
  The installer will not silently execute internal packages whose signature
  status has not been validated.
- Command-line builds, XPC helpers, plugins, previews, signing and simulator
  services each need separate end-to-end verification.

## Quick start (prototype)

```sh
git clone https://github.com/tarekwasfy01/Intel-Hao-Xcode27.git
cd Intel-Hao-Xcode27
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

Apple Xcode, macOS images, dyld shared caches, SDKs, runtimes, and internal
`.pkg` files are not included. Each user obtains Apple's software through
Apple's authenticated download flow.
