# Project status

## Current published status — 2026-12-26

Installer **0.2.0 Beta 4.8** is the current GitHub Latest release. It corrects
Xcode 26 fallback selection: xcodes had chosen the ARM-only entry before the
Universal XIP for the same release. The installer now selects the x86_64
variant; the Universal Xcode 26.5 archive was downloaded and its four required
tools passed local architecture checks. Beta 4.8 is Developer ID signed and
Apple notarized. The matching published Beta 4 build-tested Hao runtime has
recorded unsigned Release build passes for **BigTIFFViewer (macOS), PyManager
(iOS device SDK), and ChemSplash (iOS device SDK)** with Xcode 27.2, the local
Xcode 26.5 asset-tool fallback, and a CoreDevice client overlay. See
[the runtime evidence](BETA4-BUILD-TESTED-RUNTIME.md).

The Beta 4.8 package has not yet been tested on the second Mac. Its notarization
does not validate the Hao runtime ABI tables; the published runtime manifest
still marks host-cache compatibility as unverified. See
[Beta 4.8 release notes](BETA4.8-RELEASE-NOTES.md).

## Next installer candidate — Beta 4.9

The local Beta 4.9 candidate adds the missing Xcode 26.5 CoreSimulator
device-type profiles to the installer flow when its native asset fallback is
available. Its local app and unsigned PKG build successfully, and the required
profile-install helper is bundled. The current PyManager iOS build still
fails during Xcode 26 `actool` asset thinning before profiles are applied; a
post-install build is the required confirmation. The app and PKG are Developer ID signed and Apple notarized. The candidate
has not been published. See
[Beta 4.9 release-candidate notes](BETA4.9-RELEASE-CANDIDATE.md).

Earlier Beta 3-runtime results include GeoDataConverter (macOS),
BigTIFFViewer (macOS/iOS device), ChemSplash (macOS/iOS device), NTFSWriter,
MapsDownloader, OceanMapDownloader, StarMapDownloader, VRAMDisk, and Ballistics.
Those historical passes are not evidence for the Beta 4 runtime. The current
Xcode 27 Simulator service remains unavailable; signing/upload of these app
builds, other host cache UUIDs, and plain x86_64-only/pre-AVX2 hosts remain
unverified. The repository's latest Hao source is newer than the tested Beta 4
binary and must be rebuilt and independently validated before replacing it.

The dated candidate notes below are retained as history and are superseded
where they conflict with this current-status section.

## Source refresh — 2026-12-26

Public upstream HEADs were checked and recorded in [the snapshot](upstream-snapshot.json). The Hao integration patch was regenerated and apply-checked. Source changes include embedding progress, MCP error logging and private staging for self-contained tools. The latest local installation failed at self-contained actool because the Xcode output directory was owned by the login user while embedding ran as root. The staging change is source-only and has not been validated in a complete privileged install. No new release or runtime binary is implied. Historical results follow.

## Local Beta 4 candidate — 2026-12-25

The local 0.2.0-beta4 installer app builds and passes its ad-hoc signature
verification. It retains the published Beta 3 runtime archive and does not
constitute a new Hao runtime. Runtime/update ordering, GitHub API pagination,
support-report redaction fixtures, and optional simulator-profile flow have
new local regressions. The PKG, source archive, Developer ID signature,
notarization, Xcode 27 launch, and device builds were not completed on this
host. See [Beta 4 test report](BETA4-TEST-REPORT.md),
[compatibility matrix](COMPATIBILITY-MATRIX.md),
[release notes](BETA4-RELEASE-NOTES.md), and
[issue triage](GITHUB-ISSUE-TRIAGE.md). Nothing in this local candidate has
been uploaded to GitHub.

## Installer Beta 3.5 — profile verification and resume

Profile verification now uses the same host-specific policy as apply. Native
1174.21 profiles no longer fail a legacy-field check. The installer records
the verified embed before profile and launcher deployment so a later failure
can be resumed. Policy regression tests pass with isolated profile fixtures.
The user confirmed successful installation on a second Mac. Build and Simulator coverage remain separate checks.

## Installer Beta 3.4 — missing skeleton recovery

The installer now prepares missing linker skeletons for the exact local Xcode
images before modifying the bundle. It also deduplicates the embedding list
and separates hard-linked candidates before in-place writes. An isolated
missing-skeleton generation test passed with the Accessibility Inspector.
The reported hash was abbreviated, so its original file and exact failure
sequence could not be established. A complete target-Mac install remains to
be verified.

## Installer Beta 3.3 — universal image embedding

A universal Accessibility Inspector image could be skipped by Hao when a
caller omitted `--translate`. The unchanged Apple Intel slice then failed
the DisableLV check. The image-set and skeleton builders now allow universal
translation consistently and retain library validation. The image-set wrapper
also rejects a successful process that only reports a skip. Isolated copies
of the Xcode 27.2 Accessibility Inspector were embedded and their Intel
entitlements checked in both caller modes. A full Xcode installation on the
target Mac remains unverified.

## Installer Beta 3.2 — embedder dependency fix

Beta 3.1 omitted `hao_macho.py` from the installer’s standalone
HaoEmbedTools directory. Beta 3.2 bundles the module and checks all local
embedder imports before modifying Xcode. A missing-module negative test and
a complete-directory import test passed. The runtime payload remains Beta 3.

## Installer Beta 3.1 — CoreSimulator profile policy

Fixes an installation failure after license review when the host reports
CoreSimulator 1174.21. The legacy 1051.54 profile migration now runs only on
that host version. Native 1174.21 profiles are left unchanged. This change
does not validate Simulator boot or change the Beta 3 runtime payload.
Regression tests cover both version branches and unsupported versions.

## Beta 3 runtime and repeat builds — 2026-12-15

The published [Beta 3 runtime](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/hao-v0.2.0-beta3-runtime) reuses the tested libhao SHA-256 `1f5bd79e39cfbd23679d8ae9641f9463ecb0d6c28e9c0f49d3b74e65774fb9b0`.
With this runtime, unsigned Debug builds of GeoDataConverter (macOS) and ChemSplash (iOS device) succeeded on 26.7.4 / 25G424 using Xcode 27.2. Logs were captured in the local build matrix.

The binary is legacy-unverified for ABI tables and is restricted to the recorded host cache UUID `196F330150DA380B8364BE52D4538D1B`. The current source differs from the published binary. A separately built runtime must pass its own acceptance tests. Plain x86_64-only cache hosts and Simulator remain unverified. Earlier matrix entries below describe different source-built runtimes and service states.


Last updated: 2026-12-15. This page summarizes verified results for the current Intel/Tahoe setup. The detailed design and evidence are in [TECHNICAL-GUIDE.md](TECHNICAL-GUIDE.md), [DIAGNOSTICS.md](DIAGNOSTICS.md), and [EXPERIMENT-LOG.md](EXPERIMENT-LOG.md).

## Real-project build matrix (2026-12-15)

With the staged Xcode 27.2 and rebuilt Hao on macOS 26.7.4 Intel, unsigned
Debug builds succeeded for GeoDataConverter (macOS), BigTIFFViewer (macOS
and iOS device), ChemSplash (macOS and iOS device), NTFSWriter,
MapsDownloader, OceanMapDownloader, StarMapDownloader, VRAMDisk and
Ballistics. The Ballistics test used a staging project with its shared
scheme. GDAL paths were supplied for GeoDataConverter and BigTIFFViewer.
These builds used the Swift plugin sandbox opt-in for trusted projects.

PyManager iOS reached storyboard compilation but timed out on two attempts.
A native Xcode 26.5 ibtool probe compiled the same storyboard; both minimal
and diagnostic Xcode 27/Hao ibtool probes timed out. A sample showed a
native synchronous XPC reply wait. The service responsible and a reliable
Hao-only fix remain unverified. CoreSimulator 1051.54 versus Xcode's
1174.21 expectation and unresolved CoreDevice imports remain visible.
No simulator, signing, archive, or upload acceptance was established.

An earlier ibtoold sample showed a possible lock inversion between native
dyld initialization and Hao's loader lock. The native dlsym path now checks
published guest handles without taking the loader lock for native handles.
The rebuilt runtime passed the loader identity and image stress tests.
The successful builds above used runtime SHA-256
`1f5bd79e39cfbd23679d8ae9641f9463ecb0d6c28e9c0f49d3b74e65774fb9b0`.
The tests ran with the host's available cache. They do not establish
compatibility with an x86_64-only cache or release readiness.

Local logs: `.work/lock-fix-build-matrix`,
`.work/lock-fix-retry-matrix`, and `.work/pymanager-resume-matrix`.

## Direct compiler and current app-build follow-up (2026-12-14)

- Replayed the archived successful `MinimalIBProbe` build in an unprivileged,
  unsandboxed host context. The first run stopped at Xcode build-operation
  setup after five minutes; a direct-target retry without `HAO_GUEST_ROOT`
  exposed an unresolved `_objc_debug_tag60_permutations` import. Supplying the
  matching Tahoe guest cache removed that import diagnostic, but the normal
  scheme build still timed out before compilation. A temporary guest overlay
  did not remove the unresolved CoreDevice 651.32 exports from
  `DVTCoreDeviceCore`; Xcode also rejects the host CoreSimulator 1051.54.0 as
  older than 1174.21.0. No current project build passed in this replay.
- Fixed the smoke harness's Ctrl-C behavior: sequential probes no longer run
  through a single-worker executor that could hang during shutdown. Timeout
  and interrupt paths now stop the owned process group before returning.
  Python syntax validation passes.
- Re-ran the direct compiler/linker probes serially with the current local
  runtime: C object, Swift/Foundation executable, macOS SwiftUI executable,
  and iOS 27 SwiftUI library all passed. A bounded generic macOS
  `xcodebuild` project probe still timed out before target compilation and
  produced no build artifact. Its short log includes failed FSEvents startup
  and `DARWIN_USER_CACHE_DIR` `confstr(3)` returning `EIO`; native `getconf`
  reproduces that cache-directory error on this host, so it is not attributed
  to Hao without more evidence.
- With the locally rebuilt diagnostic `libhao.dylib` and staged Xcode 27.2,
  direct x86_64 `clang` C object compilation and linking passed. Direct
  `swiftc` Foundation and minimal macOS SwiftUI executable builds passed, as
  did a direct arm64 iOS 27 SwiftUI library build.
  `scripts/smoke-xcode27-tools.py` now has
  `--include-direct-compiler-smokes` to repeat these compiler/linker checks
  through the paired Hao CLI.
- `xcodebuild -version` passed, but the minimal generic macOS storyboard app
  build timed out at 60 seconds before compile/link. Its log records unresolved
  Xcode 27 `CoreDevice` imports in `DVTCoreDeviceCore`, a dropped
  CoreSimulatorService connection, and host CoreSimulator 1051.54.0 versus
  Xcode's required 1174.21.0. `actool` metadata queries, generic iOS asset
  compilation, `ibtoold` storyboard compilation, and direct `altool --version`
  also timed out in bounded probes.
- Result: the compiler and linker can produce small macOS binaries, including
  SwiftUI, through Hao. Complete Xcode app builds and asset processing remain
  blocked/unverified. No system framework changes, installation, or release
  were made in these tests.
- Read-only extraction of Xcode 27's own System Resources package found its
  matching `CoreDevice` 651.32, `CoreSimulator` 1174.21 and `ROCKit` 48
  frameworks, all arm64e-only. A separate framework-selection probe selected
  guest copies, but the current full build replay still reported unresolved
  CoreDevice 651.32 exports from `DVTCoreDeviceCore`; the temporary overlay
  did not make that build complete. The CoreSimulator XPC service also refuses
  to launch from a user-owned temporary overlay. No system files were replaced.

## Asset-tool library-validation follow-up (2026-12-14)

- Confirmed that the regular installer flow includes a read-only validator for
  the x86_64 `actool`, `ibtool`, and `ibtoold` stubs. If one is missing, linked to the
  wrong runtime, lacks Hardened Runtime/`allow-jit`, or carries
  `disable-library-validation`, `scripts/install.sh` marks the embedded runtime
  for refresh. The install flow then restores Xcode from its cached pristine
  Apple XIP before `scripts/embed-xcode.sh` regenerates the tool stubs. The
  embedding call uses `--translate --keep-library-validation` and a host cache
  profile. `ibtool` itself is an Xcode wrapper; the actual service executable
  is `ibtoold`.
- Found a coverage gap in `scripts/embed-xcode.sh`: the generic scan selects
  ARM-only images, while the universal scan previously searched only
  `Contents/Applications`. The installer now inventories all of `Contents`
  for universal launchable Mach-O executables, including asset tools and
  helpers elsewhere in Xcode. It filters out dylibs, symlinks, malformed
  images, and local `.hao-*` test backups; hard-linked aliases remain listed
  for safe splitting. `actool`, `ibtool`, and `ibtoold` remain explicit
  preflight requirements. Fixture coverage and shell syntax pass. A read-only
  scan of the existing staging copy found 341 universal `LC_MAIN` executables,
  but that copy is already Hao-modified, so the count is not a clean-XIP
  baseline. The newly discovered set has not been embedded or launch-tested.
  A clean-XIP end-to-end install has not yet exercised this updated installer
  path.
- Rebuilt the three asset-tool stubs in the isolated hard-link staging copy
  `.work/hao-lv-staging/Xcode.app` using the source embedder and current
  library-validation policy. The validator passed for `actool`, `ibtool`, and
  `ibtoold`; codesign inspection showed Hardened Runtime and `allow-jit`, with
  no `disable-library-validation`. The live `/Applications` bundle was not
  changed.
- A bounded generic-iOS asset-catalog compile using the staged tools started
  `ibtoold` but produced no `Assets.car` or completion output before the
  90-second limit. Its log contains Hao framework-selector/Swift-metadata
  warnings from WebKit, AuthKitUI, VFX, Photos, AVConference, and ImageKit; it
  does not show the earlier unresolved `_objc_debug_tag60_permutations` import
  in this run. This confirms the signature-policy defect is corrected in the
  staged candidate, but it does not establish that the tool service or build
  completes successfully.
