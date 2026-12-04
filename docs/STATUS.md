# Status

Last updated: 2026-12-04

## User-visible Xcode 27 progress (2026-12-04)

- Xcode 27.2 is visibly running on the Intel Mac with macOS 26.7.4 through the
  Hao-backed launcher. The user has reached the project-selection/onboarding
  UI, opened a project, and reached the Xcode project GUI.
- Xcode Settings have opened in a working run. Xcode System Components were
  installed through Xcode's own UI without the earlier `DisableLV` connection
  error. The user later reported that Components → Info opened without the
  earlier crash. These observations confirm progress through the GUI; they do
  not establish that every Settings pane is stable.
- The iOS 26.5 simulator runtime download from Settings → Components remains
  stuck at “Preparing”. The CoreSimulatorService connection has also been
  observed to become invalid during a Hao-wrapped command-line probe. No
  successful runtime installation or simulator boot has been confirmed.
- The iOS 27.2 simulator is reported as `Unavailable` on this Intel host and is
  not the current target. The near-term simulator target is an Intel-compatible
  universal iOS 26.5 runtime.
- The public installer still has no Xcode-26 runtime dependency or system
  framework overlay. A Hao JIT route for the missing host pieces remains
  investigative: in-process ARM dylib loading and a separately launched XPC
  service are different problems. A change to Xcode's UI downloader or a
  successful CoreSimulatorService launch has not been implemented.
- Project builds, simulator startup, and general release acceptance remain
  unverified. Keep the installer release gate closed until those are proven.

## CoreSimulatorService crash report clarification (2026-12-04)

- The saved report
  `com.apple.CoreSimulator.CoreSimulatorService-2026-12-04-143223.ips` records
  a launchd-started `CoreSimulatorService` whose process architecture was
  `x86_64`. Dyld loaded the `x86_64` CoreSimulator and CoreSimulatorUtilities
  images, then aborted because `ROCKit.framework` was only `arm64e` while the
  service required `x86_64h` or `x86_64`.
- This report disproves the blanket claim that launchd could not start the
  service at all in that run. It reached dyld dependency loading and failed on
  a specific missing Intel-compatible dependency. It does not prove which
  exact UI action triggered the launch or that this is the only blocker.
- A later read-only `lipo -archs` check of the current installed files returned
  `arm64e` for CoreSimulatorService, CoreSimulator, and ROCKit, while
  DVTDownloads had `arm64 arm64e`. The current files therefore differ from the
  slices represented in the 14:32 crash report.
- `/var/log/install.log` resolves the later state change: Xcode System Resources
  27.2 ran again at 14:38:40. At 14:38:49 PackageKit atomically replaced the
  CoreDevice, CoreSimulator, and ROCKit parent bundles. Its postinstall then
  failed to execute the ARM-only `CoreDevice.framework/.../devicectl` on Intel
  (`Bad CPU type in executable`) at 14:38:51, even though PackageKit wrote the
  receipt. Thus the current ARM-only host stack is the result of the 27.2
  component reinstall, not evidence that the earlier x86_64 service crash
  report was misread.
- The 14:32 report is still not a successful overlay acceptance: it failed at
  dyld while resolving ROCKit. The later package reinstall replaced the set
  after that report. The protected overlay backup directories could not be
  inspected in this read-only session, so their contents and whether they hold
  a complete compatible set remain unverified.
- The Google explanation that “Preparing” specifically starts CoreSimulator
  XPC, and that DVTDownloads logs the selected URL/variant in clear text, is
  still a hypothesis. No matching fresh trace establishing that sequence has
  been collected.
- Source inspection of the pinned Xcodes 2.2.1 dependencies confirms that its
  disk-image install action calls `xcrun simctl runtime add`; this still uses
  CoreSimulator and is not an independent installation backend. Other runtime
  types can route through `xcodebuild`. The source does not establish that
  installing a runtime this way will make the Xcode Components UI refresh
  immediately.
- An ad-hoc Hao stub for the system-installed service is not just a writable
  file replacement. Hao's installed-identity path depends on system Security
  integration that this project does not currently install. Do not label such
  a stub viable until launchd, code identity, entitlements, dependent guest
  frameworks, and the XPC client connection have all been verified.
- Hao upstream's issue notes report a separate physical-Intel experiment where
  `hao-prepare-installed` prepared CoreSimulatorService and simdiskimaged and
  `simctl` worked. That result used the upstream installed-identity mechanism
  and matching Hao-aware Security.framework; it is a useful implementation
  lead, not a drop-in fix for this Tahoe installation. This repo's release
  payload does not install that Security integration, and the upstream labels
  this path as requiring further security review.

## Xcode Settings simulator download on Intel (2026-12-04)

- The requested path is Xcode → Settings → Components. A separate download
  script is not part of this flow. Apple provides universal runtimes for Intel;
  the iOS 26.5 UI download currently stays at “Preparing”. The Hao-wrapped
  command-line probe reaches runtime discovery but loses its connection to
  CoreSimulatorService.
- Read-only architecture inspection of the live
  `/Library/Developer/PrivateFrameworks` files reports `arm64e` only for
  `CoreSimulator`, `CoreDevice`, `CoreDeviceUtilities`, `ROCKit`, and the
  `CoreSimulatorService` executable. `DVTDownloads` has `arm64 arm64e`, without
  `x86_64`. This supersedes older notes claiming the four frameworks are
  currently universal; dated backups from the Xcode 26.5 overlay remain separate.
- The pinned Hao source contains `tools/hao-prepare-installed` for selected
  Apple-signed executables in `/Library/Developer`, but its own header marks
  this path as needing security review. It depends on Hao-aware code in the
  system `Security.framework` reading a root-owned installed-identities list;
  this project does not patch Tahoe's protected system framework. `hao-embed`
  also only embeds `MH_EXECUTE` files with `LC_MAIN`; it cannot produce a native
  Intel `DVTDownloads` dylib slice. Therefore blindly embedding these files or
  swapping old Xcode binaries is not a validated fix for the Xcode UI flow.
