# Intel-Hao-Xcode27

Run Xcode 27 on Intel macOS with the Hao runtime. The project focuses on
building macOS and iOS device applications with the newer SDK. Compatibility
depends on the host cache, Xcode image and runtime payload. A working GUI
alone does not establish a successful build.

## Install

1. Obtain the installer from the project's GitHub Releases page.
2. Open the installer and choose **Install & Resume**. Review Apple's Xcode
   agreement and approve macOS administrator authorization when requested.
3. Launch **Xcode 27 via Hao** from Applications.

The installer obtains Apple Xcode and guest caches separately. Keep the
original XIP and backups for recovery. Installation modifies the Xcode bundle.
See [installation flow](docs/INSTALLER-FLOW.md) and
[diagnostics](docs/DIAGNOSTICS.md) before troubleshooting.

## Current scope

The documented successful builds include GeoDataConverter for macOS and
ChemSplash for the iOS device SDK on the tested Intel Tahoe host. They used
the exact runtime identified in the [test report](docs/BETA4-TEST-REPORT.md).
The default prebuilt manifest selects the published Beta 4 diagnostic runtime;
its host-cache ABI validation is not established, so it remains marked
diagnostic. Additional source changes require a rebuilt runtime and independent
validation. Simulator, signing and App Store submission have separate
requirements and are not established by an unsigned build.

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
