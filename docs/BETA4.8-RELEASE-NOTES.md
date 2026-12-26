# Installer Beta 4.8

Installer **0.2.0-beta4.8** fixes the Xcode 26 asset-tool fallback on Intel
Macs. Apple's release list contains both Apple-Silicon-only and Universal XIP
entries for Xcode 26.5. The bundled xcodes installer can select the first
entry, which was ARM-only and unusable on the Intel host.

The installer now refreshes the xcodes release list, filters the requested
release to its x86_64-capable Universal entry, and keeps any earlier ARM-only
app/archive out of the active fallback cache. It continues to validate the
architecture of `actool`, `ibtool`, `ibtoold`, and `clang-stat-cache` before
using Xcode 26 as the host-tool fallback. Xcode 27.2 remains the selected SDK
and compiler.

## Validation

- The old Xcode 26.5 Apple-Silicon XIP was confirmed to contain ARM64-only
  asset tools.
- The corrected installer downloaded and expanded Apple's Xcode 26.5
  Universal XIP.
- All four required tools report `x86_64 arm64`; the native Xcode 26 finder
  returned the cached Developer directory successfully.
- Installer app and PKG are signed with Developer ID, accepted by Apple's
  notary service, stapled, and pass their final validation checks.
- The Beta 4.8 installer has not yet been accepted on the second Mac.

The installer continues to use the published Beta 4 Hao runtime. Its manifest
marks host-cache ABI compatibility as unverified. Notarization verifies the
distribution signature and submitted package; it does not clear that runtime
compatibility status or imply that the prior project build results were
repeated with Beta 4.8.

## Assets

- `Intel-Hao-Xcode27-Installer-0.2.0-beta4.8-DeveloperID.pkg`
- `Intel-Hao-Xcode27-Installer-0.2.0-beta4.8-DeveloperID.app.zip`
- `Intel-Hao-Xcode27-Installer-latest-DeveloperID.pkg` (byte-identical cask
  alias)
- `Intel-Hao-Xcode27-Installer-0.2.0-beta4.8-DeveloperID.sha256`
