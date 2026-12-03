# Status

Last updated: 2026-12-03

## XPC services, GUI launch, and Components crash (2026-12-03)

- The installed Xcode 27.2 bundle initially still contained 281 arm64-only
  executable images, including `com.apple.dt.SKAgent`, `SourceKitService`,
  `swbuild`, and `XCBBuildService`. Running the exact-build embed flow filled
  the matching Hao skeletons; the remaining 108 images were embedded with
  twelve workers, grouping aliases by inode. A final `hao-embed --scan` found
  no remaining arm64-only executable images. The scanner is an architecture
  check, not proof that every Xcode service works.
- The local staged package was not marked released, so the embed script now
  allows it only when the maintainer explicitly sets
  `INTEL_HAO_ALLOW_STAGED=YES`. `INTEL_HAO_EMBED_JOBS` controls the worker
  count and defaults to 12. Production installers still require a released
  manifest.
- Re-embedding the main executable made Taskgated reject the launcher start
  with `Code Signature Invalid`. A bundle-wide ad-hoc re-sign was attempted
  and rejected at `ProvisoningProfileQuicklookExtension.appex`; the full
  Xcode bundle also does not pass `codesign --verify`, in part because the
  optional WatchOS/XROS platform directories had been moved aside by the
  existing platform-disable step. To resume the experiment, only the x86_64
  Hao stub was signed as a standalone Mach-O with its current entitlements,
  then merged with the untouched arm64 slice. Its standalone signature
  verifies and Xcode launches again. The x86_64 signature no longer binds the
  outer `Info.plist` or `CodeResources`; this is an experimental workaround,
  not a release-ready signing arrangement.
- The user confirmed that Xcode's GUI appeared. `SKAgent` and `SWBBuildService`
  launched as separate processes after the embed. Opening Settings →
  Components → Info then crashed Xcode at 16:19:48. The report shows
  `abort_report_np`/`__stack_chk_fail` in SwiftUI `AXIsVoiceControlEnabled`,
  followed by deeply recursive SwiftUI/AttributeGraph layout frames and Hao's
  abort handler. This is a separate failure from the earlier XPC startup and
  does not establish that the iOS 27 simulator itself caused the crash.
- The Components pane showed the iOS 27 simulator as `Unavailable`; the user
  also reported that an older iOS simulator could not be installed. No older
  runtime installation has been verified. A CLI probe through this Hao/Xcode
  setup emitted unresolved imports, so its output is not reliable evidence of
  the installed runtime list. Simulator support is not part of the current
  launch acceptance.
- Enabled Xcode's documented `DVTEnableStructureLayoutCycleDetection` user
  default after the crash. The embedded `DVTStructuredLayoutKit` diagnostic
  identifies this preference as the opt-in for detecting layout cycles and
  disabling implicated structured-layout views. A later Components → Info
  click still produced the same SwiftUI/AttributeGraph recursion with the
  setting enabled, so it did not mitigate this crash. It has been removed from
  the automatic installer flow.
- A direct Launch-binary run on 2026-12-03 (PID 2269) aborted in
  `HIServices.RegisterApplication` while AppKit initialized. This is the same
  early GUI-registration failure seen in earlier shell-launched runs; it is
  separate from the Components → Info SwiftUI/AttributeGraph crash and does
  not test the layout-cycle preference. Its report does not show the previous
  `libclang` allocator failure.
- The `/Applications` launcher copy had a stale `GuestRootPath.txt`; it was
  replaced from the newer launcher in `~/Applications`. Both now reference
  the persistent, existing guest root, and the installed app passes strict
  on-disk signature verification. This corrected configuration did not make
  direct shell execution viable: PID 2269 still aborted in
  `HIServices.RegisterApplication` before showing a window.
- A subsequent `open -a` launch through LaunchServices in the logged-in
  desktop session started PID 2385 and continued registering frameworks
  through `Xcode3Core` without a new crash report as of 17:09:47. A visible window,
  interaction, and the Components → Info path have not yet been confirmed.
