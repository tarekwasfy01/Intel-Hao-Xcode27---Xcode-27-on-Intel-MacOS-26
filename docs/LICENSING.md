# Licensing and distribution

## This repository

Original installer, launcher and documentation code is MIT-licensed. The
complete Hao source with the Tahoe changes applied is vendored under
`source/hao-runtime/` at the commit in `patches/hao-runtime/BASE_COMMIT`.
Hao is MIT-licensed; its upstream `LICENSE`, `NOTICE.md`, and attribution are
preserved beside the source. The original Tahoe integration diff is retained
at `patches/hao-runtime/xcode27-tahoe.patch` for provenance. The vendored
snapshot is not Apple software and does not include Apple SDKs or binaries.

## Local Workspace MCP

The upstream Go source snapshot under
`third_party/local-workspace-mcp-upstream/` is MIT-licensed. Its `LICENSE`,
third-party notices, and retrieval commit metadata are retained. The app
builds the Darwin MCP sidecar from that source plus a small local macOS entry
point and read-only dispatcher restriction. Windows executable and tunnel
payloads are not included. See
[`MCP-PORT.md`](MCP-PORT.md) for the local port boundary.

## OpenAI tunnel-client

The upstream OpenAI tunnel-client source snapshot under
`third_party/openai-tunnel-client/` is licensed under Apache-2.0. Its `LICENSE`,
`NOTICE`, documentation, and retrieval commit metadata are retained. The app
build compiles `cmd/client` for Darwin x86_64 and includes it as a helper; no
OpenAI account credentials are bundled. Users create/select a tunnel and
restricted Runtime API key in their OpenAI Platform account. The installer
stores the runtime key in macOS Keychain and does not use admin tunnel CRUD
APIs. See [`MCP-SETUP.md`](MCP-SETUP.md) for permissions and configuration.

## Apple software

This repository does not contain Xcode, macOS installers, internal Xcode
packages, SDKs, simulator runtimes, dyld shared caches, or Apple frameworks.
Users obtain Xcode through Apple's authenticated developer download flow.
Installer automation must not publish these Apple files or repack them into
GitHub releases.

## Other tools

`xcodes` and `ipsw` are independent open-source tools. A release package may
include their unmodified, pinned prebuilt binaries to avoid Homebrew and
per-machine tool downloads. Preserve upstream licenses and record source
versions and SHA-256 hashes in the release materials. `xcodes` uses Apple's
authenticated Xcode download flow; `ipsw` performs ranged extraction from
Apple's restore image. Neither Apple software nor Apple cache files may be
bundled or redistributed by this project. Keep the upstream [xcodes MIT
license](https://github.com/XcodesOrg/xcodes/blob/main/LICENSE) and the
`ipsw` MIT license available to users.

## NullMoth translator

This preview includes NullMoth ARM 2.7.0 source and its x86_64 LLVM tools under
`source/nullmoth`, copied into the installer app. The upstream project
describes ARM app translation as experimental; this integration is separately
experimental and limited to the Simulator host-tool experiment. NullMoth is
under PolyForm Noncommercial License 1.0.0; the bundled `LICENSE`, `NOTICE`,
and LLVM license files are authoritative. Redistribution or use is limited by
those license terms; this preview must not be used for a commercial purpose
without separate permission. The optional translator uses Python and native
Apple tools from Xcode or Command Line Tools. Installer builds can bundle
portable Python. Hao AOT has a separate cache format.

The upstream Liberator Beta 12 translator source snapshot is also retained at
`source/nullmoth-liberator-beta12` and copied into the installer app for
source review. It includes the upstream PolyForm license and notices. This
snapshot is not the selected runtime provider; see
`source/nullmoth/UPSTREAM.md` for the interface and compatibility reason.

## Lumenwing

The upstream Lumenwing source is vendored at `source/lumenwing/` under its
Lumenwing Attribution License. The license requires visible credit naming
`preinfection` and Lumenwing in the repository README and published products;
the root README includes that attribution. Preserve the upstream license and
the notices for third-party components within the snapshot. Lumenwing was
designed for Windows with WSL 2 and is included here for research and isolated
adapter experiments only. It is not part of the production Xcode launcher or
the selected Hao/NullMoth build path.

The local browser-worker source under `source/browser-worker/` and the small
Dynarmic adapter experiment under `ports/lumenwing-dynarmic/` are project code
under the root MIT license. They do not turn Lumenwing, Unicorn, or Dynarmic
into a verified Xcode runtime backend.

## Rebar and Maclator research

Rebar and Maclator were inspected as comparison projects, but their code and
binaries are not included in the installer or vendored source bundle. No
source was copied into Hao. Rebar's local source copy had an MIT license;
verify the current upstream license and notices before any future code reuse.
Check Maclator's current repository license before copying code or artifacts.
Research notes and the limits of the comparison are in
[`UPSTREAM-RESEARCH.md`](UPSTREAM-RESEARCH.md).

## x86Sim and Simbox assessment

Neither project is included in this repository or installer. x86Sim is a
Linux/Darling simulator stack under GPL-3.0-or-later; its source and license
are separate from this MIT project. Simbox is an MIT-licensed test
orchestrator with a Linux x86Sim backend and a macOS x86_64 CLI release. Its
macOS backend still relies on native Apple tooling and is not a replacement
CoreSimulator service. The portability review records the release artifacts,
digests and integration limits in
[`X86SIM-SIMBOX-PORT-ASSESSMENT.md`](X86SIM-SIMBOX-PORT-ASSESSMENT.md).

## Contributions and logs

Do not commit Xcode archives, `.app` bundles, package payloads, caches,
developer credentials, provisioning profiles, private keys, crash reports, or
unredacted support logs. Before opening an issue or pull request, remove
usernames, personal paths, Apple IDs, device identifiers, project names and
tokens.