- A separate 30-second staged `ibtool --version` probe with NullMoth providers
  explicitly disabled also timed out. That makes provider/cache generation an
  unlikely cause of this particular stall; it still does not identify whether
  the remaining wait is in Hao initialization, the helper's XPC handshake, or
  another Xcode service.
- A verbose 20-second run shows `ibtoold` gets through Hao startup, loads
  Xcode's IDEFoundation/DVT frameworks and system WebKit/SceneKit, then stops
  producing output. The host sandbox would not allow `sample` to inspect that
  process (`sample cannot examine process ...; try running with sudo`). Added
  `scripts/diagnose-ibtoold-sample.py` to run `ibtool` as the user, request one
  admin authorization, sample only the spawned `ibtoold` process, and stop the
  diagnostic `ibtool` process group. This should locate the blocked thread
  before further runtime changes are attempted.
- Ran a local control with the installed Xcode 26.5 `ibtool --version`: it
  returned valid XML and exit 0 in under 20 seconds, despite logging that the
  host CoreSimulator service is unavailable. This rules out CoreSimulator
  unavailability alone as sufficient to explain the Xcode 27/Hao hang. Xcode
  26.5 remains a diagnostic comparison only and is not added as an installer
  dependency or fallback.
- Remaining blocker: investigate why `ibtoold` does not return from its XPC
  request after launch even with library validation retained. Do not treat the
  `DisableLV` change alone as an `actool`/`ibtool` fix or publish it as a
  successful build. No iOS or macOS app build passed in this follow-up.
- A privileged live sample of `ibtoold` on macOS 26.7.4 (Xcode 27.2 build
  25408, x86_64) changes the diagnosis: in the first ~0.6 seconds, 3,548 main-
  thread samples show nested `load_image → hao_resume_image_binding →
  hao_resolve_import → dep_handle → open_library → load_guest_canonical`
  work. It is not sitting in the helper's XPC handshake. The log shows 3,649
  guest shared-cache images and successful resolution of the previously
  missing `_objc_debug_tag60_permutations` symbol. The run was intentionally
  stopped by the diagnostic (`ibtool exit -15`), so that exit is not itself a
  crash result.
- The sample also shows why the current user AOT cache does not speed this
  process: Hao refuses that cache for a process requiring library validation.
  Do not disable library validation to work around it. The generated Swift
  tables identify macOS 27.2.1 (26B131), while the host is 26.7.4 (25G424); this
  is a separate cache/table compatibility issue and remains release-blocking.
- Implemented an indexed identity-range lookup in `source/hao-runtime/src/macho.c`.
  `hao_identity_guest_image()` previously walked every loaded image and each
  identity segment for every identity query. It now uses the existing immutable
  interval index with a distinct identity-range class, preserving the old
  linear path if index publication fails and avoiding false positives in
  unmapped image gaps. The macOS 26 runtime dylib rebuilt successfully; the
  loader corpus passed (171/171), and the image-list stress test passed with
  100 loads, 100 failing binds, 50 unloads and 686,544 concurrent lookups.
  This targets a measured hot path but does not yet establish that `ibtoold`,
  `actool`, or a full app build completes.
- Added direct coverage for the identity-range index: a live mapped address is
  identified as its image, and the same address stops resolving after unload.
  The existing stress coverage continues to verify live image lookup while
  loads and unloads race.
- Retested only `ibtool --version` for 30 seconds with the freshly rebuilt
  runtime supplied as an alternate dylib to the same staging Xcode 27 bundle;
  it still timed out. Its four-line stderr had no unresolved imports or crash
  message. Thus the index optimization is safe under the loader tests but has
  not resolved the observed long initialization; further sampling with this
  exact rebuilt runtime is needed before attributing the timeout to another
  subsystem.
- Probe logs: `/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-tyvaeuiy/`
  `/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-zmathcgu/`,
  and `/private/tmp/hao-ibtoold-sample.stderr`.

## Private framework overlay follow-up (2026-12-14)

- Built a diagnostic x86_64 Hao CLI/runtime pair with an opt-in
  `HAO_GUEST_FRAMEWORK_ROOT` mapping. The mapping is limited to
  `/Library/Developer/PrivateFrameworks`; without the variable the normal
  loader behavior is unchanged. The pair compiles, and its CLI starts.
- The first bounded `xcodebuild -list` probe showed that dependency loads used
  the extracted Xcode 27 CoreDevice/CoreSimulator frameworks, but Xcode later
  opened CoreDevice directly by its absolute install name. That direct `dlopen`
  bypassed the first mapping and could load a second copy from the host.
  Updated Hao's explicit guest `dlopen` path to apply the same mapping before
  canonicalization, so dependency and explicit loads converge on the packaged
  image. Rebuilt the pair successfully.
- A second 45-second `xcodebuild -list` probe confirmed the direct CoreDevice
  `dlopen` selected the packaged framework; the prior unresolved CoreDevice
  imports and duplicate-class warnings were absent from that probe. Xcode still
  could not connect to `CoreSimulatorService` 1174.21: launchd has no matching
  runnable host service, and the extracted XPC service bundle is in a temporary
  user-owned directory rather than the protected system location. The command
  timed out before project discovery. No app build passed.
- This overlay remains experimental and opt-in. It does not repair launchd/XPC
  service availability or make an `arm64e` service executable natively on
  Intel. It is not enabled by the launcher or installer and is not release
  eligible. Logs: `/private/tmp/hao-overlay-project-list.log` and
  `/private/tmp/hao-overlay-project-list-v2.log`.
- Repeated the bounded iOS 27 `HaoStress` SwiftUI device-SDK build with the
  overlay runtime and a fresh DerivedData directory. It timed out at 90
  seconds during CoreSimulator discovery; it produced no asset, Swift compile,
  link, or `BUILD SUCCEEDED` marker. The trace again selected the packaged
  CoreDevice/CoreSimulator images, then reported that the Xcode 27.2
  `CoreSimulatorService` XPC service could not be started from the temporary
  extraction because launchd requires its bundle to be root-owned in the
  protected system location. Log: `/private/tmp/hao-overlay-ios-build.log`.
- The local historical runtime snapshots checked for this follow-up still have
  cache tables tied to macOS 26B131 / UUID `262FA161F25B34F2B18BC7ED4369D620`;
  none is a valid table set for the current host cache. No generator source or
  matching `25G424` table set was found in the checked snapshots.

## Bounded macOS build follow-up (2026-12-14)

- Repeated the minimal generic macOS `MinimalIBProbe` build with a 25-second
  bound and the production-equivalent Xcode plug-in exclusions. `xcodebuild`
  did not reach target compilation or linking before the bound. Adding the
  discovered CoreDevice pop-device DeviceKit plug-in identifier to
  `DVT_PLUG_INS_TO_IGNORE` did not change the result; Xcode still initialized
  CoreSimulator discovery. This filter is not a supported way to suppress
  DeviceKit or CoreSimulator services.
- The captured stderr still reports CoreSimulator 1051.54.0 where Xcode 27.2
  requires 1174.21.0, unavailable `CoreSimulatorService`/`simdiskimaged` XPC,
  and unresolved CoreDevice 651.32 Swift imports in `DVTCoreDeviceCore` while
  the active system CoreDevice is 518.31. These occur before an app compile;
  changing application build settings or suppressing unresolved-import
  diagnostics cannot safely repair the incompatible host API.
- Hao also reported unresolved `_objc_debug_tag60_permutations` and
  `dyld_stub_binder` imports and an uncertified Swift value representation
  during initialization. The trace records the current host cache UUID
  `196F330150DA380B8364BE52D4538D1B`; it does not demonstrate a successful
  cache-bound ABI-table match.
- Fixed a wrapper preflight failure in `scripts/xcodebuild-hao.sh`: its
  best-effort `otool`/CoreDevice version extraction could terminate the shell
  under `pipefail` before Hao ever launched. The version probe now tolerates
  extraction failure. Verified `xcodebuild-hao.sh -version` against the
  installed matching Hao CLI/runtime; it exits 0 and reports Xcode 27.2.
  A subsequent 25-second generic macOS build probe, with the Xcode 27 resource
  package on `DYLD_FRAMEWORK_PATH`, still timed out before target compilation.
  It continued to report unresolved `_objc_debug_tag60_permutations` and
  `dyld_stub_binder`; the path did not demonstrate that CoreDevice imports
  were fixed. This is a wrapper fix, not a build pass.
- Expanded the matching Xcode 27.2 `XcodeSystemResources.pkg` into an isolated
  temporary directory. It contains the expected CoreDevice 651.32,
  CoreSimulator 1174.21, and ROCKit 48 frameworks, but their principal
  executables are `arm64e`-only. This confirms the versioned payload exists; it
  does not make those frameworks directly loadable by native Intel processes
  or make launchd's simulator services runnable on x86_64. The earlier
  `HAO_GUEST_ROOT`/`DYLD_FRAMEWORK_PATH` probes did not resolve build
  initialization; the later opt-in framework-overlay experiment is recorded
  above and remains blocked at simulator XPC startup.
- Probe logs are under `/private/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-m8pscok_`
  and `.../xcode27-tools-kkopg5k6/`. No system files, installed Xcode bundles,
  or release artifacts were changed by that probe. At that point no source
  patch had been made; the later opt-in overlay source experiment is recorded
  above. The observed framework symbols are version-specific APIs, and
  returning fabricated values or ignoring those imports could turn an early
  diagnostic into later memory corruption.

This is another bounded failure, not a build pass. Beta 3 remains blocked by
the cache-table gate and the Xcode 27 CoreDevice/CoreSimulator host mismatch.
Do not claim generic macOS, iOS, SwiftUI, or real-project builds work until a
fresh complete build reaches `** BUILD SUCCEEDED **` with a cache-matched
runtime.

## Native Xcode 26.5 shadow-SDK follow-up (2026-12-14)

To isolate the SDK/compiler boundary, an ignored `.work` copy of the Xcode 27.2
macOS SDK was made. Its text stubs had only the `arm64e.x1` target labels
removed, and its metadata was adapted for Xcode 26.5's SDK lookup. No installed
Xcode or system SDK was changed. With native Xcode 26.5 `xcodebuild` and the
absolute shadow `SDKROOT`, a real ChemSplash macOS build successfully ran
`actool` and compiled the asset catalog even while CoreSimulator XPC was
unavailable. The build then failed while Xcode 26.5 tried to import the Xcode
27.2 Swift standard-library interface: Swift 27 requires the
`BorrowAndMutateAccessors` language feature, which the older compiler cannot
parse. Removing the feature flag in the disposable SDK copy only changed this
to explicit unsupported-accessor errors; it did not provide a valid
compatibility fix.

A GeoDataConverter macOS build using the same path also completed asset
processing and reached C++ target compilation, then failed because this host
does not have the project's external GDAL development headers (`gdal.h`).
That is a project dependency, separate from the Xcode/Hao blocker. These
fallback probes show that host-service errors alone do not always stop asset
processing, but the Xcode 26 compiler cannot consume the Xcode 27 Swift SDK.
They are not Xcode 27/Hao build passes and do not justify adding this fallback
to the installer.

## Beta 3 release gate (2026-12-13)

- The current Hao source compiles to an Intel x86_64 runtime with the
  Tahoe deployment target. The release builder correctly refuses to package
  it: 16 cache-derived ABI tables in source/hao-runtime/generated.lock
  target cache UUIDs 262FA161F25B34F2B18BC7ED4369D620 and
  954AA5DE1C5D3D479921AF7AF681D333, while this host's macOS 26.7.4 cache
  is 196F330150DA380B8364BE52D4538D1B. This blocks release validation but
  does not prove that every local execution path fails: Alpha 17 successfully
  built the bounded HaoStress fixture with the old tables. Local diagnostic
  reuse is now possible through a separately marked, non-release mode; the
  normal release gate remains strict.
- Rechecked the older local Hao snapshots and prebuilt metadata: their table
  locks also describe macOS build 26B131, not 25G424. An older snapshot's
  catalog gate fails all 15 of its cache-bound inputs against this host. A
  payload manifest that names UUID 196F3301 is not proof that its embedded ABI
  tables were generated from that cache.
- Searched the vendored source, the fresh upstream clone, and retained source
  snapshots for the generators. The repository documents that the compiled-in
  table generators are not included; no Tahoe-specific generated set is
  available locally. Regeneration needs those generator sources or an
  independently reproducible replacement before any stamps or hashes change.
- The runtime unit target passed in an isolated standard-flag build
  (make ... MACOS_MIN=26.0 unit, exit 0); the x86_64 runtime build completes.
  The targeted JIT-arena/W^X and async fixtures pass. On Intel, async compares
  JIT with the Hao interpreter because a native ARM64e reference cannot run
  here. The legacy dyld-fixup fixture also passes using native x86_64 output
  as its reference, then comparing ARM guest JIT, interpreter, and AOT. Its
  runner now selects the reference by host architecture and keeps Swift
  module caches in its build directory.
- The full upstream make test target is not green on this Intel host.
  Remaining failures include tests that execute native ARM64 baselines
  (Bad CPU type) and AOT checks affected by host cache, set-ID, filesystem
  permission, and diagnostic timing constraints. These are not counted as
  app-build passes.
- Current Xcode 27.2 tool smoke: xcodebuild -version passes; actool
  times out with the configured launcher and aborts in the clean environment
  because the host lacks CoreThemeDefinition; ibtool --version times out.
  No current full iOS or macOS app project build passed in this run.

**Beta 3 is not package-ready:** regenerate and validate every cache-bound
Hao table for the target Tahoe cache, then rerun the Xcode SDK and real-project
builds. The existing catalog gate remains enabled.

### Runtime handoff follow-up (2026-12-13)

- An isolated direct `ibtoold --compile` using diagnostic runtime UUID
  `82020EB4-35AA-307C-8741-3A0919634662` compiled the fixture storyboard and
  emitted both expected `.nib` files and `Info.plist`.