- After the new runtime was copied into the Xcode bundle, `open -a` reused the
  already-running PID 2866. The 17:21:55 crash report therefore still contains
  the old `libhao.dylib` UUID `42eaf143-710b-3201-b493-4d2be3f77a98`; it cannot
  evaluate the new guard. PID 2866 crashed with the same SwiftUI/AttributeGraph
  recursion during a user-reported iOS 26.5 simulator preparation attempt.
- Added a per-Hao-thread re-entrancy counter around native
  `-[NSWindow layoutIfNeeded]` calls. A nested request is skipped and logged
  once per process; the outer layout call continues. The rebuilt, ad-hoc-signed
  `libhao.dylib` has UUID `6B3D9335-B03D-3891-9AAA-703C890385C4` and was
  installed in Xcode. A forced fresh LaunchServices instance, PID 5117, loaded
  frameworks through `PhotoLibraryServices` by 17:23:33 without a new crash
  report. The Info-click result with this runtime is still pending.
- The release manifest remains `not_ready`. GUI launch is observed, but
  opening a project, using Components without a crash, building, and runtime
  installation remain unverified.

## Xcode documentation review and Hao staging fix (2026-12-03)

- Reviewed the repository's Xcode guidance across `README.md`, `docs/STATUS.md`,
  `docs/HAO-INTEGRATION.md`, `docs/INSTALLER-FLOW.md`, `docs/TEST_PLAN.md`,
  `docs/LICENSING.md`, `docs/AI_SUPPORT_PROMPT.md`, `docs/REPOSITORY.md`,
  `docs/MCP_ROADMAP.md`, the release manifest and the Xcode installer/launcher
  scripts. The documented boundary remains: Xcode GUI startup, component
  installation, plug-ins/XPC, and CLI builds are separate acceptance items.
- Diagnosed the staging error at `XCPreviewAgent.app`: the arm64e CodeDirectory
  binds both special slots, and the hashes match the outer `Info.plist` and
  `_CodeSignature/CodeResources`. This is a legacy flat `.app` layout, not a
  damaged Xcode signature. `hao-embed` previously recognized only the modern
  `Contents/MacOS` layout. It now recognizes the flat layout when the bundle's
  `CFBundleExecutable` matches the binary filename.
- Regenerated `patches/hao-runtime/xcode27-tahoe.patch` against the pinned
  `f3abab48c2a6022c2bd1a24aede6ba42fdb7076e` source and updated its release
  manifest SHA-256. Reverse application and the source worktree's whitespace
  check succeed. A whitespace check on the patch file itself flags formatting
  in copied context lines, not newly added Hao source lines.
- Reused the built Hao runtime and ran the 12-job maintainer staging flow for
  Xcode 27.2 (`25400.63.5`) on Tahoe 26.7.2 (`25G332`). Staging completed and
  produced 582 manifest entries, including the flat tvOS and iOS PreviewAgent
  apps. The local archive is
  `dist/Intel-Hao-Xcode27-Hao-25G332-Xcode-25400.63.5.tar.gz` with SHA-256
  `faf51978704da72131c489e296676ed31121a312706d26b651b9a4f7964c1786`.
- This staged artifact contains Hao tools and 562 executable-independent stub
  skeleton files keyed to this exact Xcode/macOS/shared-cache combination; its
  manifest inventories 582 files total. It does not include Apple executable
  bytes. It is not marked released and does not demonstrate a new Xcode GUI
  launch. The Continue crash and installer acceptance remain unresolved.

## Swift metadata guard and relaunch (2026-12-03)

- The 14:59 crash report was from Xcode PID 7781 and showed the native Swift
  runtime aborting in `DecodedMetadataBuilder::createDependentMemberType` with
  “Expected a metadata pack but got metadata”. Hao's stack placed the bad call
  inside `field_type` while it resolved a generic SwiftUI field with a null
  generic-argument vector.