- Liberator's `stock27` code installs a system exec-hook kext and adds payloads
  to the system volume. That is a full-system boot architecture, not a local
  Xcode component fallback, and remains outside this installer's design.
- During this initial diagnostic pass, no simulator download was started and no
  system files were modified. The later local overlay retest below is separate.
  The UI download remains unresolved and must be retested after a safe
  implementation of the installed-service identity and dependency path.

## Local Intel host-framework overlay retest (2026-12-04)

- The user re-applied the reversible Xcode 26.5 host-framework overlay after
  Xcode 27's System Resources package had replaced the earlier set. The marker
  records source build `24943`; the CoreSimulator, CoreDevice, ROCKit and
  DVTDownloads binaries again expose `x86_64` alongside `arm64e`.
- The overlay is too old for Xcode 27. Xcode 27's `simctl` wrapper expects
  CoreSimulator `1174.21`, while the overlaid framework and service identify
  as `1051.54`. `simctl list runtimes` then loses the CoreSimulatorService
  connection. Running the matching Xcode 26.5 `simctl list runtimes` also
  returns a connection error, so this is not only the Xcode 27 version check.
- The new 15:34 crash report was captured during the overlay replacement and
  still shows the old arm64e-only ROCKit; a subsequent architecture check
  showed the overlay completed. Do not treat that report as a post-install
  test. After completion, repeated `simctl` probes still failed to connect,
  and neither probe listed an installed runtime.
- The Xcode 27 System Resources package includes separate `SimLaunchHost.x86`
  and `SimLaunchHost.arm64` services, but that does not supply the missing
  x86_64 CoreSimulatorService dependency stack. The iOS 26.5 runtime has not
  been confirmed installed or bootable.
- Conclusion: do not add this Xcode 26.5 overlay to the public installer or
  repeat it as the fix. The remaining same-version route is to prepare the
  Xcode 27 ARM-only service under Hao, including its dependent guest images and
  installed-identity handling. That route remains blocked on the matching
  Hao-aware Security.framework integration; no system security changes were
  made in this retest.

## Settings window opens with Tahoe framework fallback (2026-12-04)

- On macOS 26.7.4 (25G424), the user confirmed that Xcode 27.2 (27B52)
  displayed its Settings window. LaunchAgent PID 1688 remained running after
  Hao loaded and initialized IDESettingsPanel.
- The previous run with the same Hao layout guard aborted in SwiftUI's
  AXIsVoiceControlEnabled. The system log named DictationServices and the
  ARM-only USDLib_FormatLoaderProxy_Xcode dependency of Xcode's ModelIO.
- The revised native Xcode stub excludes SystemFrameworks from
  DYLD_VERSIONED_FRAMEWORK_PATH while keeping InternalFrameworks. The ARM
  slice and x86_64 entitlements match the previous executable. The working
  run used the existing Hao runtime with the layout guard. The fallback is
  implemented in the checked-in Hao patch. Components and simulator operation
  have not been verified by this run.

## Historical Settings-path comparison build (2026-12-04)

- The user confirms that a prior Xcode run visibly opened Settings and the
  Components list; the Info detail was the part that crashed. The archived
  run used Hao UUID `42EAF143-710B-3201-B493-4D2BE3F77A98` on macOS 26.7.2
  (cache `21FB8708…`).
- Rebuilt the historical patch revision (`e5566de…`, before the later AppKit
  layout guards) from pinned Hao commit `f3abab48` in an isolated worktree.
  Added only the guarded `HAO_GUEST_ROOT` policy exception needed for the
  library-validated launcher on 26.7.4. No layout guards, Swift storage
  quarantine, or enlarged Optional ring are in this comparison runtime.
- Build completed as x86_64 UUID `C0BB6D37-BBE2-3509-A4BE-B3E0C46A18A6`.
  It replaced the active runtime after preserving the prior one as
  `libhao.dylib.pre-legacy-settings-compare-20261204`.
- Restarted through the existing LaunchAgent as PID 19431. Startup reached
  Xcode's main entry and later loaded WebKit. Settings has not yet been
  retested with this historical-path runtime. The app bundle and its Xcode
  executable were not replaced.

## Settings crash: uncertified Swift storage fallback (2026-12-04)

- The latest Xcode 27.2 run used HAO UUID
  `E09F4E02-94DF-37D4-AA00-0FD5B9B66163` on macOS 26.7.4. Its log shows
  `IDESettingsPanel` finishing registration and initialization, then records
  `stored value has unresolved active representation at its final
  destruction` for `Swift.Optional<SymbolCache._SymbolCacheSwiftType<String>>`
  inside a Settings callback capture. Launchd reports the process exited with
  `SIGABRT`; no matching fresh Xcode `.ips` report exists, so the exact faulting
  instruction is still unavailable.
- This is a more specific lead than the earlier `ModelIO`/`DictationServices`
  loader warning: the current run got past panel registration, and its final
  Xcode log event is the unresolved Swift storage audit. It does not prove that
  this warning caused the abort.
- Added an Xcode-build-only HAO fallback. Before a guest-created Swift array
  or generic box is destroyed, Hao now distinguishes a fully walked value from
  an unresolved one. If its active representation is unresolved, the wrapper
  emits the existing audit and intentionally retains that storage until
  process exit instead of invoking a native destroy witness on unproven guest
  bytes. This can leak memory; it is limited to the exact storage objects whose
  value walk failed. The general strict/report-only policy is unchanged.
- Rebuilt the x86_64 Hao runtime with this compile-time option and verified the
  release patch applies cleanly to the pinned upstream commit. Installed it
  into the Xcode bundle after macOS administrator authorization; the prior
  runtime is retained as `libhao.dylib.pre-settings-quarantine-20261204`.
  Installed UUID: `B215DD66-E7AE-311A-9DD7-3B00E14A8715`; strict code-signature
  verification passes.
