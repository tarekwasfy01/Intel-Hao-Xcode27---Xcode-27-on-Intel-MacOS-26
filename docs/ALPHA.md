# Alpha installer

The current source is an experimental installer for Xcode 27.2 (25400.63.5, 27B52) on Intel macOS Tahoe 26.7.4 (25G424), using Hao. It is not a supported Xcode port and does not promise broad compatibility with Xcode projects or developer tools.

## Included

- English SwiftUI installer with progress, resumable phases, local diagnostics and an interactive Terminal path for Apple and administrator prompts.
- Matching Hao runtime payload and guest-cache selection for the pinned host/Xcode identity.
- Hao embedding for the Xcode launcher and scanned ARM program images. Skeletons are image-specific embedding metadata, not pretranslated machine code.
- Native-linker smoke test and self-contained Swift plug-in server embedding for the iOS macro path. Missing iOS platform/server files are treated as optional; linker failures include child-process diagnostics.
- Host cache UUID fallback: regenerate and validate local skeletons against the target host's native cache before any Xcode modifications when the distributed cache identity does not match.
- The user-facing **Xcode 27 via Hao** launcher and a usage-aware AOT workflow. Optional NullMoth provider generation remains experimental and separate from Hao's normal JIT path.
- Integrated Hao and NullMoth sources, notices and licensing references in this repository.

The installer modifies the Xcode bundle in place. Keep an untouched Apple XIP for restoration. The alpha does not install a simulator runtime, ship Xcode 26 frameworks, alter SIP/AMFI, or repair Apple's private simulator service.

## Verified build and installer evidence

On the maintainer Intel Mac, the `HaoStress` SwiftUI fixture built through Hao for both the generic iOS device SDK and the iOS Simulator SDK (Debug, arm64, unsigned). A separate isolated fixture successfully relinked an ARM Swift plug-in server with the native Intel Apple Command Line Tools linker and validated its universal slices and `__HAO_MAIN` segment. The local Alpha17 preview3 app/PKG passed Developer ID signing, Apple notarization, staple validation and Gatekeeper checks.

These results do **not** prove simulator installation/boot, release archives, arbitrary project builds, or a successful second-Mac installation. iOS 26.5 remained at Preparing/Installing, iOS 27.2 appeared Unavailable, and Settings crashed in later runs. See [STATUS.md](STATUS.md) and [DIAGNOSTICS.md](DIAGNOSTICS.md).

## Local Alpha17 preview3 artifacts

The signed/notarized app ZIP and PKG are local files in `dist/`, not committed or published as a GitHub Release. Apple accepted both notarization submissions on 2026-12-09; staples and Gatekeeper checks passed.

- PKG: `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.pkg` — SHA-256 `887a30f6e23420d27d6dddd8defc6d44fce3e7f65d6febd0f0b4d313adbad91`
- App ZIP: `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.app.zip` — SHA-256 `6ab19ad5a613ea013a24630af88bccb562a35966ee884ac8f12bfeda1b45d577`

The issue-reporter host cache fallback and Swift linker changes are being documented and committed as source; they do not change these existing signed binaries. Rebuild and re-notarize before distributing binaries built from the updated source.

A public binary release remains pending the second-Mac test and explicit approval. Refer to [the distribution procedure](TECHNICAL-GUIDE.md#11-signing-and-notarization-for-a-github-download) for rebuilding after source changes.
