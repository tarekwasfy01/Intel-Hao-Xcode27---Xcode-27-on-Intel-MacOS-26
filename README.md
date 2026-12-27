# Intel-Hao-Xcode27

Run Xcode 27 on Intel macOS with the Hao runtime. The project has moved beyond
a GUI-only demonstration: the published Beta 4 runtime has completed real
macOS and iOS device Release builds on the maintainer's Intel Tahoe host.
Compatibility still depends on the host cache, Xcode image and runtime payload;
see the exact scope and limitations below.

## Verified builds

Using the published **Hao Beta 4 build-tested runtime** with Xcode 27.2
(27B52) on Intel macOS 26.7.4 (25G424), unsigned Release builds completed for:

- **BigTIFFViewer — macOS**
- **PyManager — iOS device SDK**
- **ChemSplash — iOS device SDK**

These builds used the project's Xcode 26.5 asset-tool fallback and a local
CoreDevice client overlay alongside the Xcode 27 SDK/compiler. This is concrete
evidence that an Intel Mac can build real apps with the newer toolchain; it is
not a claim that every Xcode tool works or every project is compatible. The
Xcode 27 Simulator service remains unavailable on this host. See the
[runtime build evidence](docs/BETA4-BUILD-TESTED-RUNTIME.md) and
[compatibility matrix](docs/COMPATIBILITY-MATRIX.md) for the full details.

Earlier Beta 3 runtime tests also recorded successful builds for
GeoDataConverter (macOS), BigTIFFViewer (macOS and iOS device), ChemSplash
(macOS and iOS device), NTFSWriter, MapsDownloader, OceanMapDownloader,
StarMapDownloader, VRAMDisk and Ballistics. These are historical results from
a different runtime and test run; they are not Beta 4 validation.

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

1. Obtain the installer from the project's GitHub Releases page.
2. Open the installer and choose **Install & Resume**. Review Apple's Xcode
   agreement and approve macOS administrator authorization when requested.
3. Launch **Xcode 27 via Hao** from Applications.

The installer obtains Apple Xcode and guest caches separately. Keep the
original XIP and backups for recovery. Installation modifies the Xcode bundle.
See [installation flow](docs/INSTALLER-FLOW.md) and
[diagnostics](docs/DIAGNOSTICS.md) before troubleshooting.

## Current scope

The current installer release is **0.2.0 Beta 4.8**. It fixes Xcode 26 asset
fallback selection on Intel: the installer now chooses Apple's Universal XIP
instead of the ARM-only duplicate and accepts the fallback only after
`actool`, `ibtool`, `ibtoold`, and `clang-stat-cache` pass the x86_64 check.
The Universal fallback was downloaded and validated on the maintainer's Intel
Tahoe host. Beta 4.8 is Developer ID signed and Apple notarized. Its Hao
runtime is the separately published Beta 4 build-tested archive; the runtime
manifest still marks host-cache compatibility as unverified. The project
build results above belong to that runtime and the maintainer-host setup, not
to every runtime/source revision or a clean Mac. Simulator support, signing
the built apps, App Store validation/upload, and compatibility with other
host cache UUIDs (including plain x86_64-only pre-AVX2 caches) remain
unestablished.

See [Beta 4.8 release notes](docs/BETA4.8-RELEASE-NOTES.md) for the exact
installer change and validation scope.

**Next installer candidate:** Beta 4.9 adds automatic installation of the
matching Xcode 26.5 CoreSimulator device profiles when the native Xcode 26
asset fallback is prepared. This addresses an `actool` failure during iOS
asset thinning. The local candidate is not yet a verified release: a full iOS
build after applying those profiles is still pending. The app and PKG are
Developer ID signed and Apple notarized. See [Beta 4.9 candidate notes](docs/BETA4.9-RELEASE-CANDIDATE.md).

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
