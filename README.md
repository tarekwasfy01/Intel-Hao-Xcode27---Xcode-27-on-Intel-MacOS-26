# Intel-Hao-Xcode27

An experimental, source-available project for launching **Xcode 27.2 (27B52)** on an **Intel Mac running macOS Tahoe 26.7.4 (25G424)** with the Hao ARM compatibility runtime. The current evidence supports a narrow prototype, not a general Xcode-on-Intel port.

## Current state

The installer has reached and launched Xcode's project UI on the maintainer's Intel Mac. Xcode's own System Components installation succeeded once. A repository SwiftUI fixture passed iOS device and Simulator SDK builds in an earlier run, and a separate isolated test embedded a self-contained Swift plug-in server using Apple's native Intel Command Line Tools linker. These older fixture results are not reproducible with the current source-built runtime: recent bounded storyboard and project probes timed out. No current real-project build pass is established.

The Xcode 27 simulator runtime is **not** working: iOS 26.5 remained at Preparing/Installing, and iOS 27.2 appeared Unavailable. Settings have opened in an earlier run but later crashed again. These are unresolved; an SDK build does not install or boot a simulator. See the [acceptance matrix](docs/STATUS.md) and [test evidence](docs/DIAGNOSTICS.md).

The refreshed Hao source is present on the local `main` branch, but no new
runtime archive is ready to publish. Its 16 compiled-in ABI tables target
macOS 27.2.1 / 26B131, not the installer's Tahoe 26.7.4 / 25G424 cache. The
release build now stops at this check before compiling or embedding. Plain
`x86_64` cache discovery works, but support for Macs without an `x86_64h` cache
is not validated until matching ABI tables and a runtime build are available.
See [status and build evidence](docs/STATUS.md).

## Latest local installer candidate

The **Alpha 17** installer (internal build `0.2.0-alpha17-preview3`) is Developer ID-signed and notarized. The user confirmed that installation succeeded on the second Mac. Download the [PKG, app ZIP, and checksums from GitHub Releases](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/v0.2.0-alpha17).

**Build-fix note:** Alpha 17 still pins the older Hao v5 runtime. The newer runtime that passed the recent iOS `actool`/SwiftUI fixture builds was tested separately and was not shipped in Alpha 17. On resume, an already Hao-embedded Xcode also keeps its existing runtime. Do not expect Alpha 17 to fix `actool` failures; see [runtime/build status](docs/STATUS.md).

The release contains the package SHA-256 and the notarized app ZIP. The package is named for the installer's GitHub update mechanism; its contents are the tested preview3 build.

## What the installer does

The English installer checks the pinned host/Xcode identity, obtains Xcode 27.2 and a matching Hao payload, reuses completed downloads and cache work where possible, embeds Hao into Xcode, preserves optional unsupported platform bundles, installs the **Xcode 27 via Hao** launcher, and can launch Xcode in the logged-in GUI session. It does not include Apple Xcode or macOS binaries in the repository. See [installer flow](docs/INSTALLER-FLOW.md).

The installer checks GitHub prereleases for a newer compatible Hao runtime. Runtime assets are selected by their upload/update time and asset ID, so replacing the `.tar.gz` asset under an existing runtime prerelease tag is detected as the newest build. The archive itself contains its runtime manifest; no separate manifest asset or release-tag bump is needed. The installer automatically reads GitHub's published asset SHA-256, verifies the download and embedded file inventory, and resumes from a completed cached archive. See [runtime update behavior](docs/INSTALLER-FLOW.md#github-runtime-updates).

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

Alpha 17 is an experimental release and contains the older Hao runtime. Beta 1 used the separately published `hao-v0.2.0-beta1-runtime` and must not be used because its update-version parser crashed. Beta 2 fixes that parser and adds a runtime-prerelease updater that detects replaced assets under the same tag. The current source-built Hao runtime has not passed the recent bounded storyboard and project-build probes, so the GitHub runtime asset has not been refreshed. Neither installer release establishes that the iOS Simulator runtime installs or boots; consult the status matrix before relying on those features.
