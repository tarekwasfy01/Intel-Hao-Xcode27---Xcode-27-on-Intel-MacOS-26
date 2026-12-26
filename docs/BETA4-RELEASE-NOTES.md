# Beta 4 runtime and installer Beta 4.7

Installer **0.2.0 Beta 4.7** is the current GitHub Latest release. Its
installation completed on the maintainer's Intel Tahoe host, according to the
maintainer. The tested runtime is published separately as the
[Hao Beta 4 build-tested runtime](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/hao-v0.2.0-beta4-build-tested).

## Successful real-project builds

With Xcode 27.2 (27B52) on Intel macOS 26.7.4 (25G424), unsigned Release
builds completed for:

- BigTIFFViewer — macOS
- PyManager — iOS device SDK
- ChemSplash — iOS device SDK

The build route used Xcode 27 SDK/compiler with Xcode 26.5 asset tools and a
local CoreDevice client overlay. The installer prepares those optional local
resources when available. Runtime archive and `libhao.dylib` hashes, plus the
validation scope, are recorded in
[BETA4-BUILD-TESTED-RUNTIME.md](BETA4-BUILD-TESTED-RUNTIME.md).

## Boundaries

These are unsigned build results, not proof of app signing, archive/export,
App Store Connect upload, or universal compatibility. Xcode 27 Simulator
discovery and service operation remain unavailable on the tested host. The
published runtime's host ABI cache validation remains marked
`unverified-cache-mismatch`; other cache UUIDs and plain x86_64-only/pre-AVX2
hosts have not been validated. The newer source snapshot on `main` is not the
source used to build the published runtime archive; rebuild and test a runtime
before claiming source/runtime parity.

Historical Beta 3 project results are listed separately in
[STATUS.md](STATUS.md) and must not be attributed to the Beta 4 runtime.