- Restarted Xcode through its existing LaunchAgent as PID 17161. It remains
  alive after logging an unresolved `_objc_debug_tag60_permutations` import in
  `SymbolicationDT`. Opening Settings then crashed Xcode again, even though the
  unresolved `SymbolCache` storage was retained as intended. The same run
  emitted a second concrete warning: Optional callback nil entries exceeded
  `HAO_SWIFT_MADE_RING` (64), so a callback result could keep guest encoding.
- Added a second Xcode-only compatibility option that raises this per-thread
  ring to 4096 entries. The added storage is about 160 KiB per HAO thread; it
  keeps the callback result conversion records instead of dropping entries.
  It does not change the default ring size in ordinary Hao builds.
- The host x86_64 Swift value fixture passes. The broader guest `svpolicy`
  test is inconclusive on this Intel machine: its native ARM reference
  binaries cannot run here, and the translated run did not match the
  unavailable native baseline. The 4096-entry build is not installed yet.

## Xcode System Components works through Hao (2026-12-04)

- The user confirmed that Xcode 27.2's System Components installation now
  proceeds without the former `DisableLV` / installation-service connection
  error. This supersedes the earlier 2026-12-03 `PKInstallErrorDomain 201`
  failure notes below. The user has not yet reported the final completion
  result, so package installation is recorded as in progress, not complete.
- The successful local launch uses the currently embedded Hao runtime built
  from the pinned source plus `xcode27-tahoe.patch`, with
  `ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1`, a verified guest root, and
  `--keep-library-validation`. Keep all of these settings. In particular,
  preserve library validation and guest image signature/page-hash checks.
- Xcode was started as PID 6220 by the on-demand LaunchAgent in `gui/501`.
  This avoids the `HIServices.RegisterApplication` abort seen when the Xcode
  executable is launched directly as a Codex/Terminal child. HAO's report-only
  SwiftUI representation audit emitted warnings during onboarding but did not
  stop this process.
- `scripts/launch-xcode.sh` now reproduces this launch context by creating an
  on-demand LaunchAgent plist in the persistent Application Support directory
  and bootstrapping it into the current user's GUI domain. It is intentionally
  outside `~/Library/LaunchAgents`, so Xcode will not auto-launch at login.
  `scripts/install.sh` now uses this same launch script after placing the app.
- The Xcode package UI remains the installation path. Do not install internal
  packages manually, alter Apple's installer service, re-sign or lipo-replace
  the embedded Xcode executable, or change the working Hao settings.
- The public release remains `not_ready`: the reported successful UI
  connection is not yet a completed component install or full installer
  acceptance, and the 26.7.4 full-bundle skeleton release has not been
  independently accepted. No GitHub commit or push was made.
- The 2026-12-04 01:30 report (PID 6659, Xcode 27.2 on 26.7.4) confirms that
  opening Settings from an already-open project hits the same native SwiftUI
  `AXIsVoiceControlEnabled` abort and recursive AttributeGraph layout seen from
  the welcome screen. The stack returns through Hao's Objective-C bridge at
  `NSWindow setContentSize:`; its loaded `libhao.dylib` UUID is still the
  pre-fix `F4A93F83-9DB5-3885-910D-0F0441E0D416`.
- Added a narrow, per-Hao-thread reentrancy guard for `NSWindow
  -setContentSize:`. It skips only a nested call to this void setter while the
  outer call is active, logs that fallback once, and lets the outer AppKit
  layout finish. Other SwiftUI errors and values are not suppressed. The HAO
  runtime rebuilt successfully with UUID
  `BDFE96FA-D9FF-38FA-9AA2-E5C0BB768FDF`, passed strict ad-hoc signature
  verification, and was copied into the Xcode bundle. The fresh LaunchAgent
  process PID 7778 loaded after the old PID 6659 crashed and continued through
  WebKit, AuthKitUI and VFX initialization. The Settings click has not yet been
  retested with this runtime. The release manifest remains `not_ready`.

- Follow-up analysis: the saved PID 6659 crash was loaded with the prior Hao
  UUID, so it cannot establish that the PID 7778 runtime was the one tested.
  The new runtime also only guarded a setter that was already active; the
  stack can recurse during the first nested guest callback. Expanded the local
  fallback to skip `NSWindow -setContentSize:` at HAO callback depth > 1. This
  intentionally risks a stale/default window size to preserve the app process.
  Rebuilt as a local experiment (UUID `4E2AC6C5-F224-309E-98C5-C6AF83DE637F`),
  signature-verified, and installed in the Xcode bundle after macOS admin
  authorization. It is not a generally safe fallback and does not change the
  release state (`not_ready`). Fresh LaunchAgent process PID 8013 loaded the
  updated bundle; see the subsequent user-reported Settings abort below.

- The user then opened a project and reported that opening Settings still
  crashes. PID 8013's log confirms the new fallback did run at HAO depth 4
  (`NSKVONotifying_NSWindow`) and then registered `IDESettingsPanel`; launchd
  now records the process exited with `SIGABRT`. No matching new `.ips` report
  is present yet, so the exact post-fallback crash frame is unavailable.
- A fresh read-only `hao-embed --scan` of the installed Xcode 27.2 bundle finds
  305 remaining arm64-only `LC_MAIN` executables. Examples include
  `IDEInstallService.xpc`, `Xcode Service.app`, `DeviceHub.app`, and many
  toolchain/SDK helpers. None is named Settings. These are real outstanding
  embedding gaps for helper/tool operations, but the observed Settings failure
  is in the Xcode process's SwiftUI/AttributeGraph layout path; the scan alone
  does not explain that in-process abort. Do not mark the UI crash fixed or the
  Xcode bundle fully embedded.
- The earlier pre-upgrade Settings state is now identified. On macOS 26.7.2,
  PID 17823 started at 16:14:45 and ran for about five minutes before its
  16:19:48 crash. The user had reached Settings → Components; the crash report
  is from the subsequent Info action. It loaded HAO UUID
  `42EAF143-710B-3201-B493-4D2BE3F77A98`, which is preserved in
  `dist/prebuilt-tahoe-f3abab48`. This is the known state where the Settings
  window and Components list opened, while the Info detail still crashed.
