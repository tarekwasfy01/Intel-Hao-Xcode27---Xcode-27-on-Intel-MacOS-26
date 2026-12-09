# Intel-Hao-Xcode27

An experimental, source-available project for launching **Xcode 27.2 (27B52)** on an **Intel Mac running macOS Tahoe 26.7.4 (25G424)** with the Hao ARM compatibility runtime. The current evidence supports a narrow prototype, not a general Xcode-on-Intel port.

## Current state

The installer has reached and launched Xcode's project UI on the maintainer's Intel Mac. Xcode's own System Components installation succeeded once. A repository SwiftUI fixture now builds for both the generic iOS device SDK and the iOS Simulator SDK through Hao, including Swift macros and asset catalogs. A separate isolated test successfully embedded a self-contained Swift plug-in server using Apple's native Intel Command Line Tools linker.

The Xcode 27 simulator runtime is **not** working: iOS 26.5 remained at Preparing/Installing, and iOS 27.2 appeared Unavailable. Settings have opened in an earlier run but later crashed again. These are unresolved; an SDK build does not install or boot a simulator. See the [acceptance matrix](docs/STATUS.md) and [test evidence](docs/DIAGNOSTICS.md).

## Latest local installer candidate

The locally built **0.2.0-alpha17-preview3** app and PKG were signed with Developer ID, accepted by Apple's notarization service, stapled, and passed the recorded Gatekeeper/signature checks on 2026-12-09. They are local test artifacts, **not a published GitHub Release**. A second-Mac installation test remains outstanding.

- PKG SHA-256: `887a30f6e23420d27d6dddd8defc6d44fce3e7f65d6febd0f0b4d313adbad91`
- App ZIP SHA-256: `6ab19ad5a613ea013a24630af88bccb562a35966ee884ac8f12bfeda1b45d577`

The corresponding files are in the maintainer's local `dist/` folder and are intentionally not committed. Do not treat this repository update as publication of that candidate.

## What the installer does

The English installer checks the pinned host/Xcode identity, obtains Xcode 27.2 and a matching Hao payload, reuses completed downloads and cache work where possible, embeds Hao into Xcode, preserves optional unsupported platform bundles, installs the **Xcode 27 via Hao** launcher, and can launch Xcode in the logged-in GUI session. It does not include Apple Xcode or macOS binaries in the repository. See [installer flow](docs/INSTALLER-FLOW.md).

Hao executes ARM guest code with its JIT. The distributed skeletons are embedding/linker metadata; they are not pretranslated copies of every Xcode binary. An optional, separate NullMoth provider workflow is experimental and may be rejected by Hao in favor of its regular JIT. Details and limits are in the [technical guide](docs/TECHNICAL-GUIDE.md).

## Repository map

| Path | Contents |
| --- | --- |
| `installer/` | SwiftUI installer, progress, authorization, update and support UI |
| `scripts/` | Install phases, Hao payload preparation, Xcode embedding, launch, translation, builds and packaging |
| `src/` | Intel launcher and NullMoth ABI compatibility code |
| `source/hao-runtime/` | Integrated Hao source tree with project changes and upstream notices |
| `source/nullmoth/` | Editable NullMoth translator/interpreter sources and provenance |
| `third_party/` | Optional Workspace MCP and tunnel helper source/notices |
| `releases/` | Pinned build identities, dependency URLs and checksums |
| `docs/` | Installation, technical design, test evidence, diagnosis and contribution guides |

See [SOURCE.md](SOURCE.md) and [LICENSING.md](docs/LICENSING.md) for source provenance and applicable licenses.

## Documentation

- [Project status and verified builds](docs/STATUS.md)
- [Alpha scope and known limitations](docs/ALPHA.md)
- [Detailed technical guide](docs/TECHNICAL-GUIDE.md)
- [Installer flow and resume behavior](docs/INSTALLER-FLOW.md)
- [Diagnostic runbook and smoke-test results](docs/DIAGNOSTICS.md)
- [Experiment log and evidence ledger](docs/EXPERIMENT-LOG.md)
- [Acceptance plan](docs/TEST_PLAN.md)
- [Build, sign and notarize from source](docs/BUILDING-INSTALLER.md)
- [Contributing](CONTRIBUTING.md)

## Build from source

Start with [the build guide](docs/BUILDING-INSTALLER.md). It documents the pinned Hao payload, rebuilding the combined runtime sources, creating the app and PKG, and Developer ID signing/notarization. Apple software, downloaded Xcode archives, dyld caches, credentials and generated distribution artifacts remain outside Git.

## Release policy

This update refreshes source and documentation only. It does not create a tag or GitHub Release. Alpha status and unresolved acceptance items must be reviewed before publishing a binary.
