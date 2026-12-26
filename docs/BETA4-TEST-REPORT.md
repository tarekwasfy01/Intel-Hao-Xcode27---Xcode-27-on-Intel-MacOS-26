# Beta 4 local test report

## Current acceptance summary — 2026-12-26

The original local-candidate notes below describe an earlier diagnostic build
and are retained as historical evidence. Subsequent testing used the exact
published Beta 4 runtime archive (`b5185c3950fcf1a39ad345abe82c8edc1a4ab84fb7a3881e33db31176b6f0cb4`)
and completed unsigned Release builds of BigTIFFViewer (macOS), PyManager
(iOS device SDK), and ChemSplash (iOS device SDK). The route used Xcode 27.2
SDK/compiler, Xcode 26.5 asset tools, and a local CoreDevice client overlay.
The runtime package contents were compared with the runtime used for these
builds. Installer 0.2.0 Beta 4.7 is now published as GitHub Latest; the
maintainer reports its installation completed on this host.

Xcode 27 Simulator service operation remains unavailable. These passes do not
validate app signing, export/upload, every app, other host cache UUIDs, or a
plain x86_64-only/pre-AVX2 cache. The published runtime's ABI-table status
remains `unverified-cache-mismatch`, and the newer repository source snapshot
has not been rebuilt into that runtime. See
[the focused runtime evidence](BETA4-BUILD-TESTED-RUNTIME.md) and
[the compatibility matrix](COMPATIBILITY-MATRIX.md).

Date: 2026-12-25 (local host)

## Environment and inputs

- Host: Intel x86_64, macOS 26.6 (Darwin 25.6).
- Active developer directory: `/Applications/Xcode.app/Contents/Developer`,
  Xcode 26.5. This is not Xcode 27 and was used only for local Swift/build
  tooling.
- Checkout: `main`, HEAD `f9ccfb335cafcff40bf4ea239dd598b3a736bad5`, with
  existing local user changes preserved.
- Runtime archive embedded in candidate app: existing Beta 3 archive, SHA-256
  `4446f0b050d1727baca88db94226e257bf19e9631364724318838b9752b04463`.
- Public Hao `main` matched vendored commit
  `d25585f7d4ad1215953fc0ee2fe9876c339e5944`. No newer source change was
  merged. NullMoth Liberator Beta 12 source remains a separate licensed
  snapshot; it is not the active provider.

## Tests run

| Test | Result |
|---|---|
| `python3 -m unittest discover -s scripts/tests -p 'test_*.py'` | PASS, 19 tests |
| Swift ordering/pagination regression executable | PASS |
| Full SwiftUI installer source compile with Swift 5 and a temporary module cache | PASS |
| `bash -n` across installer scripts | PASS |
| Hao entitlement-filter fixture | PASS |
| Hao disposable-stub signature cleanup fixture | PASS |
| Support-report synthetic privacy fixtures | PASS |
| Optional simulator profile repair fixtures | PASS |
| Installer app 0.2.0-beta4 build | PASS |
| Local app `codesign --verify --strict` | PASS; signature is ad hoc, not Developer ID |
| Beta4 local unsigned package build | PASS; package was built from the final Beta 4 app. It has no signature and was not installed. |
| App GUI launch / Xcode 27 launch / macOS or iOS device build | NOT RUN; no isolated Xcode 27 source copy and the active Xcode is 26.5. |
| Simulator boot | NOT RUN |
| Runtime full `make check` | NOT RUN; upstream test harness documents Apple Silicon + Rosetta and required inputs. |

An initial attempt to apply generic `unittest discover` to upstream
`source/hao-runtime/tests/tools` was not a valid test invocation: several
upstream files are standalone CLI scripts or require custom parameters. Its
output is not counted as a valid Hao test run. The two directly relevant
embedder fixtures were then run individually and passed.

## Built artifact

- App: `dist/Intel-Hao-Xcode27 Installer 0.2.0-beta4 Local.app`
- Bundle version: `0.2.0-beta4`
- Size: 239 MiB
- Signature: ad hoc (`TeamIdentifier=not set`)
- App ZIP: `dist/Intel-Hao-Xcode27-Installer-0.2.0-beta4-Local.app.zip`
  (83 MiB); `unzip -t` and its SHA-256 sidecar both pass. It contains the
  ad-hoc-signed local app, not a distribution-signed release.
- PKG: `dist/Intel-Hao-Xcode27-Installer-0.2.0-beta4-Local-Unsigned.pkg`
  (82 MiB); PackageKit payload listing and SHA-256 sidecar pass. `pkgutil`
  reports no signature. No install test was run.
- Source ZIP: `dist/Intel-Hao-Xcode27-Source-0.2.0-beta4-Local.zip`
  (128 MiB); archive and SHA-256 checks pass. It contains the modified source,
  tests, documentation and vendored licensed upstreams, while excluding Git
  metadata, build caches, distribution outputs and the `discover/graft` system
  path. No Apple XIP or system cache is included.
- It includes the existing Beta 3 runtime archive and must not be described as
  a newly built or newly validated runtime.
- No Developer ID signature, notarization, or package installation was
  performed. GitHub was not changed.

## Remaining release blockers

1. Sign and notarize the local app/PKG with available Developer ID identities
   on a host that has those credentials.
2. Use a separate pristine Xcode 27.2 copy and record its actual `xcodebuild`
   path, SDKs, helper starts, and small macOS/iOS device build results.
3. Obtain host validation on 25G429 and 25D125/AMD, plus the plain x86_64-only
   MacPro6,1 workflow. Do not call these hosts supported without evidence.
4. Test the live update API flow and issue responses; the local version
   ordering fixtures do not prove an authenticated network update end to end.

