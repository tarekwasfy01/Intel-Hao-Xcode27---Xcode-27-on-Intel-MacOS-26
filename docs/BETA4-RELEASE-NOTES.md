# Intel-Hao-Xcode27 Installer 0.2.0-beta4 — local candidate

This is a local installer candidate. Nothing in this document means a GitHub
release or hardware-verified runtime.

## Changes in this candidate

- Installer and runtime update selection use a strict numeric prerelease
  ordering. Dotted revisions such as `beta3.5` and `beta3.10` are recognized;
  malformed installed versions do not trigger automatic replacement.
- GitHub release metadata is read across API pagination. Runtime prereleases
  are ordered by their runtime tag, then upload time and asset ID for ties.
  Published asset SHA-256 and sidecar manifest checks remain required.
- Simulator profile edits are opt-in and separate from the Xcode/device-build
  installation path.
- Support-report redaction now covers more localized identifiers, user paths,
  network labels, URL query values, and multiline credential blocks.
- The bundle includes the existing licensed Hao and NullMoth source. It still
  selects the previously published Beta 3 Hao binary; this installer change
  does not build a new Hao runtime.

## Not established

- Xcode 27 launch or successful macOS/iOS builds on this host.
- AMFI behavior for every embedded Xcode helper on OCLP systems.
- A compatible runtime ABI table for 25G429, 25G342, 25D125, or a plain
  x86_64-only cache.
- iOS Simulator operation, Developer ID distribution signing, or notarization.

The local app was built and ad-hoc signed. An unsigned local PKG and source
archive were also built, with SHA-256 sidecars. The app ZIP and source ZIP pass
archive integrity checks. The PKG has no signature. No Developer ID identity
was available in the local keychain, so the app and PKG are not notarized. Do
not distribute these candidates as signed releases.