- `src/swiftvalue/Common.c::field_type` now refuses to call Swift's mangled
  type resolver when the descriptor or any parent has a generic context. This
  is a conservative fallback: that helper has no generic argument vector, so
  it returns unresolved instead of asking the host Swift runtime to decode an
  invalid pack. The rebuilt Hao runtime was installed into
  `/Applications/Xcode-27.2.0.app/Contents/MacOS/HaoRuntime`; its
  `libhao.dylib` SHA-256 is
  `512486b9a911dc12c522ead7964a7114658c557324f3d79c43c06cdce908efa6`.
- Repaired the persistent guest root by creating 15 symlinks to the validated
  macOS 26.6.2 arm64e shared cache. The existing launcher already points to
  `~/Library/Application Support/Intel-Hao-Xcode27/guest-root` and now resolves
  that path to actual cache files.
- A new LaunchServices launch (PID 15116) stayed alive through the previous
  crash location and initialized `libIDEApplicationLoader`, `AnnotationKit`,
  `MarkupUI`, `Xcode3Core` and `IDEIntelligenceChat`. Its log now contains
  `XcodeOnboardingLargeLabelStyle` SwiftUI types and report-only entries for
  unproven values; the prior metadata-pack fatal message did not recur during
  observation. The process was still alive at the last check. The window's
  visibility and Continue interaction are not yet confirmed.
- The local staged archive was regenerated with the new runtime and patch:
  `dist/Intel-Hao-Xcode27-Hao-25G332-Xcode-25400.63.5.tar.gz`, SHA-256
  `6e10d18885bed6b1ad9bd8344508321c4eb59f1b99479516087edcd260fa5425`.
  Release status remains `not_ready` pending visible GUI and onboarding
  acceptance.

## Hao upstream sync and latest runtime build

- Re-fetched `lythka/hao-runtime` `main`; GitHub and the local checkout both
  resolve to `f3abab48c2a6022c2bd1a24aede6ba42fdb7076e` (2026-12-02,
  `Run Chromium-based ARM apps; per-call facts, batched AOT, fork`). The
  Xcode-relevant upstream notes cover guest plug-in `dlopen`, XPC service
  discovery, SourceKit/IndexStoreDB, SwiftPM host facts, Swift value handling,
  and Xcode's sandboxed macro server. Their physical-machine acceptance is
  principally on macOS 27 build 26B131, not this Tahoe 26.7.2 host.
- Rebased the small Tahoe delta on that commit and regenerated
  `patches/hao-runtime/xcode27-tahoe.patch`; the new patch SHA-256 is recorded
  in `releases/prebuilt-tahoe.json`. It applies cleanly to the pinned source.
- The macOS 26 build exposed two SDK compatibility gaps in the new upstream
  source: Tahoe's SDK lacks `O_CLOFORK`, and its dyld headers lack
  `_dyld_get_dlopen_image_header`. The patch keeps `O_CLOEXEC`, provides the
  older-SDK fallback, and weak-imports the optional dyld query. A module cache
  under the build directory keeps Swift compilation inside the project.
- `make -j12 B=build/xcode27-tahoe MACOS_MIN=26.0
  ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1` completed with Xcode 26's Apple clang.
  The resulting x86_64 `hao`, `hao-stub`, `libhao.dylib`,
  `libhao_identity.dylib` and optional Swift compatibility library were
  built; the two runtime dylibs passed ad-hoc signature verification.
- Replaced the two Hao dylibs in the existing Xcode bundle with those builds.
  A LaunchServices start outside the agent sandbox used PID 7781 and passed
  Xcode's main initializer, then registered frameworks through `Xcode3Core`.
  Hao reported unresolved `_objc_debug_tag60_permutations` in
  `SymbolicationDT` and `dyld_stub_binder` in `MZXMLMarshalling`, but continued
  past both. PID 7781 had exited by the next check; no newer crash report was
  present then, and no visible onboarding window or interaction was confirmed.
- A separate direct `launchctl asuser` invocation reproduced the earlier
  `HIServices RegisterApplication` abort because it ran as a Codex child rather
  than a LaunchServices-launched app. That result does not validate the GUI
  launch path. The current launcher should be opened through LaunchServices
  outside the agent sandbox.
