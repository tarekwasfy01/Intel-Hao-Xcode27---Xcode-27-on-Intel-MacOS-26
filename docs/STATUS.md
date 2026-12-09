# Project status

Last updated: 2026-12-09. This page summarizes verified results for the current Intel/Tahoe experiment. The detailed design and evidence are in [TECHNICAL-GUIDE.md](TECHNICAL-GUIDE.md), [DIAGNOSTICS.md](DIAGNOSTICS.md), and [EXPERIMENT-LOG.md](EXPERIMENT-LOG.md).

## Target identity

| Component | Tested identity |
| --- | --- |
| Host | Intel x86_64; macOS 26.7.4 (25G424) |
| Xcode | 27.2 (25400.63.5, 27B52) |
| Native cache in maintainer payload | x86_64h, UUID `196F330150DA380B8364BE52D4538D1B` |
| Guest cache | macOS 26.6.2 (25G83), Mac14,8, arm64e UUID `F2E86C53-6052-388B-BA71-5A0C9B569413` |

## Verified results

| Area | Result | Boundary |
| --- | --- | --- |
| Host preflight | PASS on the maintainer Intel Mac at 26.7.4 / 25G424 | Other Intel models/builds require validation |
| Xcode GUI | PASS: Xcode reached the project chooser and an opened project through the Hao launcher | Settings later crashed; GUI stability is unresolved |
| Xcode System Components | PASS once through Xcode's own UI | Not a repeated clean-host acceptance test |
| iOS SDK builds | PASS for the repository `HaoStress` SwiftUI fixture on `iphoneos` and `iphonesimulator`, Debug, arm64, unsigned | Compiles and links SDK products; no simulator runtime was installed or booted; not proof every project builds |
| Swift plug-in server | PASS in an isolated Xcode-like fixture: native Intel CLT clang/SDK relinked an ARM Swift plug-in server; output had x86_64 + ARM and `__HAO_MAIN` | Isolated linker/embedding test, not yet a second-Mac installer acceptance result |
| Installer signing | PASS: app signed Developer ID Application; PKG signed Developer ID Installer | Current local candidate only |
| Notarization | PASS: app and PKG Accepted, stapled and validated; `pkgutil` signature and Gatekeeper install/execute assessments passed | Does not establish successful installation on another Mac |
| x86-only host cache path | Implemented: detect cache UUID mismatch, regenerate host-specific skeletons, verify coverage before any Xcode write | Reporter MacPro6,1 / Ivy Bridge result is still unverified |
| Simulator runtime | FAIL / unresolved: iOS 26.5 stuck at Preparing/Installing; iOS 27.2 Unavailable | Excluded from alpha claims |
| Settings | UNRESOLVED: opened in an earlier run; later opening caused Xcode crash | No fix accepted |
| Second-Mac installation | PASS: user confirmed the Alpha17 preview3 installer completed successfully on the other Mac | User-reported acceptance; no detailed second-host diagnostics supplied |

## Alpha17 preview3 candidate

The **Alpha 17** release contains installer build **0.2.0-alpha17-preview3**. The user confirmed the installation succeeded on the second Mac. The app and PKG were signed with Developer ID; Apple's notarization submissions were **Accepted**, the PKG staple validated, and package signature/Gatekeeper checks passed on the maintainer host.

| Artifact | SHA-256 |
| --- | --- |
| `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.pkg` | `887a30f6e23420d27d6dddd8defc6d44fce3e7f65d6febd0f0b4d313adbad91` |
| `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.app.zip` | `6ab19ad5a613ea013a24630af88bccb562a35966ee884ac8f12bfeda1b45d577` |

The GitHub release is tagged `v0.2.0-alpha17`. The PKG asset uses the versioned filename expected by the installer's self-update feature. It is the same byte-for-byte package as the local preview3 artifact; verify its checksum after downloading. The app ZIP is the notarization-accepted preview3 app archive. GitHub also provides source archives for the release tag.

## Build and translation evidence

The `HaoStress` fixture successfully built through `scripts/xcodebuild-hao.sh` for both the iOS device and iOS Simulator SDK. The successful commands compiled SwiftUI `@State` macros, eight Swift worker files, Objective-C++, generated asset symbols and the asset catalog, then linked and validated each app. These were SDK builds; the Simulator runtime was not launched. Release/archive signing, PyManager's production scheme and general third-party project compatibility are not established.

NullMoth v5 providers have passed narrow isolated checks, including a C provider and a CoreSVG provider in the ARM guest. A Swift-heavy IconComposerFoundation provider crashed `ictool`; the provider was subsequently rejected by validation and the tested `ictool --help` invocation succeeded through Hao JIT. This does not establish full Icon Composer or general developer-tool functionality. See [diagnostic evidence](DIAGNOSTICS.md#xcode-27-build-and-tool-smoke-tests).

## Host cache UUID fallback

The shipped skeleton manifest records an x86_64h host cache UUID. On a host that has only a plain x86_64 cache, the installer now selects the native cache and regenerates its linker skeletons for that cache before modifying Xcode. It validates image coverage before proceeding. This is designed to avoid rejecting a host solely because its cache UUID differs; it has not yet been confirmed on the issue reporter's MacPro6,1. See [the cache mismatch runbook](DIAGNOSTICS.md#host-dyld-cache-uuid-mismatch) and [issue evidence](EXPERIMENT-LOG.md#x86_64-only-host-cache-fallback).

## Next acceptance steps

1. Complete USB installation and launch testing on the second Intel Mac; record exact OS, Xcode, installer build and first failed command if any.
2. Verify GUI Terminal handoff, admin authorization, resume behavior and creation/use of the Applications launcher.
3. Have the issue reporter test the x86_64-only cache path; record generated skeleton coverage and embed outcome without collecting private credentials or raw personal data.
4. Keep Settings and simulator results marked unresolved until repeatable acceptance passes.
5. Keep simulator support and Settings stability marked unresolved; neither was covered by the second-Mac installer success.

Never commit Apple software, private signing material, dyld caches, simulator runtimes, credentials, raw crash reports or unredacted user logs.