- Later on that same macOS 26.7.2 installation, PID 5117 (17:24) and PID 6722
  (19:17) crashed while opening Settings with HAO UUID
  `6B3D9335-B03D-3891-9AAA-703C890385C4`. The 6B3D runtime followed the added
  `layoutIfNeeded` re-entrancy guard; the older 42EAF artifact predates that
  guard. At 19:17, Xcode had `IDELastViewedSettingsPane=IDESourceControlUI.SettingsPane`,
  and HAO logged unresolved `NavigationLinkPresentedValue` values from that
  pane. The pane used by PID 5117 is not recorded. Therefore the Settings-open
  crash existed before upgrading macOS, but the older 42EAF run did get farther.
- The 26.7.4 update changed the loaded SwiftUI, SwiftUICore, AppKit and
  CoreFoundation binaries/cache UUIDs while AttributeGraph retained its UUID.
  Both macOS versions show the same `AXIsVoiceControlEnabled` and recursive
  AttributeGraph failure family. The OS update may have changed the failure
  point, but it was not the first time Settings crashed.
- The old 42EAF build predates the `layoutIfNeeded`/`setContentSize` guards;
  6B3D and later runtimes include them. This is a concrete implementation
  difference worth testing against the archived build, but the reports do not
  prove that the guard caused the change in behavior. The current 305 missing
  helper executables are insufficient to explain the in-process layout crash.
  The host shared-cache UUID also changed from `21FB8708…` on 26.7.2 to
  `196F3301…` on 26.7.4, while the HAO runtime was rebuilt against the newer
  cache.
- A direct attempt to use the exact archived 42EAF binary on the updated
  26.7.4 host was not equivalent to the earlier working setup: it aborted in
  `libclang.dylib` during guest initialization at host `malloc_zone_error`.
  The launch log showed that this binary ignored `HAO_GUEST_ROOT` in the
  library-validated process. The historical source patch already allowed
  guest-root use in `guest_sig.c`, but its older `aot_policy.c` still rejected
  the variable before it reached that code. A local compatibility rebuild
  added the same narrow guarded-process policy exception used by the current
  patch, preserving per-image signer and page-hash checks. Runtime UUID
  `E09F4E02-94DF-37D4-AA00-0FD5B9B66163` then started without a project and
  loaded `libclang`, WebKit, AuthKitUI, VFX, ImageKit, SourceEditor, and
  SourceModel; LaunchAgent PID 15293 remained alive at the last check. This
  is a repaired historical-code comparison build, not the exact archived
  binary. The user has not yet confirmed the visible window or retried
  Settings, so do not mark the UI issue fixed.
- Comparison with the earlier Settings opening: the user confirms that a
  Settings window was visibly open in an earlier run. The matching retained
  26.7.2 report identifies HAO UUID `42EAF143-710B-3201-B493-4D2BE3F77A98`;
  that run reached the Components list, while opening its Info detail crashed.
  The current attempt is on macOS 26.7.4 (25G424), uses runtime
  `B215DD66-E7AE-311A-9DD7-3B00E14A8715`, and starts through the
  Welcome/onboarding callback before
  the project is opened. Its log records unresolved SwiftUI onboarding values
  before `IDESettingsPanel` loads. The earlier saved
  `IDELastViewedSettingsPane=IDESourceControlUI.SettingsPane` was removed; the
  current preference is unset. `DVTEnableStructureLayoutCycleDetection` is
  enabled now, but earlier tests with it enabled still crashed. The most
  plausible recorded difference is the startup/UI state (Welcome first versus
  entering through an already-open project), not a proven missing Settings
  executable. Treat this as a hypothesis until a crash report from the current
  runtime is available.

## macOS 26.7.4 and resumable installer work (2026-12-04)

- The host is now macOS 26.7.4 (25G424). The release template records the
  current x86_64h cache UUID `196F330150DA380B8364BE52D4538D1B`; no matching
  complete Hao skeleton archive has been accepted for 26.7.4, so a full-bundle
  release embed remains blocked. A matching scratch skeleton was generated
  for the Xcode main executable only and used for the local GUI experiment;
  `status=not_ready` remains correct.
- Xcode 27.2+27B52 finished downloading to `~/Downloads` as a 2,045,843,072
  byte XIP. The installer cached it by hard link; the original and cached
  archive have the same inode and SHA-256. `xcodes` unpacked Xcode to
  `/Applications/Xcode-27.2.0.app` and reached its final macOS administrator
  password step; that prompt was cancelled, so xcodes' post-install workflow
  did not finish. The XIP remains cached for retry.
- The Xcode finder now requires Apple's intact ARM64 launcher signature, so
  the previously embedded/ad-hoc bundle is not mistaken for a pristine source.
- Signature commands in this restricted shell report `CSSMERR_TP_NOT_TRUSTED`
  for Xcode 27, Xcode 26, and even system apps; `security` also reports that no
  keychain is available. These results do not isolate an Xcode defect. Hao's
  own CodeDirectory verifier reports the Xcode 27 launcher page hashes valid,
  and xcodes had passed its signature/security-assessment stage before asking
  for the administrator password. The installer now preserves a same-version
  app carrying Apple's Team ID if the OS trust check cannot complete, rather
  than deleting it based on an indeterminate error.
- Installer runs now use an exclusive PID lock, recover a stale lock after a
  terminated run, and record phase checkpoints. A completed embedding phase is
  recorded to prevent a retry from translating that same app a second time.
- Smaller Hao and xcodes helper downloads retain `.part` files and use curl's
  range continuation. Verified archives and extracted payloads are reused.
  Guest-cache retries retain atomically completed files; an in-progress file
  is not guaranteed to resume at its byte offset.
