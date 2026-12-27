# Intel-Hao-Xcode27 Beta 4.13

## Post-install test results

After installation on the maintainer's Intel Mac, ChemSplash iOS Release
and OceanMapDownloader macOS Release passed. ChemSplash iOS Debug also
passed. PyManager iOS Release timed out after 360 seconds during storyboard
compilation. All tests disabled signing and explicitly enabled the
Swift plugin sandbox workaround for trusted local source. These results
do not establish clean-host or Simulator compatibility.

## What changed

- Restores Hao-translated Xcode 27 asset compilation as the default CLI
  build route. The native Xcode 26.5 asset route is available through
  `INTEL_HAO_ASSET_BACKEND=xcode26`.
- Avoids replacing system CoreSimulator frameworks by default. The existing
  backed-up host repair is opt-in through
  `INTEL_HAO_INSTALL_NATIVE_ASSET_HOST=YES`.
- Retains preparation of matching legacy device profiles from the local
  Xcode 26.5 fallback when available.

## Verified scope

On Intel macOS 26.7.4 (25G424), Xcode 27.2 (27B52) completed a full
ChemSplash generic iOS device Debug build using the installed Hao payload.
The output contains an arm64 executable and Assets.car. A subsequent
incremental run completed as well. The local test explicitly disabled the
Swift plugin sandbox for trusted source and disabled code signing.

Beta 4.11's native asset route failed PyManager and ChemSplash iOS Release
builds with no available simulator runtimes. Beta 4.13 has not yet been
validated by a clean install on a second Mac. Other Release projects,
simulator boot, signing and App Store upload remain unverified.

The Hao archive is unchanged from the Beta 4 build-tested payload. Its
manifest still records host-cache compatibility limitations. Installer
notarization does not certify Xcode build compatibility.

## Installation

Download the Developer ID signed and Apple-notarized PKG, or extract the
installer app ZIP. Choose Install & Resume, review the Xcode agreement and
authorize the required system changes. Launch Xcode 27 via Hao from
Applications. Apple Xcode and guest caches are downloaded separately.

When reporting a problem, include the macOS build, CPU model and redacted
installer/build log. Do not include credentials or private keys.
