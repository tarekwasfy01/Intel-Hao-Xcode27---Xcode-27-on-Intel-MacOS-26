# Xcode 27 on Intel — iOS 27 SDK Builds for Intel Macs

**Keep an Intel Mac in the modern iOS build pipeline.** Intel-Hao-Xcode27 combines Xcode 27 with Hao so an Intel Mac can run Apple's ARM-only Xcode tools. The goal is practical: preserve Intel hardware as a host for compiling iOS apps with current SDKs. A device-and-Simulator-SDK fixture has built before; the current runtime regression and exact release scope are documented below.

Apple says that, starting in **April 2027**, apps uploaded to App Store Connect must be built with the iOS 27 and iPadOS 27 SDKs or later ([Apple Developer announcement](https://developer.apple.com/news/?id=k1mtkt1k)). This project targets developers who want to keep an existing Intel Mac involved in that transition instead of replacing it solely to obtain a newer Xcode build host.

The practical goal is an **Intel SDK build machine**. Simulator execution, device testing, signing, and upload are separate pipeline stages and can be performed with a physical iPhone, another Mac, or compatible distribution tools. This project does not claim that those stages are all integrated or validated here.

## What has been demonstrated

- Xcode 27.2 has launched through Hao on an Intel Mac running macOS Tahoe 26.7.4, reached the project UI, and opened projects.
- Xcode's own System Components installation completed once through the GUI.
- A `HaoStress` SwiftUI fixture previously built and linked for both the iOS device SDK and iOS Simulator SDK. That run compiled SwiftUI state macros, Swift workers, Objective-C++, generated asset symbols, and the asset catalog.
- An isolated plug-in-server embedding check also passed using Apple's native Intel Command Line Tools linker.

These are real technical milestones, beyond merely opening Xcode. The fixture result came from a separate runtime candidate, however; it is **not currently reproducible with the source-built runtime or the runtime in the published installer**. No current real-project build, production archive, signing, upload, or App Store submission has been verified. See the [evidence and acceptance matrix](docs/STATUS.md) and [detailed build logs](docs/DIAGNOSTICS.md).

## Pipeline status

| Pipeline stage | Current status | Practical route |
| --- | --- | --- |
| Build with the iOS 27 SDK | Previously passed on the `HaoStress` fixture; current runtime regression is unresolved | Build on Intel after a compatible runtime is available |
| Simulator runtime | Unavailable or stuck during installation | Test on a physical iPhone, another Mac, or a remote Mac |
| Device testing | Not part of the verified installer result | Use a connected iPhone or a separate test host |
| Archive, signing, and export | Production project flow not verified | Xcode 27 / `xcodebuild` plus a compatible signing setup |
| Upload and distribution | Not verified by this project | Transporter or the App Store Connect API, then TestFlight/App Store Connect |

The lack of a local Simulator does not by itself prevent an SDK device build. The current blocker is that the newer runtime candidate does not yet pass repeatable builds; the released installer still uses an older runtime. The refreshed Hao source is on the local `main` branch, but a new runtime archive is not ready to publish: its 16 compiled-in ABI tables target macOS 27.2.1 / 26B131 rather than Tahoe 26.7.4 / 25G424. The release builder now detects this mismatch and stops before producing an incompatible payload. See [runtime and cache status](docs/STATUS.md).

For Macs with only a plain `x86_64` dyld cache and no `x86_64h` cache, the installer can identify the cache and relink Xcode skeletons, but a matching runtime has not been validated yet.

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