- The SwiftUI installer labels the action as start/resume and displays the
  last checkpoint. The release gate still disables installation because no
  matching Xcode 27.2 / macOS 26.7.4 Hao release has passed acceptance.
- The local embedder now reads entitlements from Hao's parsed ARM CodeDirectory
  after validating its page hashes. `codesign -d --entitlements` omitted the
  source Xcode 27 plist, which had silently stripped
  `com.apple.private.system_installd.connection` from the generated x86 slice.
  The new scratch x86 slice contains that entitlement and Xcode's application
  identifier plus `allow-jit`; it has no DisableLV entitlement. This does not
  provide Apple's signing Team ID or prove that installd will authorize it.
- That main executable was embedded into the installed app for a local attempt.
  Direct launch then aborted during an ARM-only framework initializer in
  `malloc`; logs also showed unresolved imports such as
  `_objc_debug_tag60_permutations` and `_UACursorGetScale`. No Components UI
  install was reached. The crash report is from macOS 26.7.4, PID 3635.
- The runtime build option `ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1` is implemented
  in the pinned Hao source and permits a library-validated main process to use
  a guest root while retaining per-image signature/page-hash validation. A
  separate 12-job build with that option completed, but could not be deployed
  after the second macOS administrator prompt remained pending. The app still
  has the prior runtime; the temporary admin script is
  `/private/tmp/intel-hao-embed-main.sh`.
- This is a local repository update only; no commit or push was performed.

## Restore Xcode Components GUI launch path (2026-12-03)

- The user reports that yesterday Xcode's Components installation succeeded
  through the Hao-embedded route without running Apple's packages manually.
  The error returned after moving to macOS 26.7.4.
- A first retry launched an alternate ARM guest runner and failed on the
  unresolved ARM-only `_objc_debug_tag60_permutations` import. That route is
  not used for the current Xcode UI launcher.
- Signing only the x86_64 slice and then lipo-merging it made taskgated reject
  the universal Xcode executable. Signing the whole universal executable
  removed that immediate rejection but changed the ARM slice's CDHash without
  updating Hao's `__hao_slice` binding. The launcher then refused to start.
- Fixed the signing order in the embedder flow: `hao-embed` now accepts
  `--keep-library-validation` for the Xcode main executable. This omits
  `DisableLV` while retaining `allow-jit` and the hardened runtime signature.
  The kernel therefore enables library validation at exec. The installer no
  longer runs a post-embedding codesign step, and it rejects a stale prebuilt
  embedder that lacks the new option.
- Applied this option to the installed Xcode 27.2 main executable using the
  local Hao embedder. Hao verified the ARM CDHash binding and entered Xcode's
  `main` and WebKit initialization phases. The resulting x86_64 slice has
  Hardened Runtime and `allow-jit`, with no DisableLV entitlement. This is
  launch progress; a stable visible GUI and a successful UI package install
  have not yet been confirmed. No package was installed manually.
- `scripts/xcodebuild-hao.sh -version` now falls back to the local Xcode-targeted
  Hao build when no prebuilt runtime is installed; it returned Xcode 27.2,
  build 27B52. A released installer still needs a prebuilt payload containing
  the patched embedder and CLI.
- The installed app could not be registered from the restricted agent process:
  LaunchServices returned `kLSServerCommunicationErr` (`-10822`), and `open`
  then reported `kLSNoExecutableErr`. Running `lsregister -f` and `open -n`
  outside that sandbox succeeded without changing Spotlight settings. The
  fresh launcher run (PID 1711) reached Xcode's main and WebKit initialization;
  no later crash report appeared during this check. The Components UI error
  still needs a fresh user-triggered install attempt.

### Components installation error confirmed (2026-12-03)

- The retry reproduces `PKInstallErrorDomain Code=201` while installing
  Xcode's FLE packages. Unified log shows Xcode opening `com.apple.system_installd`,
  receiving `XPC_ERROR_CONNECTION_INTERRUPTED`, then failing to establish the
  installation-service connection.
- Signature inspection identifies a missing authorization context: the
  Xcode 27 ARM and x86 slices are both ad-hoc signed and expose only
  `com.apple.security.cs.allow-jit`; there is no Apple Team ID. The installed
  Xcode 26 executable is Apple-signed (Team ID `59GAB85EFG`) and carries
  `com.apple.private.system_installd.connection`. Therefore
  `--keep-library-validation` removed one possible blocker but did not restore
  the system installer trust/entitlement path. No packages were installed in
  this retry.
- `scripts/embed-xcode.sh` now refuses to re-embed an already modified Xcode
  executable. The original Apple-signed binary and its entitlements must be
  intact before an in-place embed; restoring them requires Apple's official
  Xcode download. The GUI installation path is not represented as working
  until the privileged installer accepts the translated process.
- Searched Downloads, Desktop, local caches, project staging, and mounted
  volumes for an original Xcode 27 archive; none was found. `xcodes` attempted
  the official 27.2 download but its saved Apple ID authentication was rejected
  before transfer. No partial XIP was left behind; a local Apple sign-in is
  needed before the source can be restored.

## Latest Settings crash and iOS 26.5 runtime attempt (2026-12-03)

- The latest Xcode 27.2 report is PID 6722, launched through the installed
  Hao launcher on macOS 26.7.2. Opening Settings from the Open Project window
  again aborts in native SwiftUI `AXIsVoiceControlEnabled`, with recursive
  `SwiftUICore`/`AttributeGraph` frames and Hao's callback bridge below
  `NSWindow setContentSize`. The loaded Hao UUID is
  `6B3D9335-B03D-3891-9AAA-703C890385C4`. The prior `layoutIfNeeded`
  re-entrancy guard did not prevent this crash; do not treat it as fixed.