- The local prebuilt release remains `not_ready`: Xcode's visible startup,
  persistence across relaunch, project/CLI workflows and component flow still
  lack end-to-end acceptance. iOS 27 simulator support is outside the current
  launch goal.

## Verified on the experiment machine

- Host: Intel Mac, macOS Tahoe 26.7.2.
- Xcode bundle: 27.2 (`25400.63.5`).
- Hao's embedder was extended to recognize Tahoe's
  `dyld_shared_cache_x86_64h` filename as well as `dyld_shared_cache_x86_64`.
- The Xcode main executable was translated in place with Hao and linked to
  five native dependencies.
- The launcher app bundle builds and passes its local ad-hoc code-signature
  verification.
- Xcode reached External Agent Access through the Intel launcher in an Aqua
  session. After Continue, `DVTPlugIn.m:691` asserted that the native loader
  could not open `IDEVisionSupportCore` because `DVTFoundation` could not be
  loaded natively. Hao had already loaded the ARM64 plug-in.
- The Hao patch now logs the assertion description and reuses an existing
  guest app image if the native opening fails, including for a universal
  plug-in. A command-line fixture reproduced the original failure and
  reopened the same guest image under both JIT and interpreter.
- DVTFoundation's `_plugInIDsToIgnore` implementation reads
  `DVT_PLUG_INS_TO_IGNORE` and splits it on commas. The launcher now adds
  `com.apple.dt.IDEVisionSupportCore` to that variable, retaining any IDs
  already supplied by the user. A temporary fake-Xcode harness confirmed the
  exact value reaches the launched process. In the GUI run it skipped the
  XROS-only plug-in whose native `@rpath/DVTFoundation` load failed and
  continued to `libclang.dylib`.
- Earlier runs showed `Corruption of tiny freelist` in the native allocator.
  The launcher now disables Apple's Nano allocator zone (`MallocNanoZone=0`);
  with the guest shared cache enabled, the subsequent crash moved beyond
  `libclang` into Objective-C metadata registration. Rebar and Maclator also
  emulate 16 KiB guest pages; Hao currently forwards guest `mmap` directly,
  but the earlier allocator failure does not establish that as its cause.
- The installed Hao runtime now uses a macOS 26.6.2 arm64e guest shared cache
  for signed guest system libraries. It also restores Hao's shared-cache
  selector-slot pool pages to read/write, non-executable protection before
  writing selector values. Current dylib SHA-256:
  `91053b97f4ed72422ecc267728933f45c14a0f835b9bbf0ee5f03e69d5299934`.
- The cache-backed guest `libc++` cleared the earlier `libclang` C++ string
  initialization failure. A later startup reached Objective-C metadata
  registration in `AnnotationKit`, where `prepare_class` dereferenced a raw
  arm64e cache pointer. The latest Hao change resolves class, superclass and
  metaclass fields through `hao_dsc_load_ptr` before dereferencing them.
- With the cache pointer decoder and `CLASS_DATA_MASK`, Xcode passed class and
  category registration for `IDEFoundation`, `IDEKit`, `AnnotationKit` and
  later frameworks. A real LaunchServices launch now succeeds after registering
  the launcher outside the agent sandbox. It passed `libclang` and continues
  through `SourceKit`; a visible Welcome window is not yet confirmed.
- The first LaunchServices run used a stale `/Applications` launcher without
  `GuestRootPath.txt`, so it repeated the earlier `libclang` heap failure. The
  installed app has now been replaced with the current launcher and verified
  to contain `/private/tmp/hao-guest-root`. The new run's log is
  `~/Library/Logs/Intel-Hao-Xcode27/launcher.log`.
- `LSRegisterURL` and `open -a` fail when run inside the agent sandbox but
  succeed outside it. This was an execution-context issue, not a need to change
  Spotlight indexing. The install script now registers and opens the launcher.
- The old runtime emitted `thunk table full`; it falls back to the slower NX
  fault path but continued loading frameworks. The current rebuilt runtime
  increases the plain-thunk capacity from 262,144 to 1,048,576 and is embedded
  in Xcode 27.2. Its full binary hash is recorded in the build output; verbose
  mode creates large logs.