- A 60-second `actool --print-asset-tag-combinations` probe with that runtime
  selected timed out. The earlier `DYLD_PRINT_LIBRARIES` trace showed the
  XPC-launched `ibtoold` loading the older runtime UUID
  `7DFEC16B-A9BB-3B3C-9C69-10531206C1BB` from the Xcode bundle. So the direct
  storyboard pass does not imply the asset-tool/XPC path is fixed.
- Installer resume now byte-compares both embedded Hao libraries to the
  selected payload, restores pristine Xcode from the cached XIP on mismatch,
  and verifies both files after embedding. This prevents a stale embedded
  runtime from silently passing the install marker check.
- The installed Xcode `actool` x86_64 slice still has DisableLV. The current
  image-set embedder removes it, and its post-embed gate now refuses tool
  stubs with DisableLV or without `allow-jit`. A writable-workspace launch of
  copied corrected stubs is not a valid `/Applications` installation test;
  it still refused Hao's `CS_REQUIRE_LV` transition with `EINVAL`.
- Resume now runs a dedicated `actool`/`ibtoold` signature-and-load-command
  validator. It forces Xcode refresh if either stub is stale even when both
  Hao dylibs match, and the privileged phase checks again after embedding.
  The validator passed against the locally regenerated tool stubs and
  correctly rejected the installed `actool` with DisableLV.
- The runtime candidate remains release-blocked by the 16 ABI tables whose
  cache UUIDs do not match Tahoe 25G424. No full iOS or macOS app build passed
  in this verification pass; no installer was rebuilt or installed.

### Latest verification pass (2026-12-13)

- Re-ran `scripts/build-hao-release.sh` against Xcode 27.2 and the host's
  selected `x86_64h` cache (`196F330150DA380B8364BE52D4538D1B`). It stopped
  at the release gate: all 16 cache-bound tables are generated for other
  cache UUIDs. The gate correctly prevented runtime and skeleton packaging.
- The builder now has an explicit local diagnostic mode requiring both
  `HAO_LOCAL_ALPHA=YES` and `HAO_ALLOW_UNVERIFIED_ABI_TABLES=YES`. It reuses
  existing tables only, writes the mismatch into the payload manifest, and
  marks the output `compatible_with_host_cache: false` and
  `release_eligible: false`. Neither flag alone bypasses the normal gate.
- Retried the asset-free SwiftUI `HaoStress` generic-iOS build with the prior
  Beta 1 runtime candidate and the explicit trusted-project Swift plug-in
  sandbox opt-out. The candidate aborted before compilation after Hao reported
  unresolved `_objc_debug_tag60_permutations` and `dyld_stub_binder` imports;
  no `BUILD SUCCEEDED` was produced. Log:
  `.work/beta3-prior-runtime-ios-no-assets-fastpath-retry.log`.
- A separate retry using the current diagnostic runtime reached Swift
  compilation but was interrupted at its 120-second bound while compiling
  `Worker5.swift`; this is inconclusive, not a pass. Log:
  `.work/beta3-known-passing-runtime-ios-no-assets-fastpath.log`.
- Replayed the previously successful simulator-SDK fixture with the matching
  historical runtime hash (`0d5829ac…`) and cached DerivedData. The current
  wrapper exited 72 after its CoreSimulator version warning and emitted no
  Xcode build result. The old success is therefore not currently reproducible
  through the shipping wrapper. Log: `.work/beta3-known-passing-runtime-exact-retry.log`.
- Installer Swift sources still typecheck with Xcode 26.5, shell syntax and
  `git diff --check` are clean. These checks do not substitute for app builds.
- No fresh real-project iOS or macOS build completed in this verification pass.
  Current evidence still includes CoreSimulator/CoreDevice version and
  service mismatches, plus asset-tool and Swift plug-in stalls. Do not prepare
  or publish Beta 3 until a cache-matched runtime and reproducible app-build
  passes are available.

## Latest bounded build probes (2026-12-12)

Using the isolated Xcode 27.2 candidate at
`.work/ibtool-candidate.qlBjeI/Xcode.app` and the installed Tahoe guest cache:

- `actool --print-asset-tag-combinations` completed successfully after taking
  longer than the earlier 40-second bound but within 120 seconds.
- A generic iOS device-SDK asset compile completed successfully within 120
  seconds and produced `Assets.car`. This confirms the standalone asset step;
  it does not establish a full iOS target build.
- The minimal generic macOS `MinimalIBProbe` build did not reach compilation
  or linking within 180 seconds. This remained true after the smoke harness
  applied the same non-iOS plug-in exclusions as `xcodebuild-hao.sh`. Its log
  reports CoreSimulator 1051.54 vs Xcode's expected 1174.21, an unavailable
  CoreSimulatorService, and unresolved newer CoreDevice Swift imports. No
  simulator was booted. The harness now mirrors the production wrapper's
  plug-in filtering for this macOS probe; that alone does not bypass Xcode's
  build-service startup path.

These are component-level results, not proof that all iOS/macOS projects build.
The actool successes show that a long cold Hao load can finish; do not describe
the 40-second timeout as a reproducible permanent hang. The full macOS build
and real-project builds remain unresolved on this host.

## Hao upstream refresh (2026-12-13)

Cloned `https://github.com/lythka/hao-runtime` to
`.work/hao-runtime-upstream-20261213-retry`. Its `main` HEAD is
`d25585f7d4ad1215953fc0ee2fe9876c339e5944` (2026-12-08), exactly the commit in
`patches/hao-runtime/BASE_COMMIT` and `source/hao-runtime/UPSTREAM.md`. No
newer upstream `main` commit was available; the newest other fetched branch is
`runtime/20261124-xcode-ios`, dated 2026-11-24. The clone has 1,140 source
files, all of which have a same-path counterpart in the 1,629-file vendored
tree; 40 common files differ because the vendored tree also contains project
work. Do not copy upstream files over these local integration changes blindly.

The integration patch has SHA-256
`685401a2dc2a0566e1ecc9b92663c9c6bb0cc34b5d0e0419c2cb4176d716f44c`, but it
is stale relative to the vendored tree: reverse-apply fails in `runtime.c` and
`dsc.c`. Treat the full vendored source as canonical; do not claim the patch is
reproducible or use it to build a release until it is regenerated and checked
against the exact upstream base.

The local source compiles, but this is not a runtime release. The latest
source-built candidate completed the full unsigned `HaoStress` iOS device-SDK
build, including SwiftUI macro expansion and asset processing. A targeted
Foundation indirect-result regression test now passes under Hao. The real
GeoDataConverter macOS build has not yet passed: a bounded `xcodebuild -list`
run remained active until its 45-second timeout while CoreSimulator reported
an older host framework and unavailable service. The ABI-table cache mismatch
below also remains. Do not publish this candidate runtime archive or replace
the current release payload based on fixture passes alone.

## Target identity

| Component | Tested identity |
| --- | --- |
| Host | Intel x86_64; macOS 26.7.4 (25G424) |
| Xcode | 27.2 (25400.63.5, 27B52) |
| Native cache in maintainer payload | x86_64h, UUID `196F330150DA380B8364BE52D4538D1B` |
| Guest cache | macOS 26.6.2 (25G83), Mac14,8, arm64e UUID `F2E86C53-6052-388B-BA71-5A0C9B569413` |

## Verified results

| Area | Result | Boundary |
| --- | --- | --- |
| Host preflight | PASS on the maintainer Intel Mac at 26.7.4 / 25G424 | Other Intel models/builds require validation |
| Ad-hoc Xcode stub entitlements | Beta 3 source retained Xcode's `com.apple.private.system_installd.connection`; current source now restores that one source entitlement on the primary Xcode stub only, while retaining library validation and stripping unrelated private entitlements | Targeted source tests pass; no rebuilt installer or fresh Xcode Components UI acceptance run yet |
| Xcode GUI | PASS: Xcode reached the project chooser and an opened project through the Hao launcher | Settings later crashed; GUI stability is unresolved |
| Xcode System Components | PASS once through Xcode's own UI | Not a repeated clean-host acceptance test |
| iOS SDK builds | A recorded source-built-runtime run completed `HaoStress` for generic `iphoneos`, Debug, arm64, unsigned; latest attempt after restoring the Xcode 27 host frameworks stopped before target compilation | Fixture only. No Simulator runtime launched; reproduce the pass on the current service/framework state before treating build readiness as reliable |
| Swift plug-in server | PASS in an isolated Xcode-like fixture: native Intel CLT clang/SDK relinked an ARM Swift plug-in server; output had x86_64 + ARM and `__HAO_MAIN` | Isolated linker/embedding test, not yet a second-Mac installer acceptance result |
| Hao runtime in Alpha 17 | The published Alpha 17 manifest pins the older Alpha 6 v5 archive; its `libhao.dylib` SHA-256 is `d8f888e5d1443a784562c4b8a19c8b177a3f0353814d7e57a4c4046197e647f6` | It does not contain the newer runtime used by the passing iOS build fixture |
| Beta 1 Hao runtime candidate | Latest compatible prerelease asset `Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5-beta1.tar.gz`, SHA-256 `3c365de27ba62a1b953103fdba9479bce46f5679220eb1b20cf3cecd3f1e45ac`; embedded `libhao.dylib` SHA-256 `20aa759da805832133647b05449f2221713d6243cd93666eba12d0cd12dc3022`; `xcode27_ibtoold_compat=true` | Historical SDK fixture builds passed; bounded tests on real ChemSplash and PyManager catalogs and a ChemSplash device build timed out at actool/ibtoold startup. Do not claim real-project build support yet |
| Current diagnostic runtime candidate | SHA-256 `2368985c83919e8fe47b2c7687992ba37da2b048396b9b871163f2ca3c6426cb` (x86_64), UUID `639EB81B-31E3-3896-A6C4-2F8739DC10ED`; built with installer release flags | Targeted `NSDictionary.Iterator.next()` indirect-result fixture passes. Full real macOS build is not established; cache gate still blocks release |
| Resume runtime replacement | Beta 1 source detects a runtime hash mismatch and restores pristine Xcode from the cached Apple XIP before embedding the pinned runtime | Requires Xcode to be closed; not yet confirmed on a second Mac |
| Runtime prerelease updater | Beta 2 source queries GitHub prereleases, orders compatible runtime assets by upload time and asset ID, and compares GitHub's published digest; replacing an asset under the same tag is designed to trigger an update | Beta 2 is published as the latest installer release; verify updater behavior against live assets on another Mac |
| Installer signing | PASS: Beta 1 app signed Developer ID Application; PKG signed Developer ID Installer | Beta 1 has a confirmed app-launch crash; do not use it for testing |
| Notarization | PASS: Beta 1 app and PKG Accepted, stapled and validated; `pkgutil` signature and Gatekeeper install/execute assessments passed | Notarization did not catch the update-checker crash |
| x86-only host cache path | Installer, embedding, release gate, interface-unit, payload and runtime identity tools now discover plain `x86_64` and `x86_64h` caches; end-to-end support is blocked because the current runtime's compiled ABI tables target different macOS/cache inputs | Reporter MacPro6,1 / Ivy Bridge is not yet supported by a validated release; skeleton relinking alone is insufficient |
| Fresh real-app builds | GeoDataConverter and ChemSplash full builds remain unverified. Latest isolated Xcode candidate can complete a generic iOS `actool` asset compile and produce `Assets.car`, but the minimal generic macOS build did not reach compilation within 180 seconds. | Standalone asset processing passes; no current real-app iOS or macOS build pass. Xcode build-service startup still reports CoreSimulator/CoreDevice host mismatches. |
| Fresh self-created smoke projects | Latest generic iOS asset compile completed; latest minimal macOS `MinimalIBProbe` build timed out before compile/link, even with production-equivalent non-iOS plug-in filters. | No complete self-smoke app build pass. No simulator runtime was launched. |
| Simulator runtime | FAIL / unresolved: iOS 26.5 stuck at Preparing/Installing; iOS 27.2 Unavailable. Original host framework is now 1174.21, but its `simdiskimaged` executable is arm64e-only and launchd reports exit 78 (`EX_CONFIG`); XPC remains disconnected. | Excluded from alpha claims; healthy service discovery, simulator boot, and post-restore iOS build remain unverified. See [SIMULATOR-PROFILE-COMPAT.md](SIMULATOR-PROFILE-COMPAT.md). |
| Settings | UNRESOLVED: opened in an earlier run; later opening caused Xcode crash | No fix accepted |
| Second-Mac installation | PASS: user confirmed the Alpha17 preview3 installer completed successfully on the other Mac | User-reported acceptance; no detailed second-host diagnostics supplied |

## Latest bounded build diagnosis (2026-12-12)

### Native cache/table mismatch found

The source-built Tahoe runtime compiles with the installer flags, but its
cache-derived ABI tables do not match this host. `tools/hao_catalog_gate.py`
against `/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_x86_64h`
reported host cache UUID `196F330150DA380B8364BE52D4538D1B` and **16 of 16
cache-bound tables made for other UUIDs** (`262FA161F25B34F2B18BC7ED4369D620`
and `954AA5DE1C5D3D479921AF7AF681D333`). `generated.lock` identifies those
tables as generated for macOS 27.2.1 / build 26B131, while the installer target
is macOS 26.7.4 / build 25G424. The upstream architecture guide says the
generators for compiled-in tables are not part of the repository. Do not
publish or install the current source-built runtime as a Tahoe fix until those
tables are regenerated and pass the cache gate.

This is also the blocker for the issue reporter's x86_64-only cache. The
embedder accepts both x86_64 and x86_64h caches and can relink Xcode skeletons
against the selected cache, but that does not regenerate the runtime's
compiled-in ABI tables. The current build now prints the selected cache subtype
and UUID and exits before compilation or skeleton work when those tables are
stale. A plain x86_64 cache is a supported CPU subtype in Hao's documented
floor; it still needs ABI tables generated and validated for its actual Tahoe
cache before the installer can claim support.

