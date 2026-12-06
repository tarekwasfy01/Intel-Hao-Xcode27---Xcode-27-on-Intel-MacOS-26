# Intel-Hao-Xcode27

An experimental installer for running **Xcode 27.2 (27B52)** through Hao on
**Intel macOS Tahoe 26.7.4 (25G424)**.


## Download the latest signed installer:

[https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/download/v0.2.0-alpha15/Intel-Hao-Xcode27-Installer-0.2.0-alpha15-DeveloperID.app.zip](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/download/v0.2.0-alpha15/Intel-Hao-Xcode27-Installer-0.2.0-alpha15-DeveloperID.pkg)

## Info

Install the PKG, open **Intel-Hao-Xcode27 Installer**, then choose
**Install & Resume**. Review Apple's Xcode and SDK Agreement when prompted.
After setup, open **Xcode 27 via Hao** from Applications.

The project has reached the Xcode project window and Settings on Intel.
The Alpha 15 license flow worked on a second Mac. Full project builds,
Simulator installation, and the complete developer tool workflow remain
experimental. See the [status matrix](docs/STATUS.md).

## One repository

| Directory | Source and entry point |
| --- | --- |
| [installer/](installer/) | Swift installer UI, progress display, authorization, and release updates |
| [scripts/](scripts/) | Installer phases, Hao payload builder, launch, translation, and packaging |
| [src/](src/) | Intel launcher and NullMoth ABI compatibility code |
| [third_party/hao-runtime/](third_party/hao-runtime/) | Complete Hao tree with our Tahoe changes already applied, including the NullMoth provider bridge |
| [third_party/nullmoth/](third_party/nullmoth/) | Editable NullMoth ARM 2.7.0 translator and interpreter sources used by this installer, plus locally pinned LLVM tools |
| [third_party/](third_party/) | Source and licenses for the optional Workspace MCP and tunnel helpers |
| [releases/](releases/) | Exact build identities, release URLs, and checksums for downloadable dependencies |

The installer obtains Xcode and the macOS guest cache on the target Mac.
Hao translates ARM code while Xcode runs. Skeletons are keyed to the exact
original Mach-O bytes and are used to embed Intel entry points. Hao's AOT
worker caches eligible images after actual runtime use. The optional
NullMoth translation workflow creates separate, hash-bound providers, which
Hao can reject and fall back from when it needs to use its guest loader.

## Build from source

The [build guide](docs/BUILDING-INSTALLER.md) covers the exact prebuilt Hao
payload, building a fresh Hao payload from this checkout, generating the
installer App and PKG, Developer ID signing, and Apple notarization. Neither
runtime source is fetched by the project build. Apple binaries, downloaded
tool dependencies, and generated builds are kept outside the source tree.

- [Installer flow and recovery](docs/INSTALLER-FLOW.md)
- [Technical guide and diagnosis](docs/TECHNICAL-GUIDE.md)
- [Hao integration](docs/HAO-INTEGRATION.md)
- [NullMoth integration and source provenance](third_party/nullmoth/UPSTREAM.md)
- [Licenses and distribution terms](docs/LICENSING.md)
- [Contributing](CONTRIBUTING.md)