- The launcher now passes `-ApplePersistenceIgnoreState YES` to Xcode so a prior
  crash's AppKit “Reopen Windows” dialog does not block a normal app launch.
  The updated launcher is installed and signature-verified in `/Applications`.
- The latest LaunchServices run (PID 8145) started with the enlarged thunk pool,
  passed the earlier `libclang` and Objective-C registration failures, and has
  continued registering frameworks through `ITunesContentDelivery`. It also
  logged an unresolved `_objc_debug_tag60_permutations` import in
  `SymbolicationDT`, but continued past it. It later crashed with `SIGBUS`
  while writing a selector value into a cache-hole pool page that had become
  read/execute. This led to the pool-protection fix described above.
- On 2026-12-02, a LaunchServices run (PID 8341) passed the same
  frameworks, initialized the Xcode onboarding SwiftUI view and reached
  AppKit's `_doOpenUntitled` in the normal application event loop. The main
  thread is now waiting in AppKit's modal event loop, not consuming CPU. After
  more than 12 minutes it remains alive with no new crash report. The live
  window content and any button interaction are not confirmed.
- A later LaunchServices launch on 2026-12-03 (PID 470) crashed after 18 seconds
  with `EXC_BAD_ACCESS` in native x86_64 `libc++.1.dylib`'s `std::string`, while
  Hao was initializing a guest image through `bundle_open`. The installed
  launcher's `GuestRootPath.txt` points to `/private/tmp/hao-guest-root`, which
  no longer exists; no persistent arm64e sysroot or `GuestLibcxxPath.txt` is
  present. The missing guest cache is the leading explanation for native
  `libc++` being used, though the crash alone does not prove the causal link.
  The existing installer can prepare a persistent root from a Maclator sysroot,
  but no source cache is currently present on this machine.
- The Hao CLI wrapper ran Xcode 27.2's `xcodebuild -version` and
  `xcodebuild -showsdks` successfully using the local Hao build and guest root.
  The SDK list included iOS, macOS, watchOS, tvOS, visionOS and DriverKit 27.2.
  Hao reported unresolved-import and Swift-representation diagnostics but did
  not abort. `xcodebuild -list` for a minimal project aborts in
  `DVTPlugIn.m:691`: the native x86_64 plug-in loader cannot open the arm64-only
  `DVTFoundation` required by platform plug-ins such as `IDEWatchSupportCore`.
  Inspection confirmed the plug-in's `@rpath` candidates normalize to the
  existing `Contents/SharedFrameworks/DVTFoundation.framework`; this is an
  architecture/loader-boundary failure, not a missing path. Adding the Watch
  plug-in ID to `DVT_PLUG_INS_TO_IGNORE` did not prevent the assertion, so the
  wrapper no longer injects that ineffective ID. The Vision plug-in ignore
  remains because the GUI path did honor it. A temporary trace build of Hao's
  process-wide `dlopen` interposer recorded no calls for `IDEAppleTVSupportCore`
  or `DVTFoundation` before the CLI assertion. Xcode's plugin-loading path did
  not reach Hao's existing `dlopen` bridge; the exact private loading path
  remains unidentified. The trace instrumentation was removed after the run.
  A project build has not passed.
  The wrapper defaults to the installer's
  `~/Library/Application Support/Intel-Hao-Xcode27` runtime and reads
  guest-root/libc++ paths from the installed launcher when present.
- Xcode 27's two `libclang.dylib` copies are byte-identical and both are
  arm64-only; their SHA-256 is `d1e77bb4d9750041d443c2dd3d5147ca2fa2769959a1aceecf91a8c03bbf5e37`.
  Their embedded Apple CodeDirectory is readable, but local signature
  verification reports `CSSMERR_TP_NOT_TRUSTED` because the authority is
  unavailable. This does not establish that the binaries are corrupted.