## Follow-up runtime and CoreSimulator check (2026-12-25)

This follow-up supersedes the earlier “not run” statement for the isolated
Xcode 27.2 candidate. The source-built x86_64 Hao runtime was rebuilt with
release flags. It loaded Xcode 27.2, resolved the previously missing
`_objc_debug_tag60_permutations` symbol from the ARM64e guest cache, and
`xcodebuild -find simctl` returned the Xcode 27.2 `simctl` path. A subsequent
CoreSimulatorService request still failed with an invalid/refused XPC
connection. The host CoreSimulator/CoreDevice versions (1051.54/518.31) are
below Xcode 27.2's expected versions (1174.21/651.32). No simulator runtime
installation or boot succeeded.

The runtime unit suite passed and the release-flags runtime compiled. The
current x86_64h host cache UUID is `196F330150DA380B8364BE52D4538D1B`, while
16 cache-derived ABI tables in the current source are bound to other cache
UUIDs. The strict ABI cache gate fails; no matching table generator was
located in the vendored source. Thus these unit/compile successes do not make
the runtime release-eligible and do not establish end-to-end project build
success for this candidate.

A local diagnostic archive was built with 305 compatible Xcode skeleton
pairs: `.work/Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5-beta4-diagnostic.tar.gz`
(SHA-256 `d1b314909004f37edc90258de898e640d2485478a518a165c44009dc289044e3`).
Its sidecar manifest is marked `release_eligible=false`,
`compatible_with_host_cache=false`, and `unverified-cache-mismatch`. It is not
part of the installer, is not published, and must not be used by runtime
updates. No GitHub release or other remote repository change was made.

Repository checks after the report update: the Python installer regression
suite passed (20 tests); Python syntax compilation passed for the diagnostic
packager and Xcode tool validators. `git diff --check` passes for the changed
status and diagnostic documentation.
A repository-wide whitespace check still flags whitespace inside the large
upstream Hao patch file; those patch lines are retained as patch content and
were not normalized in this follow-up.

## Local asset-route follow-up — 2026-12-26

A direct-entry fallback was added to the embedded Hao runtime. Xcode 27 tools
can start the matching actool, ibtool or ibtoold from a separate Xcode 26
installation with its own framework context and sanitized environment. The
child-spawn routing remains in place for calls made after tool startup.

The regenerated Hao integration patch applies cleanly to the pinned upstream
commit. The rebuilt runtime passed its child-routing checks and included 642
verified Xcode skeleton pairs. With freshly rebound test stubs, actool version
and asset-tag queries and ibtool version returned successfully. The bounded
generic iOS asset compile completed and wrote Assets.car when run outside the
Codex sandbox.

A minimal macOS project build exceeded its 90-second limit during Xcode
initialization. Its log reports the host CoreSimulator framework at 1051.54
while Xcode 27.2 expects 1174.21. The service also returned invalid XPC
connections. This is still a blocker for full project builds and simulator
discovery. No iOS 27 simulator or full app build has been verified.

A local package was rebuilt as
dist/Intel-Hao-Xcode27-Installer-0.2.0-beta4-assets2-Local-Unsigned.pkg.
It contains the new runtime archive, whose hash matches the staged diagnostic
archive. The package signature check reports no signature. Its runtime manifest
sets release_eligible=false and compatible_with_host_cache=false because the
host ABI catalog gate is still unverified. It is for local diagnostics only,
not a public release candidate.

The staged Hao CLI also compiled a C object, a Swift/Foundation executable, a
minimal macOS SwiftUI executable, and an iOS 27 SwiftUI library. The C probe
passed immediately. The Swift probes passed with a 90-second per-probe bound.
These are direct compiler checks; they do not replace a full xcodebuild app
archive or a simulator test.


## Local asset-route follow-up — 2026-12-26, assets4 candidate

The isolated Xcode 27.2 candidate completed the minimal macOS `MinimalIBProbe`
project build using the newly rebuilt Hao runtime and the native Xcode 26.5
asset-tool fallback. `xcodebuild` returned exit 0 and `** BUILD SUCCEEDED **`.
The log shows Xcode 27.2's SDK and compiler, native Xcode 26 `actool` and
`ibtool` routes, successful `Assets.car` generation, storyboard compilation,
and the final link. This is the first end-to-end project build result for the
assets4 route; it supersedes the earlier bounded macOS fixture timeout for
this exact fixture and candidate. It does not prove arbitrary project
compatibility.

The same fixture was run as a generic iOS device build against the Xcode 27.2
iPhoneOS SDK with code signing disabled. It exceeded the 90-second limit
(exit 124) without reaching target build phases. The log stops during Xcode
initialization and reports the CoreSimulator/CoreDevice host-version mismatch.
Simulator, iOS 27 runtime installation, App Store Connect validation/upload,
and builds of the user's production projects remain unverified. The current
CoreSimulator host-version mismatch is unchanged.

The assets4 runtime candidate is in `.work/Intel-Hao-Xcode27-Hao-beta4-assets4-Diagnostic.tar.gz`. Its manifest is explicitly
`release_eligible=false`, `compatible_with_host_cache=false`, and
`unverified-cache-mismatch`; it is not eligible for public release. The
local candidate uses a 642-pair skeleton set, but the ABI table provenance
check still fails for this host cache.

The installer app and local PKG were rebuilt with this exact candidate. The
app passes strict local code-signature verification (ad-hoc identity). The
PKG is `dist/Intel-Hao-Xcode27-Installer-0.2.0-beta4-assets4-Local-Unsigned.pkg`; its SHA-256 sidecar verifies and PackageKit lists the app payload.
`pkgutil --check-signature` reports no signature, as intended for this
diagnostic-only package. The package was not installed and nothing was
published.
