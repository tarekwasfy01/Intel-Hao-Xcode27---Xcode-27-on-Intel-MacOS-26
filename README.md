# Xcode 27 on Intel macOS

**Build iOS 27 and macOS apps with Xcode 27.2 on an Intel Mac.**

Intel-Hao-Xcode27 brings the Xcode 27 SDK and compiler to Intel macOS through
Hao runtime translation. The signed, notarized installer prepares Xcode,
the launcher and the local tool integrations. Keep your Intel Mac in your
app development workflow.

## Ready for the April 2027 SDK requirement

Apple says iOS and iPadOS submissions to App Store Connect must use the
iOS & iPadOS 27 SDK or later starting April 2027, with a deployment target
of iOS 15 or later. [Apple's submission requirements](https://developer.apple.com/app-store/submitting/)
explain the policy. This project provides a path to building with that SDK
on Intel. App Store acceptance still depends on Apple's validation and review.

## Simulator workaround

For simulator testing, we recommend a separate **Xcode 26** installation with
its matching iOS Simulator runtime. Xcode 27 via Hao remains the device-build
toolchain. The Xcode 27 Components download may hang at Preparing.
See the [Simulator workaround guide](docs/SIMULATOR-WORKAROUND.md) for setup
and compatibility limits.

## Verified on Intel Tahoe

With Xcode 27.2 on Intel macOS 26.7.4 (25G424), post-install tests completed:

- **ChemSplash — iOS 27 Release and Debug**, including asset catalogs
- **OceanMapDownloader — macOS Release**

These were unsigned local builds using the trusted-source Swift plugin
workaround. PyManager iOS reached storyboard compilation but exceeded the
360-second test limit. Simulator boot, distribution signing and App Store
upload have not been verified. See the [post-install evidence](docs/BETA4.13-POSTINSTALL-TESTS.md)
and [compatibility matrix](docs/COMPATIBILITY-MATRIX.md) for scope and details.

## Install

Homebrew users can install the latest published installer from this repository's
cask tap:

```sh
brew tap --custom-remote=https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26.git \
  tarekwasfy01/intel-hao-xcode27
brew install --cask tarekwasfy01/intel-hao-xcode27/intel-hao-xcode27
```

See [Homebrew cask details](docs/HOMEBREW.md). Each new latest release must
include the fixed `Intel-Hao-Xcode27-Installer-latest-DeveloperID.pkg` alias.

1. Obtain the installer from [GitHub Releases](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases).
2. Open the installer and choose **Install & Resume**. Review Apple's Xcode
   agreement and approve macOS administrator authorization when requested.
3. Launch **Xcode 27 via Hao** from Applications.

The installer obtains Apple Xcode and guest caches separately. Keep the
original XIP and backups for recovery. Installation modifies the Xcode bundle.
See [installation flow](docs/INSTALLER-FLOW.md) and
[diagnostics](docs/DIAGNOSTICS.md) before troubleshooting.

## Current release

The latest installer is [version 0.2.0-beta4.13](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/latest).
It uses Hao's Xcode 27 asset tools by default for CLI builds. The local
Xcode 26.5 asset fallback remains available through
`INTEL_HAO_ASSET_BACKEND=xcode26`. System-wide CoreSimulator framework
replacement is opt-in. The installer prepares matching legacy device
profiles from the local Xcode 26.5 fallback when available.

The installer app and PKG are Developer ID signed and Apple notarized.
The Hao payload has host-cache compatibility limitations described in the
[build routing guide](docs/BETA4.13-BUILD-ROUTING.md). Installation modifies
the Xcode bundle. Keep the original Apple XIP for recovery.

- [Status and historical results](docs/STATUS.md)
- [Compatibility matrix](docs/COMPATIBILITY-MATRIX.md)
- [Build and recovery guide](docs/BUILD-RECOVERY.md)
- [Technical architecture](docs/TECHNICAL-GUIDE.md)
- [Hao integration and process routing](docs/HAO-INTEGRATION.md)
- [Installer build instructions](docs/BUILDING-INSTALLER.md)
- [MCP setup](docs/MCP-SETUP.md)

## Source and upstreams

The repository includes the patched Hao tree, the active NullMoth provider,
the Liberator reference snapshot and Lumenwing research sources. The Lumenwing
source is based on **Lumenwing by preinfection** (original work by
[@preinfection](https://github.com/preinfection),
[project](https://github.com/preinfection/lumenwing)); it is preserved for
research and is not a production backend in this project. The
[upstream snapshot](docs/upstream-snapshot.json) records the public revisions
checked on 2026-12-26. See [upstream integration](docs/UPSTREAM-RESEARCH.md)
for what is active and what remains research. Licenses and notices are
listed in [SOURCE.md](SOURCE.md) and [licensing](docs/LICENSING.md).
NullMoth has noncommercial terms; review them before redistribution.

## Maintain

Run `python3 scripts/audit-upstream-heads.py` to check public revisions.
To regenerate the Hao patch, use a clean upstream checkout and its pinned
commit as documented in [Hao integration](docs/HAO-INTEGRATION.md).
The source tree and the published runtime are independently versioned.
Changing source does not update a release asset. See the build guide for
runtime packaging, testing and distribution signing.

Please include the host architecture, macOS build, Xcode build and relevant
redacted installer log when reporting a failure. Never include credentials,
private keys or personal paths.
