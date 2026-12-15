# Xcode 27 on Intel

Intel-Hao-Xcode27 runs Xcode 27.2 through Hao on Intel Macs running macOS Tahoe. The goal is to keep Intel machines useful for iOS 27 SDK and macOS builds.

## Latest installer

[Download Intel-Hao-Xcode27 Installer 0.2.0 Beta 3.5](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/latest). The Developer ID signed and Apple-notarized package includes the corrected CoreSimulator profile verification and resume handling. Installation was reported successful on a second Mac.

## Current status

The [Beta 3 runtime prerelease](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/hao-v0.2.0-beta3-runtime) contains the previously tested Hao binary. On Intel macOS 26.7.4 (25G424), Xcode 27.2 (27B52), repeat unsigned Debug builds succeeded for GeoDataConverter on macOS and ChemSplash for the iOS device SDK. Earlier tests covered additional projects; see the [build matrix](docs/STATUS.md) for individual results and conditions.

These results do not guarantee every project builds. The iOS Simulator remains unavailable or unverified. Signing, archiving and App Store upload require separate validation. The Beta 3 runtime uses a legacy ABI-table compatibility exception for the exact tested binary and host cache UUID `196F330150DA380B8364BE52D4538D1B`. Its ABI tables have not passed the current full host-cache gate. Plain x86_64-only caches require their own compatible payload; detecting a cache alone does not establish support.

## Installation

The installer obtains the matching Apple Xcode archive and Hao payload, reuses completed downloads, embeds Hao, preserves optional unsupported platforms and registers **Xcode 27 via Hao** in Applications. Launch Xcode with that app. Apple Xcode and macOS files are downloaded separately from Apple and are not distributed in this repository.

The installer can check runtime prereleases independently of the installer version. A runtime archive contains its manifest and file inventory. The updater verifies the GitHub asset digest and payload compatibility. The pinned Beta 3 legacy exception applies only to its exact recorded binary and host identity. New builds should pass the host-cache ABI gate.

## Source and integration

| Path | Contents |
| --- | --- |
| `installer/` | SwiftUI installer and update interface |
| `scripts/` | Installation, embedding, translation, testing and packaging |
| `src/` | Launcher and native compatibility code |
| `source/hao-runtime/` | Editable integrated Hao source and tests |
| `source/nullmoth/` | Editable NullMoth translator snapshot and licenses |
| `patches/hao-runtime/` | Integration patch against the pinned Hao upstream |
| `releases/` | Runtime identities, inventories and download metadata |
| `third_party/` | Workspace MCP and tunnel helper sources and notices |
| `docs/` | Technical guides, diagnostics and evidence |

The source tree includes changes beyond the published Beta 3 binary. Rebuilding the current source does not reproduce that binary byte for byte. See [Hao provenance](source/hao-runtime/UPSTREAM.md) and [NullMoth provenance](source/nullmoth/UPSTREAM.md).

## Documentation

- [Status and build matrix](docs/STATUS.md)
- [Technical guide](docs/TECHNICAL-GUIDE.md)
- [Installer flow and runtime updates](docs/INSTALLER-FLOW.md)
- [Diagnostics and smoke tests](docs/DIAGNOSTICS.md)
- [Hao integration](docs/HAO-INTEGRATION.md)
- [Build, sign and notarize](docs/BUILDING-INSTALLER.md)
- [Source provenance](SOURCE.md) and [licenses](docs/LICENSING.md)
- [Contributing](CONTRIBUTING.md)

## Release artifacts

Runtime prereleases and installer releases are separate. The Beta 3 runtime link above does not include an installer PKG. Installer signing and notarization are documented in the build guide. Generated packages, Apple archives, caches and credentials are excluded from Git.
