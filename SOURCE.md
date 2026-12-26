# Source and licenses

This repository contains the installer, its Intel launcher, and the source of
the Hao and NullMoth components used by the installer. Start here to locate
the code, build entry points, and applicable license notices.

| Component | Source | License and provenance |
| --- | --- | --- |
| Installer and launcher | [Swift UI](installer/), [installer scripts](scripts/), [native launcher and ABI support](src/) | [Project MIT license](LICENSE) |
| Hao | [Complete patched tree](source/hao-runtime/), [runtime implementation](source/hao-runtime/src/), [headers](source/hao-runtime/include/), [tools](source/hao-runtime/tools/), [Makefile](source/hao-runtime/Makefile) | [MIT license](source/hao-runtime/LICENSE), [notice](source/hao-runtime/NOTICE.md), [pinned upstream and local changes](source/hao-runtime/UPSTREAM.md) |
| NullMoth ARM 2.7.0 | [Complete used package tree](source/nullmoth/), [translator and interpreter](source/nullmoth/lib/arm2x86/), [alternate translator variant](source/nullmoth/lib/arm2x86-g1037/) | [PolyForm Noncommercial 1.0.0](source/nullmoth/LICENSE), [notice](source/nullmoth/NOTICE), [LLVM license](source/nullmoth/licenses/LLVM-LICENSE.txt), [local changes and provenance](source/nullmoth/UPSTREAM.md) |
| NullMoth Liberator Beta 12 | [Vendored translator reference source](source/nullmoth-liberator-beta12/) | [PolyForm Noncommercial license](source/nullmoth-liberator-beta12/LICENSE), [notice](source/nullmoth-liberator-beta12/NOTICE.md), [upstream commit](source/nullmoth-liberator-beta12/COMMIT) |
| Lumenwing | [Vendored experimental source](source/lumenwing/), [local adapter experiments](ports/lumenwing-dynarmic/) | [Lumenwing Attribution License](source/lumenwing/LICENSE), [upstream snapshot](docs/upstream-snapshot.json) |
| Browser worker | [Local browser worker](source/browser-worker/) | Project MIT license |
| Optional workspace MCP and tunnel client | [Local Workspace MCP](third_party/local-workspace-mcp-upstream/), [OpenAI tunnel client](third_party/openai-tunnel-client/) | [MCP license](third_party/local-workspace-mcp-upstream/LICENSE), [tunnel client license](third_party/openai-tunnel-client/LICENSE), [tunnel client notice](third_party/openai-tunnel-client/NOTICE) |

The NullMoth tree is the exact ARM toolkit family used by this project,
including the editable Python, C, and C++ sources and packaged LLVM tools.
The separate Liberator system installer is not part of this installer build.
The Beta 12 translator reference snapshot is included for source review; it is
not selected as the active NullMoth provider. The optional Browser Worker and
Lumenwing adapter experiments are likewise not production runtime backends.

See the [build guide](docs/BUILDING-INSTALLER.md) for a clean checkout build
and [licensing and distribution](docs/LICENSING.md) for the applicable terms
and downloaded dependencies.
