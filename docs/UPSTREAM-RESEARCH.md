# Upstream integration and revision checks

The [snapshot](upstream-snapshot.json) records public HEAD revisions checked
on 2026-12-26. Run `python3 scripts/audit-upstream-heads.py` from the repository
root to detect drift. A changed HEAD requires review before importing it.
The previous research notes are preserved in
[history](history/UPSTREAM-RESEARCH-20261225.md).

## Active components

| Component | Role | Update policy |
| --- | --- | --- |
| Hao | Mach-O loader, JIT, native bridges and embedded stubs | Preserve local changes on top of the pinned upstream commit. Regenerate and check the patch. |
| NullMoth | Optional offline translation provider and child-tool cache | Preserve the complete local provider and its dependency closure. Liberator Beta 12 is a reference snapshot with missing helper modules. |
| Lumenwing | Source snapshot and optional experimental CPU leaf adapters | Native leaf adapters require explicit build options and separate smoke tests. No Linux service implementation replaces macOS services. |
| Workspace MCP | Local Go server with macOS profiles | Preserve the Darwin port. Do not import upstream configuration or Windows executables. |

Hao, Liberator and Lumenwing matched their recorded upstream revisions.
The MCP upstream source comparison found local changes in `mcp.go` and
`turbo_test.go`, plus two upstream-only files, `config.json` and
`embedded/tunnel-client.exe`. These are intentionally excluded.

## Research only

Rebar and Maclator offer implementation ideas for translation and guest cache
layouts. x86sim and Simbox target different simulator environments. Their
current HEADs were checked and recorded, but they are not drop-in macOS
CoreSimulator replacements. No Apple XPC service or iOS simulator support is
implied by their presence in research notes. See
[X86SIM-SIMBOX-PORT-ASSESSMENT](X86SIM-SIMBOX-PORT-ASSESSMENT.md).

## Regenerate Hao integration

Use the vendored source as the canonical working tree. Given a clean local
clone of lythka/hao-runtime, run

```sh
python3 scripts/regenerate-hao-patch.py /path/to/hao-runtime d25585f7d4ad1215953fc0ee2fe9876c339e5944
git -C /path/to/hao-runtime apply --check "$PWD/patches/hao-runtime/xcode27-tahoe.patch"
```

The generator uses tracked and non-ignored source paths, including new local
files. It creates a temporary checkout and does not change the upstream
checkout. Review the patch and license changes before rebuilding a runtime.
The patch applies to source; it does not certify the resulting binary.

## Release boundaries

The selected release manifest identifies the binary payload. Rebuilding
source, generating a patch, publishing a runtime and building/notarizing an
installer are separate operations. Record hashes, host cache UUID, actual
build results and untested paths for each candidate. Do not mark an untested
candidate as the working release.
