# Installer Beta 4.9 release candidate

## Purpose

Beta 4.9 fixes the Xcode 26 asset fallback's missing device-type profile
database. The published Beta 4.8 fallback selected a Universal Xcode 26.5 XIP
and checked that its tools contained x86_64 slices. That did not install the
matching simulator device profiles required by `actool` when it thins an iOS
asset catalog.

## Installer change

During **Install & Resume**, the installer now resolves and validates the
Xcode 26.5 fallback before its privileged deployment transaction. It passes
the resolved Xcode 26 Developer directory to that transaction. When the
fallback is available, the administrator phase installs its compatible
device-type profiles under CoreSimulator's system profile directory and
retains replaced profiles in a dated backup. If Xcode, Simulator,
CoreSimulatorService, simdiskimaged, or simctl is active, the profile helper
stops without changing files; quit those processes and resume installation.

This profile step is separate from the user-local Xcode 26 private-framework
overlay. CoreSimulator reads device profiles from a fixed system path, so a
framework search-path overlay alone cannot provide them. The Xcode 26 tools
remain the asset-tool fallback; Xcode 27 remains the selected SDK and compiler.
This change does not enable the Xcode 27 Simulator service or iOS 27 runtime.

## Evidence and limits

- Native Xcode 26.5 `actool` and `ibtool` version queries pass when launched
  with the matching private-framework overlay.
- The current PyManager iOS device-SDK build passed storyboard compilation,
  source compilation, and linking. Xcode 26 `actool` failed at asset thinning
  with `Failed to find device type`.
- The host has 124 same-named Xcode 26 device-type profile bundles, but their
  contents differ from the Xcode 26.5 package. This explains why profile-name
  presence alone did not reproduce the earlier successful system state.
- The installer app and local unsigned PKG were rebuilt with the automatic
  profile step and checked for the bundled helper scripts. **A complete iOS
  build after the installer applies the profile set is still required.**

## Signed artifacts

The Beta 4.9 installer app and PKG were signed with Developer ID and
accepted by Apple notarization. Both tickets were stapled and validated.
Gatekeeper assessment passed for both. The post-install iOS build remains
unverified.

- `dist/Intel-Hao-Xcode27-Installer-0.2.0-beta4.9.app.zip`
- `dist/Intel-Hao-Xcode27-Installer-0.2.0-beta4.9.pkg`
- `dist/Intel-Hao-Xcode27-Installer-0.2.0-beta4.9.sha256`

## Earlier local artifacts

- `dist/Intel-Hao-Xcode27 Installer 0.2.0-beta4.9-local.app`
- `dist/Intel-Hao-Xcode27-Installer-0.2.0-beta4.9-Local-Unsigned.pkg`

The earlier local artifacts are ad-hoc or unsigned. Use the signed artifacts
listed above for distribution.

## Release checklist

1. Install the candidate on the maintainer Mac and approve its macOS
   administrator prompt while Xcode and simulator services are closed.
2. Verify that the Xcode 26 profile backup was created and the Xcode 26 profile
   set was installed.
3. Repeat clean unsigned Release builds for PyManager iOS and ChemSplash iOS;
   also rerun the BigTIFFViewer macOS smoke build to check for regressions.
4. Developer ID signing and Apple notarization of the app and PKG are complete.
5. Only after those checks, publish the signed artifacts as the next GitHub
   release. Beta 4.8 remains the latest published release until then.