The pinned installer manifest still describes the older Beta 1 archive and
patch digest based on `f3abab48c2a6022c2bd1a24aede6ba42fdb7076e`. The vendored
source declares base `d25585f7d4ad1215953fc0ee2fe9876c339e5944`, but its
integration patch is stale and cannot currently be applied or validated
against that base. The patch SHA-256 is
`685401a2dc2a0566e1ecc9b92663c9c6bb0cc34b5d0e0419c2cb4176d716f44c`;
the last cache-gated build before the new Foundation fix was SHA-256
`6dc12d9421f71d11db2b21bff42bb1cc98ac9e07fa4888e23f6c95e8012336c9`. These
are source/build identities only, not a validated runtime release. The release
builder now runs the cache gate before skeleton generation and stops early on
this mismatch.

The root AOT cache currently contains format 8 files; this source expects
format 10. The newer runtime cannot use those old cache files, so it falls
back to JIT until a matching runtime-bound cache is generated. This explains
additional cold-start/build delay but does not, by itself, explain the
CoreSimulator/Objective-C crash during iOS asset compilation.

A source `make aot` run built the runtime but did not pass its AOT test target:
the macOS host lacks GNU `timeout`, and a temporary local wrapper let the
suite continue only far enough to encounter restricted `chmod`/set-ID cases,
host-cache mismatch checks, and integration-sensitive expectations. Treat
that run as blocked/inconclusive, not as a runtime test pass. The release
builder's new cache gate is a separate, successful fail-fast check.

The current-source local runtime was embedded into an isolated copy of Xcode;
the installed Xcode and system frameworks were not changed. With providers both
enabled and disabled, `actool --version` and asset-tag discovery exceeded a
20-second limit. Running `actool` without Hao exited immediately because
Xcode's ARM-only `CoreThemeDefinition` is unavailable to a native Intel
process. A direct Hao-loaded `clang -v -E -dM` invocation completed in 2.3
seconds, while a bounded minimal macOS `xcodebuild` stopped after external-tool
discovery and timed out at 35 seconds. Its log reported CoreSimulatorService
connections refused and simulator discovery disabled. These results narrow
the problem to the Xcode/Hao tool-service path, but do not yet identify a safe
runtime fix or establish that CoreSimulator is the only cause.

Fresh self-created Objective-C AppKit and UIKit smoke targets were also run
through `scripts/xcodebuild-hao.sh`, each with a 45-second hard limit and
separate DerivedData. Both reached build-operation creation, but were
interrupted at the limit while CoreSimulator still emitted missing-screen-key
errors for eight older profiles. The system repair wrapper then incorrectly
reported zero remaining because it did not parse numeric-string dimensions;
this is fixed in source and fixture-tested, but not yet reapplied system-wide.
The logs also contain Hao's report-only Swift ABI audit warnings from
`xcodebuild`/`SWBBuildService`. These are diagnostic observations, not a
successful build or proof those warnings caused the stop.

The runtime updater's local `PREPARE_ONLY` path accepted the staged candidate
archive and generated a compatible selected manifest after checking its
GitHub-style SHA-256, archive paths and pinned target/Xcode/cache identities.
This verifies the updater's local preparation logic only: no GitHub asset was
published, no live GitHub release-selection check was performed, and the
candidate was not installed into the user's Xcode.

## Release-flag Interface Builder and iOS asset probes (2026-12-11)

An earlier comparison used a candidate built without the installer definitions
`ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1`,
`QUARANTINE_UNCERTIFIED_SWIFT_STORAGE=1`,
`XCODE27_SETTINGS_NIL_RING=1`, and `XCODE27_IBTOOL_COMPAT=1`. That test was not
representative: Library Validation ignored its guest root and the tool stopped
on `CoreThemeDefinition` before reaching the Interface Builder code under
investigation.

The candidate was rebuilt with the exact flags from `scripts/build-hao-release.sh`
and tested only in `.work/ibtool-candidate.qlBjeI/Xcode.app`; the installed Xcode
was not changed. Its runtime SHA-256 is
`6dc12d9421f71d11db2b21bff42bb1cc98ac9e07fa4888e23f6c95e8012336c9`. The
release-gated, exact-symbol JavaScriptCore disassembly-label fallback now lets
the minimal storyboard compile pass. This fallback only skips an optional
diagnostic callback in `ibtoold`; it is not evidence that general JSC or
Interface Builder ABI gaps are fixed.

The bounded iOS `actool` asset-compile probe still fails. Its stderr reports
missing CoreSimulator device-profile screen keys, failure to discover device
types/runtimes, and a disconnected `simdiskimaged`. The subsequent `ibtoold`
crash occurs while CoreFoundation formats an Objective-C argument; it is a
separate runtime/ABI failure and has not been fixed. The complete bounded log
is retained locally at
`/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-c78vh1jx/actool-ios-asset-compile.stderr`;
this user-specific temporary path is evidence for this run, not a distributable
artifact. No iOS application build, archive, runtime release, or GitHub asset
replacement is claimed.

The latest source build was already up to date. Its embedded runtime identity
and checksum are listed in the acceptance matrix. In a separate bounded run,
the isolated Xcode candidate timed out during storyboard compilation at 20
seconds and a minimal macOS project build at 45 seconds. The project log shows
the still-missing legacy device-profile fields and then stalls at `ibtool
--version`. These outcomes mean neither the current source runtime nor its
installer archive is ready to replace the GitHub prerelease asset. See the
dated evidence and exact repair state in [DIAGNOSTICS](DIAGNOSTICS.md).

## Follow-up runtime check (2026-12-11)

The upstream source refresh dropped three `ibtoold` JavaScriptCore signature
bridge entries; they are restored in the working tree. A broad experimental
fallback was previously rejected after it moved a storyboard crash into native
`libobjc` initialization. The current patch uses a narrower exact-process,
image, and symbol fallback for an optional JSC diagnostic callback. With the
installer's exact release flags, the isolated minimal storyboard compile now
passes. This does not resolve the later iOS asset-compile crash.

There is a recorded earlier `HaoStress` Simulator SDK build pass in
`.work/ios-build-simulator-sdk.log`, but it is not reproducible with the
archived runtime today. The current exact-flags candidate passes the minimal
storyboard probe, while direct iOS asset compilation still crashes after
CoreSimulatorService reports invalid/missing device profiles and
`simdiskimaged` disconnects. The candidate is not verified for full builds
and must not be published as a replacement runtime.

## Alpha17 preview3 installed release

The **Alpha 17** release contains installer build **0.2.0-alpha17-preview3**. The user confirmed the installation succeeded on the second Mac. The app and PKG were signed with Developer ID; Apple's notarization submissions were **Accepted**, the PKG staple validated, and package signature/Gatekeeper checks passed on the maintainer host.

**Important runtime distinction:** The packaged installer manifest still points to `Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5-v5.tar.gz` from Alpha 6 (SHA-256 `0c01afa91aa2d4a515eb83fca50caa4fc3752136fa43c42a6b8fb66195c4416b`). The locally tested `iosbuild-alpha17` Hao archive is separate, has SHA-256 `3c365de27ba62a1b953103fdba9479bce46f5679220eb1b20cf3cecd3f1e45ac`, and was not attached to Alpha 17 or selected by its manifest. Therefore the successful iOS fixture builds document a newer candidate runtime, not the runtime delivered by the published release. In addition, `install.sh` resumes an existing Hao-embedded Xcode without replacing its runtime. A pristine-source install of Alpha 17 still selects the old pinned archive.

| Artifact | SHA-256 |
| --- | --- |
| `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.pkg` | `887a30f6e23420d27d6dddd8defc6d44fce3e7f65d6febd0f0b4d313adbad91` |
| `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.app.zip` | `6ab19ad5a613ea013a24630af88bccb562a35966ee884ac8f12bfeda1b45d577` |

The GitHub release is tagged `v0.2.0-alpha17`. The PKG asset uses the versioned filename expected by the installer's self-update feature. It is the same byte-for-byte package as the local preview3 artifact; verify its checksum after downloading. The app ZIP is the notarization-accepted preview3 app archive. GitHub also provides source archives for the release tag.

## Beta 1 candidate work

The runtime prerelease is published separately as `hao-v0.2.0-beta1-runtime`. It is the candidate runtime that passed the recorded `HaoStress` iOS device and Simulator SDK fixture builds. Beta 1 updates the installer manifest to that archive and fixes resume so a mismatched older embedded runtime is not silently kept: the installer restores matching pristine Xcode from the cached Apple XIP and then embeds the current runtime. The app's update-version parser also recognizes `alphaN-previewM` tags, allowing a running Alpha 17 preview build to see Beta 1.

The notarized Beta 1 app and PKG passed package-content audit, Developer ID signing, Apple notarization and staple/Gatekeeper checks. After launch, however, the app crashed in `InstallerModel.isVersionNewer` while running the GitHub update check. The crash report identifies an `NSRange` created from `Substring` indices and applied to a different `String`, triggering a Foundation range assertion. Do not use Beta 1 for testing. The source fix uses matching UTF-16 ranges, and a corrected Beta 2 build is in progress. No installer Beta 1 GitHub release was published.

| Artifact | SHA-256 |
| --- | --- |
| `Intel-Hao-Xcode27-Installer-0.2.0-beta1-DeveloperID.pkg` | `6fc4fb3379e41408f5421e93de11cc07e30e9c9eda30249fe3f1d085d1e1dba2` |
| `Intel-Hao-Xcode27-Installer-0.2.0-beta1-DeveloperID.app.zip` | `4cc3aa5d5b4fc3d75bbaef9862648f106dc002dc8fd70664b2daafb87e0b3ce5` |

The extracted Beta 1 PKG contained the expected runtime URL and archive hash, `xcode27_ibtoold_compat=true`, runtime-mismatch replacement from the cached Apple XIP, and bundled NullMoth/MCP assets. All 24 shipped shell scripts passed `bash -n`. This verifies packaging and wiring, not a fresh end-to-end iOS project build on the second Mac. Simulator runtime installation/boot remains unverified.

## Beta 2 correction

The update checker's prerelease parser now builds `NSRange` against the same `NSString` whose UTF-16 ranges it reads. This fixes the Beta 1 startup crash observed on macOS 26.7.4. Beta 2 is published as the repository's latest release at [`v0.2.0-beta2`](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/v0.2.0-beta2), tagged at build commit `7169b096b3babcda457878844aee5e410818d9c4`.

The release contains the Developer ID app ZIP, PKG, and `SHA256SUMS.txt`. Their SHA-256 values are `85ad8fce329747784b3ffadc23e723c80e81102e7db9bd1353e86531b0199415` (app ZIP) and `e58cfae370b2586b7494409791523ab1a2169aaec676af52b2fadbcc6759db53` (PKG). These are the exact artifacts previously notarized and copied to USB; the installer source/runtime remains distinct from the newer Hao source commit on `main`.

Known limitations remain: Simulator runtime installation is unresolved; Settings stability and full project/asset-tool compatibility are not established. The release notes list the tested scope and current boundaries.

## Build and translation evidence

## Pending next alpha: incremental NullMoth provider worker

