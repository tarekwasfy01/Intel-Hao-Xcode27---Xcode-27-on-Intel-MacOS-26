# Project status

Last updated: 2026-12-06. This is the short acceptance summary. The full
architecture, implementation details, and diagnostic evidence live in
[TECHNICAL-GUIDE.md](TECHNICAL-GUIDE.md).

For project history see [EXPERIMENT-LOG.md](EXPERIMENT-LOG.md), for external
runtime research see [UPSTREAM-RESEARCH.md](UPSTREAM-RESEARCH.md), and for
repeatable triage see [DIAGNOSTICS.md](DIAGNOSTICS.md).

## Verified on the maintainer's machine

| Area | Evidence | Status |
| --- | --- | --- |
| Host | Intel x86_64, macOS 26.7.4 build 25G424 | Exact target for the current alpha payload |
| Xcode | Xcode 27.2 build 25400.63.5 | Matching pristine XIP was obtained from Apple |
| Hao embedding | 305 unique ARM image/skeleton pairs, 306 scanned program paths | Prepared for the pinned Xcode/cache identity |
| GUI launch | Project chooser and project UI appeared through the Hao launcher | Demonstrated on one machine; not a general compatibility claim |
| System Components | Xcode's own component installation completed through its UI in a prior run | Demonstrated once; regression testing remains open |
| MCP full-access profile | Preview app and Intel sidecar build with filesystem root `/`, profile switching, file mutation, and shell tools | Built locally; live MCP/tunnel operation and macOS privacy access are not yet accepted |
| Settings | Settings opened in at least one earlier run; later Settings launches crashed | Intermittent, unresolved |
| Project build | Smoke build reached asset/interface tools, then failed at actool/ibtoold | Not accepted |
| NullMoth translation | GUI scan covers ARM-only dylibs in Xcode `Contents` and Developer private frameworks. Hao release/embed scripts include universal executables under `Contents/Applications`; 15 targets across six apps were staged. `simctl` and CoreSimulatorService executable translations remain separate. | Cache v5 signs providers, validates callable export tries, and records translated Swift calling-convention counts. The small C provider returns 73. A CoreSVG provider loaded in an ARM64 Hao guest and `CGSVGAtomFromCString("svg")` returned 61 (exit 0). The v4 Swift-heavy IconComposerFoundation provider crashed `ictool`; v5 now rejects it and the same `ictool --help` command succeeds via JIT. Full Icon Composer functionality and other developer tools remain unverified. Simulator installation remains unresolved |
| Simulator | iOS 26.5 remained at Preparing/Installing; iOS 27.2 showed unavailable | Not working; excluded from alpha |
| Distribution | No valid signing identity found in the current keychain | No signed or notarized package yet |
| Clean install / USB | Not completed | Pending |

## Current alpha scope

The alpha is limited to installing the GUI launcher and reaching the Xcode
project UI on the exact host/build pair above. It does not claim that Settings
is stable, that projects build, or that simulators, Icon Composer, Instruments,
DeviceHub, previews, XPC tools, or every plugin work.

The NullMoth v5 runtime change is built with the macOS 26 release flags and
validated only in an isolated temporary Xcode-like bundle. The installed
`/Applications/Xcode-27.2.0.app` still has the earlier runtime. The published
alpha manifest still identifies the earlier Hao archive. A separate local
v5 preview bundles the rebuilt runtime and the editable NullMoth sources.

The local installer package is an unsigned development package. A local
preview can be built with an explicit unsigned opt-in, but it is not suitable
for public distribution. A direct-download release requires a Developer ID
Application signature for the app, a Developer ID Installer signature for the
PKG, and Apple notarization. See the signing section in the technical guide.

## Next acceptance steps

1. Install and launch the current preview package on the second Intel Mac over
   USB; confirm the GUI installer opens without an AppleScript error.
2. Verify the in-app Terminal action, resumable checkpoints, and launcher
   creation on the exact supported host. Do not treat package extraction as a
   successful installation test.
3. Test Xcode launch and Settings independently; record each result with the
   exact build, process parent, runtime UUID, and timestamp.
4. Obtain the correct signing identities and notary credentials before
   producing any public release asset.
5. Keep simulator support explicitly out of the alpha until the Xcode 27
   downloader, Intel host services, runtime registration, and boot all pass.

Never upload Apple software, private credentials, raw crash reports, or
unredacted logs. Do not publish the USB handoff before the second-Mac test is
reviewed.