- At the same timestamp, Hao logged unresolved `Optional<SwiftUI.NavigationLinkPresentedValue>` values in the
  `IDESourceControlUI.SourceControlSettingsView.body` callback. The values were
  passed through under report-only policy, not converted. Xcode preferences
  confirmed `IDELastViewedSettingsPane=IDESourceControlUI.SettingsPane`, which
  matches the callback. That one preference was removed so Xcode can reopen
  Settings at its default pane; this is a targeted workaround, not a fix for
  the underlying SwiftUI value representation. A fresh LaunchServices run
  (PID 1929) is now progressing through framework registration; the Settings
  interaction still needs a fresh manual confirmation.
- `/Library/Developer/CoreSimulator/Profiles/Runtimes` is absent, so no
  system-installed simulator runtime was confirmed. The user account has
  twelve iOS 26.5 simulator device records, using about 13 GB; preserve those
  device data until the user asks to remove them.
- The root volume now reports 67 GB free. The official Xcode 26.5 command
  found the iOS 26.5 Universal Simulator (23F77), size 10.6 GB. The download
  reached only 621 KB over several minutes, so it was stopped. An
  out-of-sandbox `networkQuality` check measured 1.177 Mbps and timed out
  contacting Apple's `mensura.cdn-apple.com`; this points to a network/CDN
  path problem, not a disk-space or simulator-registration error.
  An Apple Developer Forums user reports that disabling Wi-Fi Low Data Mode
  fixed a similar Xcode 26.6 runtime download, but this has not been tested on
  this machine.
- Next: restore a reliable connection to Apple's CDN (check Wi-Fi Low Data
  Mode or use a faster network), resume the same official Xcode 26.5 download,
  and verify runtime registration with Xcode 26.5's native `simctl`. For the
  Settings crash, add targeted callback/Swift-value diagnostics around the
  `setContentSize` boundary before changing the runtime again; the current
  report does not justify another generic recursion guard or a zero-value
  fallback.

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


## Xcode 27.2 remaining helper embedding (2026-12-04)

- Reused the current Xcode 27.2 bundle and locally built Hao x86_64 stub; the
  already embedded main `Xcode` launcher was left untouched. A fresh
  `hao-embed --scan` found 305 remaining arm64-only executable images.
- Added `scripts/embed-remaining-xcode.sh` for resumable in-place helper
  embedding. It rescans on every run, uses up to 12 workers, serializes files
  sharing a destination directory or hard-link inode, and uses a root-owned
  temporary directory for signing work. An initial run failed before modifying
  binaries because the administrator shell inherited the user's private
  `TMPDIR`; the corrected retry embedded all 305/305 successfully.
- A fresh post-run scan returned zero arm64-only executable paths. Sampled
  DeviceHub, `debugserver`, `swift-frontend`, and the main Xcode launcher all
  contain x86_64 slices. This establishes embedding and architecture coverage,
  not successful Xcode Settings rendering or general IDE stability; that still
  requires a fresh launch and targeted runtime testing.

## Settings crash: variadic appendFormat bridge (2026-12-04)

- The latest Hao log localizes the abort to AppKit's unsatisfiable-constraint
  exception formatting: `-[__NSCFString appendFormat:]` receives a `%@` object
  value `0x410`; CoreFoundation then faults in `objc_opt_respondsToSelector`.
  This is a concrete Objective-C variadic bridge failure, separate from the
  remaining Swift-value audit reports and not evidence of another missing
  executable (the post-embed scan found none).
- Compared the local Rebar upstream (`.work/rebar/objc.h`): its
  `variadic_send` handles `appendFormat:` by formatting with
  `initWithFormat:arguments:` and appending the completed string. Ported that
  approach to HAO for `NSMutableString -appendFormat:` and
  `NSString -stringByAppendingFormat:`. Overrides are covered because they
  still use the host's variadic ABI; formatted strings are passed to the
  nonvariadic append selectors.
- Rebuilt HAO x86_64 `libhao.dylib` (UUID
  `3F77325C-C324-3F72-81B7-E72F3F10DFD9`). The guest `objcva.m nsformat`
  section ran through HAO interpreter and produced correctly formatted
  `appendFormat:`, `stringByAppendingFormat:`, long-double, and assertion
  outputs. The native ARM64 comparison portion cannot execute on this Intel
  host (`Bad CPU type`).
- Updated `patches/hao-runtime/xcode27-tahoe.patch` so release builds include
  the fix. Installing into `/Applications/Xcode-27.2.0.app` is still pending:
  the managed shell cannot write the root-owned bundle and `sudo -n` has no
  cached credentials. The ready-to-run admin command is
  `/private/tmp/install-hao-lib.sh`; after it completes, restart the HAO
  LaunchAgent and retest Settings.

### Follow-up on upstream compatibility

- Rebar also handles the two variadic `NSAssertionHandler` methods explicitly.
  Hao now uses the declared signatures to format the guest arguments before
  invoking the original Foundation handler. This preserves the exception and
  the source location. Temporary strings use the autorelease pool so a native
  exception can unwind the call.
- Liberator's Objective-C bridge independently uses the format-then-append
  approach. Maclator runs ARM dyld and the ARM userland together. Its JIT
  interpreter fallback shares that guest state, so it cannot be dropped into
  Hao's native Objective-C or Swift calls.
- The new Hao library is `C6AB484B-30AC-3087-8572-54B42BF34CA2`. The existing
  `nsformat` fixture matched native x86_64 for both append selectors and both
  assertion descriptions in JIT and interpreter modes. The full output had
  one expected architecture difference in hexadecimal long-double formatting.
- The next GUI run should use the checks in [TEST_PLAN.md](TEST_PLAN.md).
  Earlier logs showed untracked Swift Optional writes and pending simulator
  XPC replies. Neither was established as the cause of the last Settings
  crash. These remain separate checks when exercising the GUI and toolchain.