- Neither installed Xcode bundle contains a standalone runtime
  `libc++.1.dylib`; the SDKs contain only `libc++.tbd` stubs. The local macOS
  26.6.2 arm64e shared-cache sysroot now provides the guest system library.
- Maclator's upstream `docs/XCODE.md` reports Xcode 27.0 opening its Welcome
  window and editor and building/running a Swift command-line project on
  macOS 26.7.1 with the macOS 26.6.2 arm64e shared cache. It uses a local
  sysroot/overlay and keeps original Xcode executables and package payloads
  unchanged. This is an upstream report, not yet reproduced with this machine
  or Xcode 27.2.
- `xcode-select -p` still points globally to `/Applications/Xcode.app` (Xcode
  26). The Hao launcher overrides `DEVELOPER_DIR` to Xcode 27, so the tested
  launch did not select Xcode 26 for its developer directory. Separately,
  `xcrun simctl` under the global Xcode 26 selection fails with `Bad CPU type`;
  this is a CLI/toolchain issue and does not explain the Xcode 27 `libclang`
  crash.
- Package receipts include XcodeSystemResources 27.2 and MobileDevice.
  Receipts alone do not verify all installed payloads.

## Not established

- A direct CLI start crashed in `HIServices.RegisterApplication` before
  onboarding. This is separate from the plug-in assertion in the Aqua run.
- `pkgutil --check-signature` reports `invalid signature` for the internal
  package files in both Xcode 27.2 and the installed Xcode 26 bundle. Do not
  treat that result alone as proof of corruption, and do not install packages
  manually until their source and signing behavior are understood.
- A visible Welcome window, license acceptance, component installation,
  External Agent Access completion and clean quit have not yet been verified.
  Shell-started runs still abort in `HIServices.RegisterApplication`. Although
  PID 8341 reached AppKit's event loop on 2026-12-02, the next recorded
  LaunchServices run crashed on 2026-12-03 as described above; no successful
  current GUI session is established.
- `xcodebuild`, Swift compiler subprocesses, XPC services, extension loading,
  code signing, plugin discovery and project builds have not passed acceptance.
- The CLI project-list failure remains open. Hao can translate the arm64
  plug-in code, but Xcode's native `NSBundle`/`dlopen` plug-in discovery expects
  an x86_64-loadable image. No runtime fallback currently bridges a guest image
  into that native plug-in loader; a search-path-only change would not fix it.

## Current next actions

1. With the fresh PID 5117 window, open Settings → Components → Info without
   starting a simulator download. Check for the one-time
   `skipped recursive -layoutIfNeeded` log message, a stable Info view, or a
   fresh crash report.
2. Keep simulator installation as a separate follow-up; the old process
   froze during the iOS 26.5 preparation flow, and no new-runtime result exists.
3. Keep the public installer release marked `not_ready` until GUI startup,
   component interactions, restart, and required package flow are confirmed.

## ARM64e guest-cache result

- Downloaded and extracted the macOS 26.6.2 arm64e shared cache (build 25G83)
  into a local sysroot under `/private/tmp`; the main cache and every extracted
  subcache identify as arm64e.
- The first launch with `HAO_GUEST_ROOT` set still logged that the setting was
  ignored because Xcode's embedded image requires library validation. This is
  an upstream Hao security policy, not a bad cache path.
- The pinned Hao source has an Xcode-specific build option that permits only
  `HAO_GUEST_ROOT` in this case. Guest image signature and page-hash validation
  remains enabled. The runtime has been rebuilt and embedded into the installed
  Xcode app for each local iteration; the newest build passes Objective-C image
  registration and is under continued startup evaluation.

## One-click package status

The repository now contains a SwiftUI installer app with a log view, an
estimated phase bar, a Terminal handoff for interactive Apple/macOS prompts,
and an explicit release gate. `package-installer-pkg.sh` builds the app and
makes a `.pkg` that attempts to open it for the logged-in user. The app
disables installation while the matching Hao release is `not_ready`. This is
a development package path, not yet a verified one-click public installer:
package launch and the complete Xcode flow still need desktop acceptance.

