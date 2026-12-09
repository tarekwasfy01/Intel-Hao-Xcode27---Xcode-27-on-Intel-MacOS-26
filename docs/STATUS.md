# Project status

Last updated: 2026-12-09. This is the short acceptance summary. The full
architecture, implementation details, and diagnostic evidence live in
[TECHNICAL-GUIDE.md](TECHNICAL-GUIDE.md).

For project history see [EXPERIMENT-LOG.md](EXPERIMENT-LOG.md), for external
runtime research see [UPSTREAM-RESEARCH.md](UPSTREAM-RESEARCH.md), and for
repeatable triage see [DIAGNOSTICS.md](DIAGNOSTICS.md).

## Verified on the maintainer's machine

| Area | Evidence | Status |
| --- | --- | --- |
| Host | Intel x86_64, macOS 26.7.4 build 25G424 | Exact target for the current alpha payload |
| Native dyld cache | Release skeletons use x86_64h UUID 196F330150DA380B8364BE52D4538D1B; other cache UUIDs now trigger local skeleton generation | Ivy Bridge / plain x86_64 host path awaits reporter validation |
| Xcode | Xcode 27.2 build 25400.63.5 | Matching pristine XIP was obtained from Apple |
| Hao embedding | 305 unique ARM image/skeleton pairs, 306 scanned program paths | Prepared for the pinned Xcode/cache identity |
| GUI launch | Project chooser and project UI appeared through the Hao launcher | Demonstrated on one machine; not a general compatibility claim |
| System Components | Xcode's own component installation completed through its UI in a prior run | Demonstrated once; regression testing remains open |
| MCP full-access profile | Preview app and Intel sidecar build with filesystem root `/`, profile switching, file mutation, and shell tools | Built locally; live MCP/tunnel operation and macOS privacy access are not yet accepted |
| Settings | Settings opened in at least one earlier run; later Settings launches crashed | Intermittent, unresolved |
| iOS project build | Repository SwiftUI stress app built with Xcode 27.2 via Hao for generic iOS device and iOS Simulator SDK; ARM64 app binaries and `Assets.car` verified | Build pipeline works in this isolated test; simulator runtime boot and real-project acceptance remain separate |
| NullMoth translation | GUI scan covers ARM-only dylibs in Xcode `Contents` and Developer private frameworks. Hao release/embed scripts include universal executables under `Contents/Applications`; 15 targets across six apps were staged. `simctl` and CoreSimulatorService executable translations remain separate. | Cache v5 signs providers, validates callable export tries, and records translated Swift calling-convention counts. The small C provider returns 73. A CoreSVG provider loaded in an ARM64 Hao guest and `CGSVGAtomFromCString("svg")` returned 61 (exit 0). The v4 Swift-heavy IconComposerFoundation provider crashed `ictool`; v5 now rejects it and the same `ictool --help` command succeeds via JIT. Full Icon Composer functionality and other developer tools remain unverified. Simulator installation remains unresolved |
| Simulator | iOS 26.5 remained at Preparing/Installing; iOS 27.2 showed unavailable | Not working; excluded from alpha |
| Distribution | Alpha17 preview2 app and PKG were signed with Developer ID, accepted by Apple's notary service, stapled, and accepted by Gatekeeper on 2026-12-09 | Notarized artifacts are ready for the second-Mac test; no public GitHub release has been made |
| Clean install / USB | Not completed | Pending |

## Current alpha scope

The current local source candidate has passed isolated command-line iOS Debug
builds for both the generic iOS device SDK and the iOS Simulator SDK on the
exact host/build pair above. This validates SwiftUI macro expansion,
Objective-C++, asset-catalog compilation, linking, and app validation for the
repository fixture. A local `0.2.0-alpha17-preview2` installer app and PKG
were built with the updated installer source, launcher, and embedded Python.
The distributable app and package are Developer ID-signed and notarized. The
installer intentionally fetches the Hao archive separately; embedding it
exposes unsigned skeleton Mach-O templates to Apple's scanner and causes
notarization rejection. The app and PKG pass staple validation and Gatekeeper
assessment. The builds do not establish that every third-party project
builds, that an archive can be signed, or that an iOS Simulator runtime can
be installed or booted. Settings stability and other developer tools remain
separate acceptance items.

Notarized artifacts:

- `dist/Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview2-DeveloperID-notarized.app.zip`
  SHA-256: `49f3c7aa01b23dfdd6cc4b09c0c130f36f79163b7517bf1c2dff719933eaafbc`
- `dist/Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview2-DeveloperID-notarized.pkg`
  SHA-256: `d84237020a9312d45dba293f7909f91c9003c0ae18459c6520a67bc1dd5b63e7`

The NullMoth v5 runtime change is built with the macOS 26 release flags and
validated only in an isolated temporary Xcode-like bundle. The installed
`/Applications/Xcode-27.2.0.app` still has the earlier runtime. The published
alpha manifest still identifies the earlier Hao archive. A separate local
v5 preview bundles the rebuilt runtime and the editable NullMoth sources.

The signed and notarized preview is ready for installation testing on the
second Intel Mac. A public release remains pending that test and review of the
working-tree changes. See the signing section in the technical guide for the
repeatable signing and notarization workflow.

## Next acceptance steps

1. Install and launch the current preview package on the second Intel Mac over
   USB; confirm the GUI installer opens without an AppleScript error.
2. Verify the in-app Terminal action, resumable checkpoints, and launcher
   creation on the exact supported host. Do not treat package extraction as a
   successful installation test.
3. Test Xcode launch and Settings independently; record each result with the
   exact build, process parent, runtime UUID, and timestamp.
4. After the second-Mac test, review the exact source diff before preparing a
   public GitHub release.
5. Keep simulator support explicitly out of the alpha until the Xcode 27
   downloader, Intel host services, runtime registration, and boot all pass.

Never upload Apple software, private credentials, raw crash reports, or
unredacted logs. Do not publish the USB handoff before the second-Mac test is
reviewed.