- A later HAO fault trace (PID 1688) showed the same variadic Objective-C path
  failing in `DVTFoundation` while Foundation formatted an object argument:
  guest `x3=0x400000003` reached native `objc_opt_respondsToSelector` without
  conversion. Built the targeted append bridge as UUID
  `8C3B7723-A9DE-357E-B485-0D3CE91DB004`, verified its code signature and SHA-256,
  then installed it atomically after administrator authentication. The prior
  runtime is retained as `libhao.dylib.pre-append-format-20261204`. The
  LaunchAgent is running as PID 2933. The user reports Components → Info now
  stays open and the Codex component installed; simulator download remains at
  “Preparing”.

## Intel simulator host-framework fallback (2026-12-04)

- The installed Xcode 27.2 `CoreSimulator.framework`, `CoreDevice.framework`,
  `CoreDeviceUtilities.framework`, and `ROCKit.framework` host binaries are
  arm64e-only. Xcode 27.2's own System Resources payload has the same limit.
- The local Xcode 26.5 System Resources payload contains x86_64 slices of
  those frameworks and of `CoreSimulatorService`. Their framework versions
  match the Xcode 26.5 host stack, so this is a compatibility overlay for
  older simulator runtimes, not a way to run an ARM-only iOS 27 runtime.
- A launcher-local `DYLD_FRAMEWORK_PATH` would not reliably affect the
  launchd-started simulator service, which links to fixed system paths. That
  first design was discarded before installation.
- Added `scripts/install-intel-simulator-host-frameworks.sh` as a local-only
  experiment to copy five signed framework bundles from a local Xcode 26.5 package into
  `/Library/Developer/PrivateFrameworks`. It retains the current 27.2
  framework folders in a dated backup and leaves the Xcode 27 package receipt
  intact. Added `scripts/restore-xcode27-simulator-host-frameworks.sh` as the
  rollback path. The public one-click install flow does not invoke this step.
- The user reports that the Codex component installs and Components → Info no
  longer crashes. The iOS 26.5 simulator download remains at “Preparing”. A
  CoreSimulatorService crash report from 14:09 shows the Intel service cannot
  load system `ROCKit.framework`: the available image is arm64e-only. A fresh
  architecture check confirms CoreSimulator, CoreDevice,
  CoreDeviceUtilities, and ROCKit are universal x86_64/arm64e. The installed
  DVTDownloads still lacks x86_64, so the five-framework fallback is
  incomplete. Its marker lists only four frameworks and is stale. No simulator
  runtime is confirmed installed.
- The public one-click installer no longer searches for or requires a local
  Xcode 26 app, and does not replace system frameworks with files from another
  Xcode release. A legacy host-framework overlay script remains only as a
  local experiment, outside the GitHub installer path.
- After that fallback was installed, an Intel `simctl list runtimes` probe
  loaded the universal CoreSimulator binary but aborted on the next missing
  host slice: `/Library/Developer/PrivateFrameworks/DVTDownloads.framework`
  was arm64/arm64e-only. The local Xcode 26.5 package has a signed x86_64,
  arm64, arm64e DVTDownloads image. The fallback and rollback scripts now
  include that fifth framework; it still needs installation after Xcode quits.
- Tested Xcode 27's CLI through `scripts/xcodebuild-hao.sh` with
  `-downloadPlatform iOS -buildVersion 26.5 -architectureVariant universal`.
  Apple's documented universal variant targets Intel and Apple silicon. Both
  normal install and `-exportPath ~/Downloads` attempts reached `Finding
  content...`, then failed with `Unable to connect to simulator` after the
  CoreSimulatorService connection became invalid; no runtime file was
  exported. The option itself is accepted, but the native host service is the
  blocker. This is the intended Xcode 27-only download route for the GitHub
  installer once the host service can start without Xcode 26 payloads.
- The iOS 27.2 simulator remains `Unavailable` on this Intel host. Treat that
  as unsupported for now; do not download it or claim this fallback enables
  it. Translating and distributing a compatible iOS 27 runtime is deferred
  future work; an Intel-compatible iOS 26.5 runtime is the relevant test.
- Installed the verified `C6AB484B` library into the Xcode bundle after
  macOS administrator authentication, retaining the previous library.
  LaunchAgent PID 12050 passed the guest main entry point. The Settings click
  still needs a result from this run.

- PID 12050 exited with SIGABRT when opening Settings. The macOS unified
  log shows SwiftUI's `AXIsVoiceControlEnabled` failing to load
  `DictationServices`. Dyld named Xcode's native `ModelIO` and its ARM-only
  `USDLib_FormatLoaderProxy_Xcode` dependency. The earlier Objective-C
  formatting fault was absent from this stack.
- An isolated native loader probe reproduced the missing Intel slice. Adding
  the Intel slice from the local Xcode 26 proxy allowed both Xcode 27's
  ModelIO and DictationServices to load. The universal file preserves both
  slices byte for byte, including the original Xcode 27 ARM slice. Full
  Settings behavior still needs a run through the embedded launcher.

## Reproducing the earlier Settings window (2026-12-04)

- A diagnostic Xcode 26 proxy slice was briefly used to prove that the native
  `ModelIO` dependency graph could load when its ARM-only `USDLib` companion
  was given an Intel implementation. That file was restored to the original
  Xcode 27 ARM-only contents. It is not part of this project or installer.
- The source-only alternative of changing Xcode's dyld framework search
  environment was not verified and is not included in the HAO patch.
- Correction after checking the archived files: the matching retained log is
  `/private/tmp/hao-modelio.lwZGnJ/pre-proxy-launcher.log`, and it identifies
  Xcode PID 12050, not PID 12446. At HAO time 12484 it recorded the nested
  `NSWindow -setContentSize:` fallback at depth 4; at 12527 it registered
  `IDESettingsPanel` and logged its initializers. The file ends there for the
  Xcode process. This proves that the panel bundle loaded after the fallback,
  but does not prove that the window became visible or stayed open. No matching
  `.ips` crash report for PID 12050 was found in the retained DiagnosticReports.