The current working tree adds a private per-user queue for Hao's NullMoth
provider misses. Hao writes only a canonical path to the queue (it does not
hash large files on Xcode's load thread), then continues with its normal
guest/JIT behavior. The bundled LaunchAgent worker validates the path against
the selected Xcode bundle, Apple system frameworks/libraries, or Developer
private-framework directory, computes the source hash off-thread, and prepares
one hash-bound provider at low priority. The installer also retains the
manual broad scan; it now uses a Mach-O header scanner, records provider
outcomes, and preserves a 10 GiB free-space floor by default. Hao AOT remains
separate and prewarms only images observed in Hao's JIT-use records.

Failed provider attempts are now retryable: the worker records a fingerprint
of NullMoth source, LLVM tool identities, Hao bridge, the embedded runtime when
present, and compiler file identity, plus a backoff timestamp. It does not
execute the selected compiler just to compute that fingerprint, so an ARM-only
Xcode tool is not accidentally launched by the native LaunchAgent. A changed
translator, runtime, or bridge invalidates the old failure immediately;
unchanged failures are retried after the configured backoff. A provider is
skipped only when both provider binaries, the translated
dependency closure, metadata format, and recorded binary hashes all validate.
Interrupted queue batches are restored on worker shutdown or the next launch,
and duplicate paths within each batch are collapsed before translation. This
prevents transient toolchain errors from permanently suppressing retries,
partial caches from being treated as ready, or queued work from being lost on
restart. Providers carrying translated Swift async or `swiftcc` entry points
are explicitly classified as unsupported and are not queued for identical
retranslation on every Xcode load; Hao keeps those images on its guest/JIT
path. Each provider now records a shared fingerprint for the NullMoth/LLVM
translator, embedded Python, Hao export bridge, and embedded `libhao.dylib`.
The launcher passes it to Hao, which declines providers built with older tools
and queues them for refresh. Thus changing the runtime/NullMoth package can
invalidate stale successful translations as well as retry prior failures.

The provider-retry change was compiled into `build/macos-26.0/libhao.dylib`
with the macOS 26 release flags; the runtime object compiled and the library
linked successfully. A temporary-cache worker smoke also confirmed that a
valid hash-bound provider with a nonzero translated Swift async count is
recorded as `unsupported` and is not translated again. Another bounded worker
smoke confirmed interrupted queue batches resume. A fixture with an older
provider fingerprint triggered a refresh attempt; its deliberately invalid
Mach-O source was rejected before translation. The shared fingerprint helper
also passed against a simulated `InstallerPayload` layout. These checks cover
provider bookkeeping, payload paths, and compilation only; they do not prove
that more NullMoth ABI forms are callable or clear the current CoreSimulator
build blocker.

A local inventory found 902 ARM-only dynamic libraries (3.14 GiB combined
source data). A trial of the first 10 MiB library reached NullMoth's LLVM shard
phase but was interrupted before validation/publication; no provider from that
trial is considered usable. All 902 images have not been translated, and broad
Swift ABI coverage remains disabled in Hao. This worker and installer wiring
still need runtime/provider validation and installation testing on the second
Mac before a new alpha release.

The current release build was run against the host's `x86_64h` dyld cache
(`196F330150DA380B8364BE52D4538D1B`) and correctly stopped at the ABI-table
gate: all 16 cache-bound tables in `generated.lock` are still stamped for
other cache UUIDs (`262FA161F25B34F2B18BC7ED4369D620` and
`954AA5DE1C5D3D479921AF7AF681D333`). A successful `make` is only a source
compile; it does not make this runtime releaseable. The old installer preview
archive was therefore not repackaged as a new release.

The `HaoStress` fixture successfully built through `scripts/xcodebuild-hao.sh` for both the iOS device and iOS Simulator SDK. The successful commands compiled SwiftUI `@State` macros, eight Swift worker files, Objective-C++, generated asset symbols and the asset catalog, then linked and validated each app. These were SDK builds; the Simulator runtime was not launched. Release/archive signing, PyManager's production scheme and general third-party project compatibility are not established.

NullMoth v5 providers have passed narrow isolated checks, including a C provider and a CoreSVG provider in the ARM guest. A Swift-heavy IconComposerFoundation provider crashed `ictool`; the provider was subsequently rejected by validation and the tested `ictool --help` invocation succeeded through Hao JIT. This does not establish full Icon Composer or general developer-tool functionality. See [diagnostic evidence](DIAGNOSTICS.md#xcode-27-build-and-tool-smoke-tests).

## Host cache UUID fallback

The embedder can select either an `x86_64` or `x86_64h` native dyld cache and
regenerate Xcode linker skeletons for it. The source-built runtime also
contains cache-derived ABI tables; those currently target a different OS/cache
identity, so the build gate correctly stops before producing an incompatible
runtime. A release supporting the reporter's x86_64-only cache still requires
matching ABI tables and validation on that cache. See [the cache mismatch
runbook](DIAGNOSTICS.md#host-dyld-cache-uuid-mismatch) and [issue
evidence](EXPERIMENT-LOG.md#x86_64-only-host-cache-fallback).

## Next acceptance steps

1. Complete USB installation and launch testing on the second Intel Mac; record exact OS, Xcode, installer build and first failed command if any.
2. Verify GUI Terminal handoff, admin authorization, resume behavior and creation/use of the Applications launcher.
3. Have the issue reporter test the x86_64-only cache path; record generated skeleton coverage and embed outcome without collecting private credentials or raw personal data.
4. Keep Settings and simulator results marked unresolved until repeatable acceptance passes.
5. Keep simulator support and Settings stability marked unresolved; neither was covered by the second-Mac installer success.

## Runtime regression fix and current build smoke (2026-12-12)

The selector slot-pool regression in `source/hao-runtime/src/dsc.c` is fixed:
`mprotect` now uses the cache's slid address through `at(pool[k].page)`.
Previously, `pool_alloc` mapped the slot page successfully but attempted to
change protection at its unslid address, so selector code patches fell back
as unpatched. The focused `tests/host/dscselhoist.sh` now passes all 1,377
checks. The current rebuilt runtime is x86_64 UUID
`049CDE1A-9EAF-3B95-8877-D1D39776C522`.

Fresh unsigned SDK smoke builds of the simple `SmokeMac` and `SmokeIOS`
Objective-C fixtures succeeded through the isolated Hao CLI after the initial
compiler/module caches warmed. A direct native Swift value-walk fixture also
passed. These do not validate SwiftUI macro expansion or asset processing.

The historical ChemSplash iOS asset compile still failed. `actool`/`ibtoold` exited
with signal 6 after Hao refuses an indirect target at `0x1a2c22954` as
non-executable host memory; the same path also reports an invalid
CoreSimulatorService XPC connection. `simdiskimaged` can be started again,
but Xcode 27.2 still reports host CoreSimulator 1051.54 older than its required
1174.21. The SwiftUI `@State` smoke also remains unverified: the nested
`swift-plugin-server` cannot open its own executable under the tested CLI
launch context (`Operation not permitted`), so `SwiftUIMacros.StateMacro`
returned a malformed response in that isolated CLI context. The newer iOS
device-SDK fixture result is recorded in the 2026-12-12 follow-up in
[`DIAGNOSTICS.md`](DIAGNOSTICS.md#follow-up-on-the-current-source-built-runtime-2026-12-12).
The focused Foundation indirect-result fixture now passes, but the bounded
GeoDataConverter probe still timed out while CoreSimulator was unavailable.
No full real-app macOS build, archive or release build is claimed. Keep the
candidate runtime unpublished until cache-bound ABI tables are regenerated
and the real-project build completes.

## Follow-up: MacPro6,1 AMFI launch failure and bounded rebuilds (2026-12-12)

The beta2 MacPro6,1 report confirms that host-cache selection and local
skeleton generation now work there: 307 skeletons were generated and the
embedding phase completed. The remaining reported failure is at process exec:
AMFI kills the ad-hoc x86_64 `Xcode` stub because restricted Apple entitlements
were copied from the original ARM signature.

The source embedder's `--public-entitlements-only` policy is wired into the
main Xcode, image-set and helper embedding path. It drops Apple-private,
application identity, and temporary-exception entitlements; keeps only the
public security set needed by the stub; and preserves library validation for
the Xcode main executable. The installer-app build now runs the entitlement
fixture against its exact bundled embedder and support modules before sealing
the app. A local ad-hoc preview app was rebuilt and its deep signature
verification passed. AMFI acceptance on the reporter's OCLP MacPro6,1 is still
pending; this host cannot substitute for that test.

The exact release-flag runtime source also compiles. Its local diagnostic
candidate is x86_64 UUID `91DE1E94-5463-3C81-92DB-576F6098DB5C`, SHA-256
`64ee37e59f79891746b378fbb302e89b115c859d95b2c0c76801e688b815b6b4`.
The Foundation dictionary-iterator indirect-result fixture passes, and the
selector-hoisting regression suite passes 1,377 checks. The host test runner
was made macOS-portable by replacing its GNU-only `timeout` dependency with a
bounded Python subprocess wait.

Bounded generic iOS-device and macOS `xcodebuild` attempts did not reach a
target compile. The initial attempts reported host CoreSimulator `1051.54`
older than Xcode 27.2's required `1174.21`, followed by unavailable service
connections. The user then restored the original Xcode 27 host frameworks
(1174.21). A retry still failed before target compilation: `CoreSimulatorService`
was not running and `simdiskimaged` could not start. A non-privileged
`launchctl kickstart -k system/com.apple.CoreSimulator.simdiskimaged` briefly
created an `xpcproxy`, but launchd then reported `spawn scheduled` and exit 78
(`EX_CONFIG`); Xcode continued to report refused CoreSimulator XPC connections.
The macOS fixture build also stopped in the same service initialization. These
are failed/stopped attempts, not passing builds. The iOS attempt additionally
logged unresolved `DVTCoreDeviceCore` Swift imports in the earlier run. A
control run with the older locally retained runtime and isolated Xcode reached
`actool --print-asset-tag-combinations` but stalled on the earlier host-service
mismatch. The recorded `HaoStress` build with the source-built runtime did pass
earlier; the latest restore-state attempts do not reproduce it and show that
the current host service configuration is not stable enough to claim builds
always work.
The current service failure needs recovery/diagnosis before further meaningful
project-build tests. The release gate was rerun against the native x86_64h cache
and again found 16 stale cache-bound ABI tables, so do not publish this
diagnostic runtime until those tables and real iOS/macOS project builds pass.

## Bounded build follow-up (2026-12-12)

An isolated iOS `HaoStress` Debug build was retried with asset catalogs excluded
and a bounded process group. It reached `SwiftGeneratePch`, `SwiftCompile`, and
`SwiftEmitModule`, but did not complete before 65 seconds; a DerivedData retry
stopped at the same Swift compile stage after 75 seconds. Logs still show
CoreSimulatorService connection refused and `simdiskimaged` not registered.
This is progress past the earlier asset-catalog block, but it does not isolate
whether the remaining wait is in Swift compilation, the nested plugin-server
launch, or simulator service initialization.

An earlier direct compiler probe was invalid because its test Hao CLI loaded a
different `libhao.dylib` from the isolated Xcode copy. `scripts/xcodebuild-hao.sh`
now checks the CLI's paired runtime SHA-256 against Xcode's embedded runtime
and stops before launching on a mismatch. A matching-runtime Xcode build still
timed out as described above; the mismatch guard prevents future invalid probes
from being mistaken for runtime results. Direct compiler invocation itself
aborts in the tested CLI context, so it is not evidence that the Xcode GUI/HaoExec
build path fails.

No source or real-app build completed in this follow-up. The previously
recorded GeoDataConverter and iOS fixture passes remain historical, while the
current host service state and the cache-derived ABI table mismatch still
block a release claim. Keep the GitHub runtime asset unchanged.

## Matching payload control (2026-12-12)

The installed Xcode 27.2 and selected Hao CLI use the same embedded runtime
hash; `xcodebuild -version`, `swiftc --version`, Clang preprocessing, and a
plain Swift function compile completed. A no-assets iOS fixture reached
SwiftUI `@State` compilation but exceeded its 55-second bound. A plain Swift
entry-point fixture with an explicit generic iOS destination entered
`SwiftCompile` but did not complete within 55 seconds. Native x86_64
`xcodebuild` and `swiftc` controls produced allocator abort reports in
`hao_native_call` while loading guest images. This narrows the current block
to the translated compiler/image-load path but does not establish a successful
build. The CLI wrapper now supplies a generic destination for SDK `build` and
`archive` commands when none is specified, avoiding automatic simulator
selection; a retry still stopped before source compilation. The detailed
observations are in [DIAGNOSTICS.md](DIAGNOSTICS.md).

## Direct Swift compiler probe (2026-12-12)

A matched-runtime standalone `swiftc` smoke test targeting iOS 27.0 with the
iPhoneOS 27.2 SDK emitted a basic Swift object file successfully. A small
SwiftUI `@State` compile did not finish in a bounded 40-second run. A matched
generic-device Xcode fixture run then completed project resolution and
`actool` queries but did not reach source compilation before it was stopped;
its audit logs report unresolved `Optional<Task>` and `Optional<Data>` bridge
representations. Basic iOS object generation is therefore demonstrated, but
SwiftUI and full Xcode project builds remain blocked and unverified.

Current launchd diagnostics show `simdiskimaged` repeatedly failing to spawn
with `EX_CONFIG` because the system CoreSimulator executable is arm64e-only on
the Intel host. Generic iOS and macOS fixture runs both stopped during Xcode
destination discovery, including a run with the older isolated Hao runtime.
The direct SwiftUI compiler probe separately failed to start its external
macro server under this CLI context (`sandbox-exec: Operation not permitted`),
so installed HaoExec GUI behavior remains untested. The wrapper now reports
the host-service mismatch before starting `xcodebuild`; no system files or
services were modified. See [DIAGNOSTICS.md](DIAGNOSTICS.md).

A no-macro iOS SwiftUI `View` imported SwiftUI and emitted an arm64 object file
through the matched Hao CLI. The `@State` variant also emitted an arm64 object
when the compiler was explicitly passed `-Xfrontend -disable-sandbox`; without
it, sandboxed macro-server launch failed in this CLI context. The build wrapper
now offers `INTEL_HAO_DISABLE_SWIFT_PLUGIN_SANDBOX=YES` as an opt-in for
trusted `build`/`archive` commands, and a mock verified the arguments. It is
not enabled by default, and the installed GUI launcher path is not yet tested
with this option. A subsequent macOS SwiftUI macro compile with a warm module
cache emitted an x86_64 object successfully. NullMoth produced isolated providers for both platform
copies of `libSwiftUIMacros`, but each reports 412 `swiftcc` wrappers and Hao's
runtime gate rejects them because that Swift ABI is not enabled. They remain
under `.work` and are not installed. A direct compiler smoke test emitted a
basic x86_64 macOS object; these compiler smokes are not full app builds.

Never commit Apple software, private signing material, dyld caches, simulator runtimes, credentials, raw crash reports or unredacted user logs.

A hash-scoped NullMoth/SwiftUI experiment in a disposable Hao source/build
allowed only the two known `libSwiftUIMacros` hashes despite their translated
`swiftcc` wrappers. The direct iOS compiler run timed out at 45 seconds with
no object or diagnostics. The production ABI gate was left unchanged; these
providers are not safe to ship based on export-trie coverage alone.

Hao's host unit suite was made usable without Homebrew's `timeout` utility and
without trying to execute arm64 fixture binaries on Intel. The Makefile builds
both fixture architectures and defaults execution to the current host; an
optional `SWIFT_FRONTEND_FLAGS` accommodates restricted macro-server
environments without changing normal compiler flags. The x86_64-host unit run
completed with exit 0. Full Xcode project builds still require the local
CoreSimulator host service to start successfully.

The integrated Hao runtime also compiled and linked with the installer's
Xcode 27/Tahoe flags. Its CLI, runtime library and embedding stub are x86_64;
the CLI and runtime library pass strict ad-hoc signature checks and the CLI
starts natively. This does not open the release gate: generated ABI tables
still name other dyld-cache UUIDs, and full Xcode project builds have not
completed on the current host.

The `catalog-gate` target was also made portable by replacing its hard-coded
`python3.14` dependency with `PYTHON` (default `python3`). The target now runs
on this host and confirms the 26.7.4 x86_64h cache has UUID
`196F330150DA380B8364BE52D4538D1B`, 2,868 prespecialized entries, no Optional
witness failures, and 16 stale cache-bound generated inputs. The cache-derived
tables remain unchanged; runtime release is still blocked pending correct
regeneration and validation.

## Bounded project-build retry (2026-12-12)

Using the matching isolated Xcode/Hao pair from the prior experiment,
`xcodebuild -list` succeeded for the real `BigTIFFViewer-iOS` project. A
generic iOS 27.2 device build was then limited to 90 seconds and stopped while
Xcode queried `ibtool --version`; it did not reach target compilation. A
separate retry of the minimal `HaoStress` iOS fixture reached
`actool --print-asset-tag-combinations` and was stopped at its 60-second
limit. Both runs reported that CoreSimulatorService was unavailable because
the host `simdiskimaged` is arm64e-only and launchd reports `EX_CONFIG`.
This establishes project discovery but not an end-to-end app build. No system
frameworks or installed Xcode files were changed.

A bounded real `BigTIFFViewer` macOS Debug build showed the same host-service
failure and stalled at `actool --version`; it was stopped at 60 seconds. The
macOS project therefore also has no pass on this host. Reinstalling the local
Intel-capable simulator host frameworks is the next required system-level
step; it must be run with administrator privileges by the user.

## Simulator host reactivation (2026-12-12)

The user reinstalled the Xcode 26.5 Intel-capable host frameworks from the
local System Resources package. `simdiskimaged` now starts as a universal
`x86_64 arm64e` executable. The iOS build still stalls at `actool`'s asset-tag
query. Xcode reports CoreSimulator framework version 1051.54 versus the
registered `SimLaunchHost-x86` job version 1174.21 and cannot remove that
user-domain job (`Operation not permitted`). The job is still registered
under `user/501`; a privileged job reset is now needed before another build
can determine whether the version mismatch was the remaining simulator-host
blocker. No attempt was made to force that reset from the agent session.

## JavaScriptCore JIT fallback probe (2026-12-12)

The actool smoke harness was run with Apple's documented
`JavaScriptCoreUseJIT=0` environment option. On the isolated matching Xcode
27.2/Hao bundle, both `actool --version --output-format xml1` and
`actool --print-asset-tag-combinations` against the real BigTIFFViewer iOS
asset catalog completed successfully within 60 seconds. This is consistent
with the earlier `ibtoold` refusal of an address in anonymous executable
memory while WebKit/JavaScriptCore was loaded. The direct iOS asset compile
still timed out at 60 seconds and logged CoreSimulatorService connection loss,
so this proves the metadata probes only; it is not a successful Assets.car or
project build. The Hao launch-agent configuration now sets this JSC fallback
by default, with `INTEL_HAO_JSC_USE_JIT=1` available for an A/B comparison.
Simulator service reset and the stale cache tables remain separate blockers.

A follow-up generic iOS build with JSC JIT disabled still stopped at
`actool` probes and did not compile the target; CoreSimulatorService again
lost its XPC connection. `actool` metadata results are not equivalent to a
completed asset compilation. The standalone smoke harness completed the real
BigTIFFViewer asset-tag query with JSC JIT disabled, although a later
`actool --version` retry again hit the broken simulator-service path. Treat
the version-query pass as non-repeatable pending the privileged stale-job
reset; retain the tag-query result as a targeted pass only.

## Scoped JavaScriptCore fallback update (2026-12-12)

The global `JavaScriptCoreUseJIT=0` environment override has been removed from
Xcode's launch environment. Hao's current source-built runtime applies the
interpreter fallback only when starting translated `actool` or `ibtoold`;
all other Xcode processes retain their normal JSC JIT behavior. The runtime
build completed and its verbose log confirmed the policy was applied to both
the actool process and the ibtoold worker. The isolated rerun still timed out
at actool version/tag queries within 40 seconds, so this is a targeted runtime
change, not a build pass. CoreSimulator's on-disk framework (1051.54) and the
registered SimLaunchHost job (1174.21) remain mismatched. The release cache
table gate is also still closed.

## CoreSimulator reset and current tool probes (2026-12-12)

After the user booted out `SimLaunchHost-x86` and restarted `simdiskimaged`, a
native Xcode 26.5 control succeeded:
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl list runtimes`
listed iOS 26.5. This confirms the native Intel simulator host responds after
the reset.

The isolated Xcode 27.2 candidate was tested with the scoped JSC fallback and
the current Hao runtime. `xcodebuild -version`, all three `altool` probes,
`actool --version`, `actool --print-asset-tag-combinations` against the real
BigTIFFViewer catalog, `ibtool --version`, a direct iOS asset compile (with a
verified `Assets.car`), and a direct storyboard compile completed. The
un-injected `actool` control probes exited with `-6`; these controls do not
show that the native fallback works and are recorded as failures outside
Hao's configured environment.

A minimal full macOS `xcodebuild` fixture did not reach build phases before
its 180-second bound. Its log reports that the installed CoreSimulator
1051.54.0 is older than Xcode 27.2's required 1174.21.0, disables simulator
device support, and also records unresolved imports from the Xcode-bundled
`DVTCoreDeviceCore`. A generic iOS device build was started against the same
candidate, but was stopped before completion after it remained at the same
service/version initialization stage. These runs do not establish full app
build success. Direct asset and storyboard compiles are narrower passes.

The probes ran only against `.work/ibtool-candidate.qlBjeI/Xcode.app`; the
installed Xcode bundles and system frameworks were not modified by these
tests. Runtime release is still blocked by stale cache-bound ABI tables and
the unverified full-build path.

### Host framework API mismatch (2026-12-12)

Inspection of the Xcode 27.2 `DVTCoreDeviceCore` load diagnostics identified
an additional incompatibility caused by the locally installed Xcode 26.5 host
framework set. `DVTCoreDeviceCore` links against CoreDevice version 651.32,
while the active system CoreDevice is 518.31. The Xcode 27.2
`XcodeSystemResources.pkg` contains CoreDevice 651.32 and CoreDeviceUtilities
with the imported `InstalledAppsRequestParams` accessors, but those package
framework binaries are arm64e-only. The active 26.5 x86_64
CoreDeviceUtilities does not export those accessors. This matches Hao's
unresolved-import lines seen during Xcode 27 build-service startup.

This establishes two separate host-framework mismatches: CoreSimulator
1051.54 versus 1174.21, and CoreDevice 518.31 versus 651.32. The 26.5 host
framework substitution makes native Intel services startable, but it does not
provide the APIs expected by Xcode 27. The Xcode 27 system package has the
needed newer APIs but no Intel slice. An opt-in Hao guest-framework overlay
prototype now compiles and, in an isolated Xcode candidate, loaded the matching
Xcode 27 CoreDevice, CoreDeviceUtilities, ROCKit, and CoreSimulator helper
images from the extracted System Resources payload. No unresolved-import line
appeared for the previously missing CoreDeviceUtilities accessors in that
probe. This is partial loader evidence, not a successful build: Xcode still
failed to connect to the system CoreSimulatorService because the running host
service is 1051.54 while Xcode expects 1174.21, and the bounded project-list
probe did not complete. The overlay is not enabled by the launcher or
installer; do not treat it as a user-facing fix or release feature yet.
`scripts/xcodebuild-hao.sh` prints both version mismatches before launching
xcodebuild so logs show the concrete compatibility blocker rather than only
a generic timeout.

A follow-up isolated iOS asset-compile probe with the overlay root configured
also timed out at 60 seconds without producing `Assets.car`. That process did
not request any `/Library/Developer/PrivateFrameworks` image, so it did not
exercise the overlay; it does show the overlay alone does not unblock this
asset-build path. The earlier project-list probe loaded the newer CoreDevice
and CoreSimulator helper images, but ended before project discovery completed
because the live CoreSimulatorService remained at 1051.54. Neither probe is a
passing app build.

A bounded NullMoth provider experiment used the Xcode 27.2 package's
arm64e-only `CoreDeviceUtilities` as input and a temporary cache. xlat2
analyzed 21,512 functions and reported 782 `swiftcc` plus 16 Swift async
(`swifttailcc`) entries. Hao's provider loader explicitly rejects providers
with either count until those ABIs are supported. The 150-second experiment
was stopped while translating; it produced no published provider and wrote
no cache into the user profile. This rules out simply enabling the existing
provider path for the full framework. A narrower symbol-level guest/JIT
binding or a bridge for the exact imported APIs still needs implementation
and real Xcode build validation.

## SDK build focus: simulator boot is not the requirement (2026-12-12)

The requested target is SDK compilation for iOS devices and macOS; no simulator
runtime was booted in these probes. Two bounded builds were run against the
isolated Xcode 27.2 candidate with signing disabled:

* `HaoStress`, `-sdk iphoneos -destination generic/platform=iOS`, timed out at
  120 seconds before target compilation. The log is
  `.work/build-focus-ios-device-host.log`.
* The minimal `MinimalIBProbe` macOS app (`ARCHS=x86_64`) timed out at 90
  seconds before target build phases. The log is
  `.work/build-focus-macos-host.log`.

Both probes report the active host CoreSimulator 1051.54 versus Xcode 27.2's
1174.21 expectation, and host CoreDevice 518.31 versus Xcode's 651.32. The
generic iOS-device invocation still initializes CoreSimulator discovery even
though its destination is a physical-device SDK target; Xcode reports that
simulator device discovery is disabled after the version mismatch. Separately,
Hao reports unresolved CoreDevice 651.32 Swift imports from
`DVTCoreDeviceCore`. These failures happen before app source, asset, or link
phases, so they do not establish an `actool`, `ibtoold`, SwiftUI, or project
source failure. They also mean neither SDK build currently passes.

The experimental guest framework overlay was rejected as a build fix. In an
isolated candidate it loaded Xcode 27 guest CoreDevice-family images, but did
not resolve all required imports and registered duplicate CoreDevice
Objective-C/Swift classes alongside the host copies. The iOS build still
stalled before target compilation. Do not enable this overlay in the launcher,
installer, or release runtime: duplicate class registration and unresolved
imports make it unsafe, and it has no successful build evidence.

Current build blocker is therefore host toolchain initialization/compatibility,
not simulator runtime availability as a product requirement. A passing build
needs a safe way for translated Xcode 27 tooling to use compatible CoreDevice
APIs and finish its CoreSimulator service discovery on an Intel host, or a
verified supported path that avoids those service initializations. No system
frameworks, installed Xcode bundles, or launchd services were changed by these
bounded probes.

To separate the Swift compiler from Xcode's build orchestration, the matching
Hao CLI/runtime directly invoked Xcode 27.2 `swiftc` on a minimal Foundation
source file. `-typecheck` passed for both `arm64-apple-ios27.2` using the
iPhoneOS SDK and `x86_64-apple-macosx26.0` using the macOS SDK (with module
caches placed under `.work`). This confirms those SDKs and the basic translated
Swift frontend can compile/type-check. It does not validate SwiftUI macro
plugins, asset catalogs, linking, signing, or a full Xcode project build.

### Follow-up: bounded build-only probes (2026-12-12)

Using the current source-built Hao runtime (matching the isolated Xcode 27.2
bundle by SHA-256), a direct generic `iphoneos` build reached Xcode's
`ExecuteExternalTool actool --print-asset-tag-combinations` phase but did not
advance to app target compilation within 90 seconds. No simulator was booted.
Before that point, Hao reported unresolved Xcode 27 CoreDevice 651.32 Swift
imports against the active host CoreDevice 518.31, and Xcode disabled
simulator device discovery because the active CoreSimulator is 1051.54 while
this Xcode expects 1174.21. This confirms that the current blocker is Xcode's
build-service/tool initialization on the Intel host, not simulator boot.

A bounded Xcode 26.5 orchestrator attempt against the shadow iOS 27 SDK and a
hand-generated minimal project crashed while recursively reading that
project's scheme action; that project is not a valid comparison and no result
is claimed from it. The earlier separate Xcode 26.5 macOS probe remains a
passing diagnostic for Objective-C, storyboard, and asset compilation against
the shadow macOS 27 SDK. It is not a supported installer route and is not
evidence that the Xcode 27 build path is fixed.

A fresh direct SwiftUI macro type-check through the current Hao CLI with the
plugin sandbox disabled was stopped at 75 seconds while `swift-frontend` was
still consuming CPU; it produced no diagnostics or result. Basic iOS/macOS
Swift type-check probes recorded above still pass, but SwiftUI and complete
application builds remain unverified in this run. No installed Xcode,
system frameworks, or launchd services were changed.

### Framework preload follow-up (2026-12-12)

An opt-in preload of the four Xcode 27 System Resources private frameworks
was attempted in an isolated runtime and then removed. Its log did not contain
the expected preload marker, so use of the temporary overlay is unverified.
`DVTCoreDeviceCore` still reported eight unresolved imports from the `CoreDevice`
install name. Static export inspection found that some expected names do not
appear as exports from that package image. The minimal macOS project build did
not reach a verified compile/link result, and host CoreSimulator version
discovery remains an initialization error even though simulator boot is not a
build requirement. No build is claimed as fixed by this experiment. Details are in
[`DIAGNOSTICS.md`](DIAGNOSTICS.md#xcode-27-framework-preload-check-2026-12-12).

A fresh generic `iphoneos` `HaoStress` build with the isolated source runtime
also timed out before app compilation. Xcode still initialized
`IDESimulatorFoundation` and failed its CoreSimulator XPC connection, despite
using a generic device-SDK destination and never booting a Simulator. The
current build blocker is therefore Xcode's host-service discovery during build
setup. See the latest iOS recheck in `DIAGNOSTICS.md` and its saved log at
`/private/tmp/intel-hao-ios-recheck-20261212/build.log`.

Reusing the exact historical `iosbuild-alpha17` runtime archive and starting
Xcode through its paired Hao CLI reproduced the same CoreDevice/CoreSimulator
pre-build failures. That earlier iOS fixture pass therefore does not repeat
under the current host service/framework state, and the failure is not isolated
to the newer local runtime. The reproduction log is at
`/private/tmp/intel-hao-ios-alpha17-runtime-retest-20261212/build.log`.

### Historical runtime rebuild probe (2026-12-13)

The upstream Hao checkout was refreshed and inspected. It is at the same
upstream commit already pinned by this repository, and it does not include the
private generators needed to regenerate Hao's cache-derived ABI tables. Its
generated inputs still describe macOS 27.2.1 / build 26B131, not this host's
macOS 26.7.4 / build 25G424 cache. A new source build of `libhao.dylib`
completed, and a small ARM64 guest probe launched under it, but the probe
printed the table/host mismatch. These results validate neither general Xcode
stability nor application builds.

For diagnosis only, the historical no-cache-gate packaging flow was reproduced
with the current source, exact Xcode 27.2 skeleton inputs, and 305 retained
skeleton pairs. The resulting archive is
`.work/beta3-historical-table-probe/hao-runtime-diagnostic-legacy-tables3.tar.gz`.
Its manifest explicitly marks `compatible_with_host_cache: false` and
`release_eligible: false`; its ABI tables remain locked to build 26B131 while
the host cache UUID is `196F330150DA380B8364BE52D4538D1B` on build 25G424. The
archive passed a tar readability check and its recorded SHA-256 is
`f6f06152561b52b293a46b5e26632737face40a7cf0e822f823c3bae077cbaac`. This is
not a release candidate and must not replace the strict release-gated runtime.

The historical flow can rebuild the runtime package, but it does not recreate
the ABI table data. A compatible production runtime still requires the
corresponding generator/source inputs and a full validation against each
supported cache family, including plain x86_64 hosts without x86_64h.

Upstream generator-source search (2026-12-13): the `hao-patcher` release
reproduction guide states that the Swift typed-boundary table generator is
not public; it only documents rebuilding `libhao` from the already committed
`.inc` tables. The current public `hao-runtime` architecture guide likewise
says generated table generators are absent. Local Hao Runtime history contains
commits that add or update generated table outputs, but no generator source;
the checked `hao-patcher` checkout also has no generator for these table
files. So there is no upstream tool to fetch and run for the 25G424 cache.
Reimplementing these formats would require independent per-table derivation
and validation against the exact arm64e and x86_64 caches; changing a lock,
stamp, or UUID alone is not generation. Sources: [hao-patcher reproduction
guide](https://github.com/lythka/hao-patcher/blob/main/docs/reproduce.md) and
[hao-runtime architecture](https://github.com/lythka/hao-runtime/blob/main/docs/architecture.md).

The earlier Alpha 17 fixture run is useful as a bounded compatibility baseline:
its archived runtime (`libhao.dylib` SHA-256
`20aa759da805832133647b05449f2221713d6243cd93666eba12d0cd12dc3022`) built
the `HaoStress` iOS device and Simulator SDK targets on this 25G424 host at the
time. It did **not** contain a 25G424-specific table set. Comparing its
`generated.lock` with the current source shows that all 15 cache-bound entries
already named the 26B131-era cache UUIDs; current source adds
`enumabi_gen.inc` as a sixteenth cache-bound entry, also for 26B131. Therefore
the old passing builds show that this particular fixture exercised a working
subset of the old runtime paths; they do not prove that the old or current
tables match the host cache or safely cover other projects. A later exact
Alpha 17 runtime retest timed out during CoreSimulator/CoreDevice
initialization, so that old pass is not currently reproducible. Reuse it only
as a diagnostic baseline, never as evidence to relabel stale tables as
25G424-generated.

The host's native cache was then checked directly with Hao's `hao_catalog_gate`
using `/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_x86_64h`.
It identifies UUID `196F330150DA380B8364BE52D4538D1B` and finds 2,868
prespecialized metadata entries. Gate 1 passes (no incompatible Optional
witnesses); gate 2 reports 534 value types on the slower safe path; gate 3
fails because all 16 cache-derived tables/contracts are tied to other cache
UUIDs (principally 262FA161…, 954AA5DE…, 7C4BC5CB…, and B3C88154…). This
confirms the precise missing input: regeneration of those cache-bound tables
for this host, not a missing ARM guest cache or an incomplete Xcode skeleton.
The current host has an x86_64h cache; a plain x86_64-only host will need its
own matching table set and gate pass before the same runtime can be released.
The normal `scripts/build-hao-release.sh` path was also run with this host and
the pinned Xcode 27.2 bundle; it exits 65 at this gate before compiling or
staging a release. This existing fail-closed behavior is working as intended.

### Native Xcode 26 linker fallback probe (2026-12-13)

The current embedded Hao payload is not safe for Xcode 27's linker on this
host. A direct `hao --allow-unsigned -- <Xcode 27 ld> -v` attempt reports that
its generated tables target macOS 27.2.1 / build 26B131 while the host is
25G424, then aborts while loading the linker's `libLTO.dylib` (51,372 function
pointer slots). The crash report shows an allocator abort through Hao's native
call path. Running Xcode 27 `clang` directly or through this Hao executable
also aborts in the same allocator path before it can compile. This confirms
that simply omitting `-lto_library` in the X299 non-LTO wrapper does not avoid
the current failure: the Xcode 27 linker still loads `libLTO` during startup.

A bounded, non-product fallback was tested without touching either installed
Xcode bundle. An APFS clone of the Xcode 27 SDK was made under `.work`; only
its text-based stub (`.tbd`) files were edited to remove the newly introduced
`arm64e.x1` target labels, which Xcode 26.5's TAPI linker does not recognize.
Using Xcode 26.5's native Clang/linker with that isolated SDK clone:

- An Xcode project build of the X299 CProbe succeeded in 6 seconds, produced
  an x86_64 executable, and the executable printed `Xcode 27.2 Intel test: 54`.
- A direct iOS 27 SDK compile and link succeeded and produced an arm64 iOS
  executable. It was not run on this Intel host.
- A real ChemSplash macOS project reached asset catalog compilation, but the
  Xcode 26.5 build system then failed because it could not resolve canonical
  SDK name `macosx27.2`.
- A real ChemSplash iOS project reached storyboard/asset processing but the
  Xcode 26.5 Interface Builder reported `iOS 26.5 Platform Not Installed`;
  CoreSimulator discovery also failed. It did not complete an app build.

This establishes a narrow developer diagnostic for compiling/linking against
some Xcode 27 SDK inputs with native Intel tools. It is not a general Xcode 27
build solution, does not use Hao for the compiler/linker, and is not suitable
for packaging in the installer. Full macOS/iOS app builds, SwiftUI, asset
catalog completion, signing, and the Xcode 27 translated toolchain remain
unresolved. Probe logs and SDK clones are confined to ignored `.work/`.

### Swift binding lock-order and tool startup follow-up (2026-12-14)

The sampled `xcodebuild` hang showed two queues blocking through Hao's Swift
call-map path. The sampled main path entered `hao_swiftcall_bind` while loading
an Xcode plug-in; another queue re-entered `bundle_open`/`bundle_sym` during
Swift symbol resolution. `swiftcall.c` previously held its global table mutex
while calling `dlopen`/`dlsym`, which can re-enter Hao's loader and invert the
loader/table lock order. Swift row resolution now runs outside that mutex,
candidate row pointers are snapshotted while locked, each row has an atomic
single-resolver guard, and fork-child recovery clears unpublished resolver
claims. The diagnostic runtime rebuilt successfully with the Xcode-specific
compile flags.

The private framework overlay was retested with its correct root
(`/private/tmp/hao-mixed-framework-overlay`). Hao selected the Xcode 27
CoreDevice 651.32 and CoreDeviceUtilities overlay images before dependency
resolution; the former unresolved CoreDevice import diagnostics disappeared.
That confirms overlay precedence and symbol selection, not that those host
services are runnable or compatible with the host's older CoreSimulator.

After the lock-order change, the minimal macOS project replay advanced through
plug-in/framework loading and external tool discovery, but did not reach a
compile phase within 90 seconds. A direct `ibtool --version` also stayed in
first-use initialization for 45 seconds and was stopped. Its log shows many
ARM system frameworks being lazily mapped; the previous repeated wait on the
Swift table mutex was not reproduced in the available sample. A Foundation
Swift indirect-result regression test initially stalled during tool startup,
but the focused `guest/foundation-dictiter` test subsequently passed with the
rebuilt runtime. The native x86_64 and arm64e-under-Hao executions produced
byte-identical output for `NSDictionary.Iterator.next()`'s indirect optional
tuple result; it completed in 91 seconds. This validates that focused ABI
path, not full SwiftUI behavior. The lock fix has targeted regression coverage,
but the end-to-end storyboard app build remains incomplete.

The same logs continue to report Xcode 27's CoreSimulator 1174.21 expectation
against host 1051.54, an unloaded `simdiskimaged` launchd job, and stale
format-version-8 AOT entries where the rebuilt runtime expects version 10.
Separately, all cache-derived ABI tables remain pinned to 26B131 while the
current host is 25G424. The runtime package remains release-ineligible until
the required table/cache inputs are regenerated and validated. No installed
Xcode, system framework, launchd job, GitHub asset, or release was changed.

### Minimal macOS build without Interface Builder (2026-12-14)

To isolate the `ibtool` startup path, the same staged macOS probe was copied to
an ignored `.work` project with its storyboard resource removed and a trivial
Objective-C entry point. The diagnostic runtime completed the generic
`xcodebuild` successfully: `CompileC`, link, app validation, and
`** BUILD SUCCEEDED **`. CoreSimulator still logged the 1051.54 versus 1174.21
version warning and the unloaded `simdiskimaged` job, but neither prevented
this no-Interface-Builder macOS build. This confirms the revised runtime can
complete at least this narrow Xcode build-system/compiler/linker path. It does
not establish SwiftUI, storyboard, asset catalog, iOS, or production-project
success.

A corresponding storyboard replay passed Xcode's `ibtool --version` probe and
entered `CompileStoryboard`; `ibtoold` then lazily mapped additional system
frameworks through VFX. A 120-second run produced the storyboard's two `.nib`
files and `Info.plist`, reached `LinkStoryboards`, and then timed out while a
separate `ibtoold` process continued lazy framework mapping. Replaying the same
DerivedData incrementally still spent its 120-second bound starting `ibtoold`
and loading Xcode's `libclang.dylib` (166,075 function-pointer slots), without
reaching a final result. There is no new unresolved CoreDevice import message.
This shows real progress through storyboard compilation, but the complete
storyboard app build remains unverified. Logs:
`/private/tmp/hao-minimal-noib-build.log`,
`/private/tmp/hao-minimal-storyboard-lockfix-180.log`,
`/private/tmp/hao-minimal-storyboard-link-retry.log`, and
`/private/tmp/hao-minimal-storyboard-incremental-retry.log`. The final
diagnostic-runtime replay is `/private/tmp/hao-minimal-storyboard-final-diagnostic-runtime.log`;
it compiled the Objective-C source and passed the `ibtool --version` probe, but
the 120-second limit expired before `CompileStoryboard` was scheduled.

### Swift call-map regression suite (2026-12-14)

Built a separate `TEST_SWITCHES=1` diagnostic runtime in
`source/hao-runtime/build/overlay26-ts` and ran
`tests/guest/swiftcallres.sh` with Xcode 27.2's matching Swift 6.4.2 toolchain,
the 25G83 arm64e guest cache, and the isolated CoreDevice overlay. Both the
vtable and resilient-library-evolution variants passed: JIT, interpreter, and
AOT output matched the native x86_64 oracle; argument/result permutation
produced `perm 27 -5`; refused rows and the one-record audit check behaved as
expected. Result: `swiftcallres: PASS`. This is focused evidence for the Swift
call-map path only. The test build is separate from the release runtime, and
the complete storyboard, SwiftUI, asset-catalog, iOS, and real-project builds
remain unverified. A prior attempt using the stale `.work` toolchain was
invalid because it mixed Swift 6.3.3 with the 6.4.2 SDK; the test was rerun
with the installed Xcode 27.2 toolchain. No installed Xcode or published
runtime was changed.

### Xcode 27 storyboard tool isolation (2026-12-14)

An isolated APFS clone of the installed Xcode 27.2 bundle was used to keep the
installed app untouched. Its embedded Hao runtime was replaced only in the
clone with the current `overlay26` diagnostic build. With the matching Xcode
27.2 toolchain, `ibtool --version`, direct storyboard compilation, and direct
storyboard linking all returned success; the linked `.storyboardc` contains
both expected `.nib` files and `Info.plist`. This establishes that the tool can
perform these focused operations with the cloned Xcode/runtime.

The full minimal `xcodebuild` storyboard replay subsequently completed with
`** BUILD SUCCEEDED **`. The generated app contains its executable and a linked
`InterfaceBuilderProbe.storyboardc` with both expected `.nib` files and
`Info.plist`. Startup was slow: `ibtoold` lazily translated many arm64e
system/Xcode frameworks. The log still reports the CoreSimulator 1051.54
versus 1174.21 mismatch and an unloaded `simdiskimaged` job, but these did not
block this generic macOS storyboard build. This is a real, narrow successful
build test; it does not yet verify SwiftUI, asset catalogs, iOS, or production
projects. No installed Xcode, system framework, or published runtime was
changed. See `/private/tmp/hao-xcode27-storyboard-final-retry.log`,
`/private/tmp/hao-direct-storyboard-compile.log`, and
`/private/tmp/hao-direct-storyboard-link.log`.

Using the same isolated Xcode/runtime pairing, the direct macOS SwiftUI compiler
probe also passed and emitted an x86_64 executable. A separate SwiftUI view
compiled against the iOS 27 SDK as an arm64 iOS library. These verify compiler
and SDK compatibility for the small fixtures only; neither is a full Xcode
project build, simulator run, signing test, or validation of a production app.
Probe outputs and empty stderr logs are in
`/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-nqpkjzd6/`.

### Real Chem Splash iOS asset/build probe (2026-12-14)

The real Chem Splash iOS project was built as generic `iphoneos` with signing
disabled. Two bounded `xcodebuild` attempts did not complete within 180
seconds. The first reached asset-symbol/catalog processing; the second, with
asset-symbol generation disabled, stalled during Xcode's external-tool
initialization. Neither reached `SwiftCompile`; no iOS app build pass is
claimed. The logs are `/private/tmp/hao-real-ios-chemsplash-build.log`,
`/private/tmp/hao-real-ios-chemsplash-build-retry.log`, and
`/private/tmp/hao-real-ios-chemsplash-nosymbols.log`.

Standalone probes against the project's real 1024×1024 AppIcon catalog
separated the actool paths: `--print-asset-tag-combinations` passed, and the
normal iOS asset compile with `--app-icon AppIcon` produced `Assets.car` plus
the iPhone/iPad icon outputs. Adding Xcode's `--generate-swift-asset-symbols`
and related symbol-index flags made actool return 0 and emit the generated
Swift/Objective-C symbol files, but it did not emit `Assets.car`, the partial
Info.plist, or dependency file. Removing the symbol-generation flags restored
all of those compile outputs. Chem Splash source does not reference generated
asset symbols, but an end-to-end build with that setting still has not passed.
This narrows the asset failure to actool's combined symbol-generation and
catalog-compile path; the underlying Hao/runtime defect is not yet isolated.
CoreSimulator also remains unavailable on this host. No project source,
installed Xcode, system framework, or published runtime was changed.

#### Follow-up: SwiftUI fixture and Xcode-launched actool (2026-12-14)

A further bounded real Chem Splash iOS attempt combined
`ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO` with the explicit
`INTEL_HAO_DISABLE_SWIFT_PLUGIN_SANDBOX=YES` fallback. It still stalled when
Xcode's build system launched `actool --print-asset-tag-combinations`. The
standalone actool query passes against the same asset catalog, so this run
points to a difference in Xcode's external-tool startup path. It does not
establish that CoreSimulator is the cause or that disabling the plugin sandbox
fixes the asset phase.

The no-assets `HaoStress` iOS SwiftUI fixture did complete a full generic-device
SDK Xcode build with the explicit sandbox opt-in, including `@State` macro
expansion, async/task sources, Objective-C++, and arm64 linking. Without the
opt-in, the plugin server returned a malformed response for
`SwiftUIMacros.StateMacro`. This fixture pass excludes asset catalogs, signing,
Simulator, and production-app validation. Logs:
`/private/tmp/hao-demo-hstress-ios-noassets.log`,
`/private/tmp/hao-demo-hstress-ios-noassets-nosandbox.log`, and
`/private/tmp/hao-real-ios-chemsplash-fallbacks.log`.

Current assessment: storyboard-enabled generic macOS fixture builds and
asset-free iOS SwiftUI fixture builds have each succeeded in isolation. The
real Chem Splash iOS build remains blocked before Swift compilation at
Xcode-launched actool setup; this is the main unresolved build path.

#### Chem Splash macOS build follow-up (2026-12-14)

The real ChemSplash macOS project was tried in the isolated Xcode clone. With
its original asset catalog, Xcode completed `actool` catalog compilation and
thinning, then entered Swift compilation; the 150-second bound expired before
linking. An `Optional<UnsafeCurrentTask>` representation was logged as
uncertified in SWBBuildService. The accompanying `host fault` appeared as the
bounded runner terminated the process, so it is not evidence of an independent
spontaneous crash. A copied no-assets project then reached Swift explicit
module generation; an incremental attempt with explicit modules disabled
reached `SwiftCompile`, but also hit the 120-second bound before completion.
No macOS product build pass is claimed. Logs:
`/private/tmp/hao-real-macos-chemsplash-build-20261214.log`,
`/private/tmp/hao-real-macos-chemsplash-noassets-build-20261214.log`, and
`/private/tmp/hao-real-macos-chemsplash-noassets-legacy-modules-20261214.log`.
The project copy, build products, and Xcode clone are under ignored `.work/`;
the original app and installed Xcode were not changed.

A follow-up corrected the macOS test architecture: combining `-arch` with a
generic destination is rejected by Xcode, so the valid Intel probe omitted
`-destination` and passed `-arch x86_64`. It reached
`SwiftCompile normal x86_64`; an `-Onone` retry did the same. Both bounded
runs stopped at 90 seconds before the first Swift compile completed. This
confirms target architecture selection but still leaves the real app build
unverified. Logs:
`/private/tmp/hao-real-macos-chemsplash-noassets-x86_64-20261214.log` and
`/private/tmp/hao-real-macos-chemsplash-noassets-x86_64-onone-20261214.log`.

#### Reproduction of the prior HaoStress success (2026-12-14)

The full no-assets `HaoStress` iOS fixture success from 21:08 was reproduced
incrementally by reusing its existing DerivedData path. Xcode returned
`BUILD SUCCEEDED`; the existing app executable is a Mach-O arm64 iOS binary.
This incremental run reused outputs and is not a new clean build. Fresh builds
with separate DerivedData paths reached Swift compilation but exceeded 120
seconds before completion. A/B with the locally staged Beta 1 runtime stalled
at the same `actool --print-asset-tag-combinations` query as the current
runtime when the fixture retained its asset catalog. Current Xcode logs also
report CoreSimulator 1051.54.0 as older than the Xcode 1174.21.0 requirement
and `simdiskimaged` unavailable; this host condition is correlated, not proven
to be the sole cause. Logs:
`/private/tmp/hao-stress-iphoneos-incremental-known-success-20261214.log`,
`/private/tmp/hao-stress-iphoneos-old-success-repro-20261214.log`, and
`/private/tmp/hao-stress-iphoneos-beta1-ab-20261214.log`.

#### ChemSplash source-build checks (2026-12-14, continued)

A disposable copy of the real ChemSplash macOS project was built for Intel
with the asset-catalog reference removed and signing disabled. Two bounded
attempts first advanced through the Swift sources; the follow-up reused those
intermediates and returned `BUILD SUCCEEDED`. The resulting executable is a
Mach-O x86_64 binary. This establishes that the real macOS Swift sources can
compile and link through Hao with warm DerivedData, but it does not establish
a clean build or validate the app's original asset catalog. The original
asset-enabled attempt had completed `actool` compilation/thinning before
timing out in Swift compilation. Logs:
`/private/tmp/hao-real-macos-chemsplash-noassets-x86-jobs8-20261214.log` and
`/private/tmp/hao-real-macos-chemsplash-noassets-x86-jobs8-retry-20261214.log`.

A disposable copy of the real ChemSplash iOS project also returned
`BUILD SUCCEEDED` for generic `iphoneos`/arm64 after removing its asset
catalog and LaunchScreen storyboard references, disabling signing, and
reusing warm iOS SDK/module intermediates. Its product is a Mach-O arm64 iOS
executable. This validates Swift compilation and linking for that source
copy; it does not validate the removed resources, simulator, signing, or a
cold full app build. Keeping the LaunchScreen storyboard caused Xcode's
`CompileStoryboard` phase to exceed the 150-second limit; keeping the asset
catalog stalls earlier at `actool --print-asset-tag-combinations`. Log:
`/private/tmp/hao-chemsplash-iphoneos-noassets-nostoryboard-warm-modules-20261214.log`.

### ChemSplash full iOS build with resources (2026-12-15)

The original ChemSplash iOS project completed a generic `iphoneos` Debug build
with signing disabled using Xcode 27.2 and the paired Hao runtime
`source/hao-runtime/build/macos-26.0/libhao.dylib` (SHA-256
`a8dd71f53986b7df0188e28db078e20dc0223f63e6013cc30aa4a3364347dd7f`). The
build included the project's asset catalog and Swift-generated asset symbols,
compiled the app's Swift sources, linked the arm64 iOS executable, and ended
with `BUILD SUCCEEDED`. `Assets.car` and the executable were present in
`ChemSplash.app`; `file` and `otool -hv` identified the executable as arm64.
The existing DerivedData directory was reused, so this is a successful warm
build, not a clean-cache benchmark.

The build's external `actool --print-asset-tag-combinations` query took roughly
90 seconds before continuing; `actool --version` also took tens of seconds.
This explains the apparent stall: the operation eventually passed. During the
same run CoreSimulator/CoreDevice host services were unavailable or older than
Xcode's expected versions, but that did not prevent this generic-device build.
Simulator discovery, signing, archive/export, and upload were not tested.

The original ChemSplash macOS project also completed a full Debug build with
assets enabled and `ARCHS=x86_64`, using the same Xcode/runtime pairing and
DerivedData directory. Its first attempt reached SwiftUI compilation but the
Apple `SwiftUIMacros.StateMacro` failed because `swift-plugin-server` returned
a malformed response under the plugin sandbox. Re-running with the wrapper's
explicit `INTEL_HAO_DISABLE_SWIFT_PLUGIN_SANDBOX=YES` option completed with
`BUILD SUCCEEDED`; the app bundle includes `Contents/Resources/Assets.car`
and the executable is Mach-O x86_64. This opt-in was used only for this trusted
local project. It is not enabled globally by the launcher. Signing and runtime
launch were not tested. Host CoreSimulator/CoreDevice version warnings
remained, but did not block the generic macOS build.

### Hao runtime tests on Intel macOS 26.7.4 (2026-12-15)

Built an isolated runtime at `source/hao-runtime/build/verify-macos26.0` with
deployment target 26.0. The host-only unit group completed, including the Swift
macro fixtures when the test command explicitly passed
`SWIFT_FRONTEND_FLAGS='-Xfrontend -disable-sandbox'`; the 2,577,664-case
rounding test reported zero mismatches, helper-descriptor checks passed, and
the Swift metadata fixtures passed. `bridgetest`, `async-contract-test`
(10/10), `legacy-dyld-test` (native/JIT/interpreter/AOT), and `jitlocktest`
(AOT 10/10, 400,000 plain and 100,000 typed signature checks, 20,000/60,000
closure cases, and full-table fallback) also passed.

The upstream `make test`/`make check` gate is documented for Apple silicon
with Rosetta, because its randomized ARM oracle and some ARM reference fixtures
must run natively. On this x86_64 host `oracle` and `indexed-mulhigh-test`
stop before comparison with `Bad CPU type in executable` for their arm64
reference programs. The test README states this host prerequisite; these are
not counted as passes. `aot` also has environment-dependent failures here:
the sandboxed workspace refuses setgid chmod operations, the fixture cannot
run against this build's 27.2.1 tables on host build 25G424, and the set-ID
loader policy cases fail under this host setup. Do not treat this run as a
full runtime release gate.

The first `forktest` runs exposed intermittent child SIGKILLs while a JIT
worker was translating. The runtime now gates W^X write aliases around
`fork()`: its prepare callback prevents new aliases and drains active mappings
without taking a runtime mutex, then the parent reopens the gate and the child
resets its private state. This avoids inheriting a partially replaced W^X
window while preserving the existing rule that runtime locks are not held
across fork.

After the change, the ordinary (non-test-switches) runtime passed 100/100
forks in translation-only JIT mode, 100/100 with parent JIT execution enabled,
and 100/100 in the combined JIT/thunk/signature/bridge/signal/name-index
stress mode. A separate test-switches runtime passed 20/20 in JIT mode and
20/20 in the combined mode. These runs cover the previously reproducing fork
failure on this Intel host; they do not prove every Xcode workload or every
macOS host is free of fork-related issues. No installer or release payload
was rebuilt or published by these tests.
### Release preparation: 2026-12-15

The current Hao source builds locally for x86_64 with macOS 26.0 deployment
target and the Xcode 27 ibtool compatibility switches. This is a local build,
not a validated release payload. The host cache gate reports 16 generated
tables bound to a different cache UUID (262FA161F25B34F2B18BC7ED4369D620
versus 196F330150DA380B8364BE52D4538D1B). Regenerate and validate the tables
before packaging a new runtime. The installer builder rejects manifests
explicitly marked incompatible or ineligible for release.

The existing beta 1 manifest still describes its original artifact. Do not
reuse it to label a newly compiled runtime. End-to-end Xcode builds, installer
acceptance on a clean host, signing and notarization remain release gates.

The local diagnostic candidate built on 2026-12-15 contains 305 reused
skeleton pairs and the native Swift compatibility helper in both `bin` and
`lib`. The installer now copies the helper beside `libhao.dylib` and checks
it when resuming an installation. Reuse with additional exported symbols is
limited to local alpha builds; release builds must regenerate the skeletons.
The candidate is explicitly marked incompatible with the current cache and
ineligible for release. Its archive is for local diagnosis only.

Direct `actool` and `ibtool` probes on the diagnostic candidate timed out.
An isolated copy with the candidate runtime reached asset and Swift
compilation for ChemSplash and storyboard compilation for PyManager.
All three builds exceeded the 240-second limit and their incremental
180-second retries also timed out. The earlier successful project builds used
a different runtime and do not validate this candidate. Logs are retained in
the local `.work/final-candidate-builds` directory. The installer now also
rejects an explicitly ineligible diagnostic manifest when fetching a payload.

### CoreSimulator and release-candidate check (2026-12-25)

On the current Intel macOS 26.7.4 host, the native host cache is
`dyld_shared_cache_x86_64h` UUID
`196F330150DA380B8364BE52D4538D1B`. Rebuilt Hao with the candidate's release
flags loads Xcode 27.2 and resolves `_objc_debug_tag60_permutations` from the
ARM64e guest cache; `xcodebuild -find simctl` returns the Xcode 27.2 `simctl`
path. This isolates that import failure from the remaining simulator failure.
The subsequent CoreSimulatorService XPC connection is still invalid/refused.
The active system CoreSimulator/CoreDevice stack is 1051.54/518.31, while
Xcode 27.2 expects 1174.21/651.32. Runtime discovery therefore remains
unavailable; no simulator install or launch is claimed.

The host-cache ABI gate still rejects the newly built runtime: 16 compiled-in
cache-derived tables refer to other cache UUIDs, not the current host UUID.
No table generator was found in the vendored runtime source, so a compatible
table set cannot be honestly claimed from these builds. Runtime unit tests
passed and the runtime compiled with release flags, but neither result clears
this release gate. The local archive
`.work/Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5-beta4-diagnostic.tar.gz`
(SHA-256 `d1b314909004f37edc90258de898e640d2485478a518a165c44009dc289044e3`)
reuses 305 Xcode skeleton pairs and is explicitly diagnostic-only,
`release_eligible=false`, and incompatible with the current host cache. Do not
publish it or point installer updates at it.

Next technical blockers are to obtain or implement the ABI table generator for
the actual host dyld cache, validate its output against the cache UUID, and
provide a CoreSimulator/CoreDevice service stack compatible with Xcode 27.2
that can actually start over XPC. Guessing a cache UUID, relabeling tables, or
reusing an older service version is not a fix. Project build results from
earlier Beta3 runs do not validate this new diagnostic candidate.
