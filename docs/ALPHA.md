# Alpha and Beta installer status

This page describes the alpha installer and the scope proven so far. The
project's purpose is to keep Intel Macs useful as modern iOS SDK build hosts
by running Xcode 27 through Hao. A SwiftUI fixture has already built for both
the iOS device and Simulator SDKs, so this has progressed beyond launching the
Xcode GUI. The current published installer does not include that fixture's
newer runtime, and repeatable builds, production archives, Simulator use, and
distribution are not yet established. It is not a supported, general-purpose
Xcode port; check the evidence below before adopting it for a release pipeline.

## Included

- English SwiftUI installer with progress, resumable phases, local diagnostics and an interactive Terminal path for Apple and administrator prompts.
- Matching Hao runtime payload and guest-cache selection for the pinned host/Xcode identity.
- Hao embedding for the Xcode launcher and scanned ARM program images. Skeletons are image-specific embedding metadata, not pretranslated machine code.
- Native-linker smoke test and self-contained Swift plug-in server embedding for the iOS macro path. Missing iOS platform/server files are treated as optional; linker failures include child-process diagnostics.
- Host cache UUID fallback: regenerate and validate local skeletons against the target host's native cache before any Xcode modifications when the distributed cache identity does not match.
- The user-facing **Xcode 27 via Hao** launcher and a usage-aware AOT workflow. Optional NullMoth provider generation remains experimental and separate from Hao's normal JIT path.
- Integrated Hao and NullMoth sources, notices and licensing references in this repository.

The installer modifies the Xcode bundle in place. Keep an untouched Apple XIP for restoration. The alpha does not install a simulator runtime, ship Xcode 26 frameworks, alter SIP/AMFI, or repair Apple's private simulator service.

## Beta 1 changes under validation

- Pins the separately published `hao-v0.2.0-beta1-runtime` prerelease. This runtime carries the tested `xcode27_ibtoold_compat` implementation used by the recorded iOS SDK fixture builds.
- On resume, compares the embedded `libhao.dylib` with the selected payload. A mismatch triggers restoration from the cached Apple XIP and a fresh embed instead of silently preserving the old runtime.
- Recognizes prior `0.2.0-alphaN-previewM` versions in the GitHub update check.

The Beta 1 app and PKG passed package audit, Developer ID signing, notarization, staple validation and Gatekeeper assessment, but the installer crashed at launch in its update-version parser. Do not use Beta 1. Beta 2 applies the UTF-16 range fix and is published as the latest installer release: [`v0.2.0-beta2`](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/v0.2.0-beta2). It includes the Developer ID app ZIP, PKG, and `SHA256SUMS.txt`; the files are the same notarized artifacts prepared for USB testing. The later Hao source refresh on `main` has not been rebuilt into Beta 2.

## Beta 2 source changes under validation

- Adds a GUI check and install action for compatible Hao runtime prereleases.
- Detects a replaced runtime asset under the same prerelease tag by comparing
  GitHub's current asset digest and upload metadata; the release tag does not
  have to change.
- Uses the embedded archive manifest and existing resumable installer path.
  The GUI obtains GitHub's SHA-256 automatically, verifies the downloaded
  archive and its per-file inventory, and does not ask the user to enter a
  checksum.
- Uses the GitHub asset ID to break upload-time ties and removes a forced
  bundle-resource unwrap from the update-check path.

These changes are included in the published Beta 2 installer. The runtime
prerelease updater still needs an end-to-end live-asset check on the second Mac.
Beta 2 does not claim Simulator runtime support or general success for all
project builds; Simulator installation, Settings stability and full
`actool`/`ibtoold` workflows remain unresolved or incompletely validated.

## Verified build and installer evidence

On the maintainer Intel Mac, the `HaoStress` SwiftUI fixture built through Hao for both the generic iOS device SDK and the iOS Simulator SDK (Debug, arm64, unsigned). A separate isolated fixture successfully relinked an ARM Swift plug-in server with the native Intel Apple Command Line Tools linker and validated its universal slices and `__HAO_MAIN` segment. The local Alpha17 preview3 app/PKG passed Developer ID signing, Apple notarization, staple validation and Gatekeeper checks.

These results do **not** prove simulator installation/boot, release archives, arbitrary project builds, or a successful second-Mac installation. iOS 26.5 remained at Preparing/Installing, iOS 27.2 appeared Unavailable, and Settings crashed in later runs. See [STATUS.md](STATUS.md) and [DIAGNOSTICS.md](DIAGNOSTICS.md).

## Local Alpha17 preview3 artifacts

The signed/notarized app ZIP and PKG are published in GitHub Release [`v0.2.0-alpha17`](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/v0.2.0-alpha17). The package asset is named for the installer's self-update lookup and contains the tested preview3 build. Apple accepted both notarization submissions on 2026-12-09; the PKG staple and Gatekeeper checks passed. The user confirmed that installation succeeded on the second Mac.

- PKG: `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.pkg` — SHA-256 `887a30f6e23420d27d6dddd8defc6d44fce3e7f65d6febd0f0b4d313adbad91`
- App ZIP: `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.app.zip` — SHA-256 `6ab19ad5a613ea013a24630af88bccb562a35966ee884ac8f12bfeda1b45d577`

The source and documentation are on the `main` branch. The release includes the PKG, app ZIP, and checksum file; GitHub also provides source archives for the release tag. The separately downloaded Hao payload remains pinned to the existing release URL in `releases/prebuilt-tahoe.json`. Refer to [the distribution procedure](TECHNICAL-GUIDE.md#11-signing-and-notarization-for-a-github-download) before building future binaries.

**The published Alpha 17 package does not include the newer runtime used by
the passing iOS SDK fixture builds.** Its manifest still points to the older
Alpha 6 v5 runtime archive, and a resume of an already Hao-embedded Xcode
keeps that installation's current runtime. The `iosbuild-alpha17` archive is
only a local candidate; it was not published as the payload for this release.
Consequently, do not claim that Alpha 17 fixes `actool` build failures. See
[the runtime comparison](STATUS.md#alpha17-preview3-candidate).