- The separate `with-xcode26-proxy.log` run identifies PID 12306 and ends
  without an `IDESettingsPanel` registration. Its temporary proxy slice has
  already been restored and is not part of the project. There is no retained
  preference snapshot from the apparent PID 12050 run, so its selected pane
  and window geometry cannot be reconstructed. Current Xcode preferences have
  `IDELastViewedSettingsPane`, `NSWindow Frame IDESettingsPanel`, and
  `DVTEnableStructureLayoutCycleDetection` unset after cleanup.
- The fresh project-first LaunchAgent run was PID 12906 and loaded the
  A3D7BA6A runtime. Its log records a failed native `DictationServices`
  preload because Xcode's `USDLib_FormatLoaderProxy_Xcode` has no Intel slice.
  The installed A3D7BA6A library contains that preload and its log strings,
  but the current HAO source and release patch do not. The retained build log
  is dated 02:47 and `src/main.c` was last modified at 02:50, consistent with
  the preload experiment being removed from source after that library was
  built. The older PID 12050 log was created at 02:39, before A3D7BA6A was
  built, so its Settings-panel milestone came from a different runtime. The
  retained Xcode-bundle backup `.libhao-previous-6df215...` is UUID C6AB484B,
  timestamped 02:34; it contains the `appendFormat:` and nested resize guard
  strings but no DictationServices preload. Based on these timestamps, C6AB is
  the most likely runtime used by PID 12050, though the missing crash report
  means the exact loaded UUID cannot be proven from that run.
  Later in that same run it registered `IDESettingsPanel` and logged its
  initializers. The LaunchAgent then exited with `SIGABRT` (successive crashes
  is 2); no matching Xcode `.ips` report or crash stack was present at the time
  of inspection. This is the first retained project-first run where the panel
  registration and subsequent abort are tied to the same PID. It still does
  not prove whether the window rendered before the abort. The preload warning
  remains a separate lead, not proof of the Settings crash cause.
- No saved-state directory or historical preference backup for Xcode was
  found. The current Xcode preference plist was rewritten at 03:11 after the
  pane/frame cleanup; it cannot tell us which pane or window frame PID 12050
  had selected.

## Settings crash trace (2026-12-04)

- The latest supplied crash report fails during SwiftUI/AttributeGraph layout
  after `NSWindow setContentSize:`; its stack includes `AXIsVoiceControlEnabled`
  and recursive SwiftUI frames. It does not identify a missing Xcode binary.
- Added an opt-in `settings-trace` in the pinned Hao patch. At `HAO_VERBOSE=1`
  it records only Settings-related Objective-C classes and AppKit layout
  selectors, including HAO nesting depth and guest IMP, and suppresses output
  after 256 records. The launcher script now uses verbosity 1 for its explicit
  diagnostic mode; verbosity 3 had produced a 176 MB log before Settings was
  tested, and that generated log was truncated after stopping the experiment.
- Diagnostic runtime v1 (UUID `C0ECCED9-0581-3405-888C-0DF2CBE18688`) was
  installed by the user. Xcode opened and stayed alive through the click, then
  LaunchAgent recorded `SIGABRT`. The trace cap was consumed by build-settings
  class messages before it reached the relevant window calls; the log also
  grew with repeated Swift value reports.
- Narrowed the trace to actual Settings classes (excluding `BuildSettings`) and
  window/view layout selectors; raised the trace cap to 512. Capped Swift
  report-only diagnostics at 256 entries plus one suppression notice. Built
  diagnostic v2 (UUID `7BB712F1-5D75-3526-9242-41E6D55FECF3`), updated the
  pinned release patch and hash, and verified the complete patch applies to its
  pinned Hao base commit.
- Diagnostic v2 was installed via `osascript` with administrator privileges.
  LaunchAgent started Xcode as PID 21697 with `HAO_VERBOSE=1`. The Settings
  result for this run is pending. In the previous run, `IDESettingsPanel`
  reached its initializers before the process terminated with `SIGABRT`.

## Hao installed-service dry run after restoring Xcode 27 frameworks (2026-12-04)

- The user restored the original Xcode 27 host frameworks after testing the
  Xcode 26.5 overlay. `CoreSimulatorService` is again `arm64e`-only.
- Ran the pinned upstream `hao-prepare-installed` for that exact service in
  `--dry-run` mode. In the host environment (outside the command sandbox), its
  Apple-anchor signature check passed and it reported that it *would* prepare
  the arm64e slice with cdhash
  `eb62d837557b876c0c43412417321aa70f69a926`. No installed file or identity
  list was changed. A sandboxed `codesign` invocation had reported
  `CSSMERR_TP_NOT_TRUSTED` even for `/usr/bin/true`; that result was a sandbox
  artifact and is not evidence that the host's Apple signatures are invalid.
- Do not run the real prepare step yet. This checkout's integration notes and
  upstream security model require Hao-aware identity lookup in the host's
  system `Security.framework` for launchd/XPC clients to accept the embedded
  stub as the verified Apple service. The project does not install that
  protected system integration, and the expected
  `/Library/Application Support/hao/installed-identities` state is absent.
  This host also has neither `/usr/libexec/hao` nor `/usr/lib/hao`, while the
  upstream embed tool's default system-service stub loads its runtime from
  `/usr/lib/hao`. Embedding the executable alone would therefore leave both
  runtime loading and launchd/XPC identity validation unresolved; it is not a
  safe completion of the Google-proposed path.
- Next prerequisite: establish a supported, reviewable way to provide the
  installed-identity lookup to the actual host security image. Until then,
  keep the restored Xcode 27 service and do not claim the Components runtime
  download works under Hao.
- Also ran the real preparer against a complete copy of the XPC bundle under
  `/private/tmp` using its test `--root` and `--state` options. It produced an
  `x86_64 arm64e` executable, wrote the matching test identity row, and
  `hao-prepare-installed --check` accepted it. This validates the upstream
  transformation and manifest in isolation, not launchd or CoreSimulator.
  The generated stub links `/usr/lib/hao/libhao.dylib`; that system runtime is
  absent on this host. The temporary result is not installed or used by Xcode.