If Xcode is absent, a release installer will prefer its bundled, verified
XcodesOrg CLI; Apple authentication stays in the interactive Terminal session.
Homebrew is not required.

## Minimal-download / no-Homebrew path (2026-12-03)

- The installer packaging script now has a release-only gate requiring bundled
  `xcodes` and `ipsw` executables with locked SHA-256 hashes. `download-xcode.sh`
  prefers the bundled `xcodes`; no Homebrew installation is called or required.
- When a compatible local Maclator sysroot exists, the installer reuses it and
  downloads no guest OS payload. Otherwise, `fetch-guest-cache.sh` asks the
  bundled `ipsw` helper to range-extract the pinned arm64e cache from Apple's
  macOS restore image; it does not save the full 19.8 GB IPSW.
- The first remote-extraction attempt used an older helper and began pulling a
  5.75 GiB intermediate image. It was stopped at 2.1 GiB and both of its
  partial temporary images were removed. The official `ipsw` 3.1.758 universal
  macOS release was then downloaded and SHA-256 verified (66.5 MiB archive;
  the staged Intel-only executable is 90 MiB). Its ranged APFS mode fetched
  the complete arm64e cache from Apple's 19.77 GB restore IPSW using 2,015
  requests and 1,843,207,487 bytes transferred. The local cache occupies about
  5.5 GiB and includes its main cache, 12 subcaches, atlas and map files. `ipsw
  dyld info` validated architecture and UUID `F2E86C53-6052-388B-BA71-5A0C9B569413`.
  A repeat run validated and reused it without downloading again.
- The release manifest remains `not_ready`; the helper executables are staged
  locally under the Git-ignored `installer/tools/`, but no release package has
  been built with them. This packaging work does not establish that Xcode
  27.2 now starts successfully.

## Latest relaunch (2026-12-03)

- The ranged cache was symlinked into the persistent
  `~/Library/Application Support/Intel-Hao-Xcode27/guest-root`, and the
  launcher was rebuilt with that path embedded. Its ad-hoc signature verifies.
- The attempt to replace `/Applications/Xcode 27 via Hao.app` stopped at
  `sudo: a password is required`; no system-wide launcher file was changed.
  The rebuilt launcher was instead installed and opened from
  `~/Applications/Xcode 27 via Hao.app` using LaunchServices.
- The updated user-scope launcher at `~/Applications/Xcode 27 via Hao.app` was
  rebuilt and signature-verified, then opened through LaunchServices. Its log
  confirms both `com.apple.dt.IDEVisionSupportCore` and
  `com.apple.dt.IDEiOSPlatformSupportCore` are in
  `DVT_PLUG_INS_TO_IGNORE`. The new Xcode process (PID 4843) passed the earlier
  iOS plug-in assertion and continued registering frameworks through
  `ContactsUICore` and other Xcode modules for roughly nine minutes. The log
  continued growing and no newer Xcode crash report appeared during this
  observation. The actual window and completion of onboarding are not
  confirmed because this run is being monitored without desktop UI access.

- The run later reached iOS platform plug-in discovery. Hao translated and
  registered `IDEiOSPlatformSupportCore`, then Xcode's `DVTPlugIn` loader
  asserted at line 691 because `dlopen` could not load that plug-in's
  arm64-only `DTDeviceKitBase.framework` dependency from the native Intel
  plug-in path. The framework exists under `Contents/SharedFrameworks`, but
  its only slice is arm64; the failure is at the guest/native plug-in loader
  boundary. The crash report shows the assertion unwinding through a deeply
  re-entered Hao callback, not a new Swift-representation failure.
- Since iOS 27 support is not needed for this launch goal, the launcher and
  `xcodebuild-hao.sh` now add `com.apple.dt.IDEiOSPlatformSupportCore` to
  `DVT_PLUG_INS_TO_IGNORE` along with the previously skipped Vision plug-in.
  This intentionally disables that platform plug-in for the Intel Hao run.
  The rebuilt launcher still needs a fresh LaunchServices run to establish
  whether Xcode proceeds past plugin discovery.

