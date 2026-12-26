# Experiment log and evidence ledger

This document records the experiment as an engineering history rather than a
claim that every proposed cause is confirmed. It is intentionally sanitized:
personal identifiers, Apple account details, full local usernames, project
names, raw crash dumps, and credentials do not belong in this repository.

## Evidence labels

- **Observed** means a command, UI action, or crash report directly showed it
  on the maintainer's machine.
- **Reproduced** means the same outcome was observed more than once. It still
  applies only to the recorded machine and build unless independently tested.
- **Hypothesis** means a technically plausible explanation that has not been
  isolated experimentally.
- **Rejected as a fix** means an intervention was tried but the end-to-end
  acceptance condition still failed. It does not imply the underlying idea is
  universally invalid.
- **Not tested** means there is no evidence for a claim either way.

## Target and provenance

The current payload targets one Intel Mac running macOS 26.7.4 build 25G424
and Xcode 27.2 build 25400.63.5 (27B52). Hao is pinned to commit
`f3abab48c2a6022c2bd1a24aede6ba42fdb7076e`, with the project patch recorded
separately. The exact dyld cache UUIDs and archive digests are in
[`TECHNICAL-GUIDE.md`](TECHNICAL-GUIDE.md#1-goal-and-support-boundary) and
`releases/prebuilt-tahoe.json`.

The machine was upgraded from macOS 26.7.2 to 26.7.4 during this work. A crash
captured before that upgrade must not be presented as a report from 26.7.4.
Similarly, system-wide simulator framework state changed during experiments;
this log does not assert what is currently installed on the host. Inspect the
machine before making any system-state claim.

## Chronology

### Release-flag Interface Builder and iOS asset probes (2026-12-11)

- **Observed:** A prior local candidate was built without the installer's full
  set of runtime definitions, so Library Validation ignored its guest cache
  and the process stopped at `CoreThemeDefinition`. That result did not test
  the later JSC/Interface Builder path.
- **Observed:** Rebuilding with
  `ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1`,
  `QUARANTINE_UNCERTIFIED_SWIFT_STORAGE=1`,
  `XCODE27_SETTINGS_NIL_RING=1`, and `XCODE27_IBTOOL_COMPAT=1` allowed the
  isolated minimal storyboard compile to pass. The candidate runtime SHA-256
  was `6dc12d9421f71d11db2b21bff42bb1cc98ac9e07fa4888e23f6c95e8012336c9`.
- **Observed:** An isolated iOS `actool` compile still failed. CoreSimulator
  reported missing device profile screen keys, no discoverable simulator
  device types/runtimes, and a disconnected `simdiskimaged`; `ibtoold` then
  faulted while CoreFoundation formatted an Objective-C argument.
- **Limit:** The storyboard result is a narrow pass only. The iOS asset
  compiler/runtime crash remains unresolved; no real iOS project build, archive,
  or updated runtime release has passed. The installed Xcode was not modified.

### Initial Xcode launch and GUI session

- **Observed:** Directly starting Xcode as a child of a headless agent/terminal
  sometimes aborted while AppKit registered the app. A representative earlier
  stack ended in HIServices `___RegisterApplication_block_invoke`,
  `GetCurrentProcess`, AppKit `NSApplication.sharedApplication`, and Hao's
  native call bridge. This is the reason the launcher now asks `launchd` to
  start the GUI process in `gui/<uid>`.
- **Observed:** A LaunchAgent-started Xcode process later reached the license /
  Continue flow, External Agent Access, What's New, project chooser, and an
  opened project. Some windows appeared late or remained absent while Xcode
  was still alive in the Dock.
- **Limit:** Reaching one UI screen is not proof that all later application
  startup, plugins, command-line tools, or project builds work.

### System Components UI

- **Observed:** The UI reported that Xcode could not connect to its installation
  service when the embedded stub had the Disable Library Validation state.
- **Observed:** After rebuilding/re-embedding with a stub that retained Library
  Validation and omitted `com.apple.security.cs.disable-library-validation`,
  Xcode's own System Components UI completed once. This was not a universal or
  repeated clean-machine acceptance test.
- **Boundary:** This project does not patch `DVTFoundation` or
  `com.apple.dt.Xcode.InstallHelper`, does not install Apple's internal
  packages manually, and does not change SIP or AMFI. The exact successful
  state is documented as a one-run observation, not as a guaranteed property.

### Beta 3 Xcode install-service entitlement comparison (2026-12-26)

- **Source comparison:** Beta 3 called `hao-embed` with
  `--keep-library-validation` and did not pass `--public-entitlements-only`.
  Its vendored `hao-embed` explicitly documented that Xcode's
  `com.apple.private.system_installd.connection` must survive for Components
  installation. The later public-only policy removed it.
- **Current fix:** The primary Xcode stub opts into preserving that single
  source entitlement. Other Xcode tools and helpers remain public-only. The
  validation script enforces that exact scope and rejects DisableLV.
- **Status:** The entitlement fixture and an isolated generated-stub check
  pass. A fresh Xcode Components UI attempt is still required to establish
  whether PackageKit accepts the rebuilt stub.

### Settings and SwiftUI

- **Observed:** Settings opened in at least one earlier run. In later runs,
  opening Settings crashed the app, both from a project window and in other
  startup states. The project therefore treats Settings as intermittent and
  unresolved.
- **Observed:** A 2026-12-03 report was from Xcode 27.2 on macOS 26.7.2 build
  25G332, process architecture x86_64, started in a launchd GUI session. The
  main-thread stack included SwiftUI `AXIsVoiceControlEnabled`, repeated
  AttributeGraph evaluation, AppKit constraint/layout and
  `NSSplitViewController` setup, `NSWindow.setContentSize:`, and Hao's
  `hao_sysv_call`/Objective-C message bridge and callbacks. The report also
  contained repeated VM allocation triage lines.
- **Interpretation:** The stack puts the failure during SwiftUI/AppKit view
  construction and native/guest boundary activity. It does **not** by itself
  prove that Voice Control, memory pressure, one plugin, or a particular Swift
  value is the root cause. `SIGABRT` and a bad address are symptoms, not a
  complete diagnosis.
- **Tried, not accepted:** Increasing the per-thread Optional nil-witness ring,
  adding bounded report-only handling for uncertified Swift storage, adding
  AppKit resize/reentrancy guards, growing the JIT thunk pool, and adding
  targeted diagnostics did not prevent subsequent Settings crashes. These
  changes remain experiments in the patch; none is a verified Settings fix.
- **Important distinction:** A failed guest value conversion must not be
  treated as harmless UI noise by default. Skipping a Swift destroy/copy
  witness can leak, corrupt, or invalidate the value. The fallback is bounded
  and diagnostic, not blanket exception suppression.

### Simulator and command-line paths

- **Observed:** iOS 26.5 was repeatedly left at Preparing/Installing in Xcode;
  iOS 27.2 appeared Unavailable on Intel. The runtime did not reach an
  accepted installed-and-booted state. This is outside the alpha scope.
- **Observed:** Installing Xcode System Resources from a local command line
  succeeded, but the user's required Xcode UI flow was separately achieved
  once as described above. The project does not use manual package installation
  as its product path.
- **Observed:** `xcrun simctl` under Hao printed unresolved imports including
  `_objc_debug_tag60_permutations` and `dyld_stub_binder`, followed by a fault
  in Hao's native bridge while `libclang` was initializing. The command ended
  with a segmentation fault and could not find `simctl`.
- **Observed:** Calling Xcode's `simctl` wrapper directly at another point
  reached the system CoreSimulator `simctl` binary and returned `Bad CPU type
  in executable`. These are distinct failure paths and should not be reduced
  to one missing simulator profile.
- **Tried, not accepted:** Local experiments replaced selected host frameworks
  with Xcode 26.5 Intel-capable versions, copied 124 device profiles, and
  adjusted simulator wrapper version guards. The user later restored the
  original host frameworks, and the repair procedure was subsequently run
  again. These experiments never yielded a completed Xcode runtime download
  and boot. The current host state is unknown without inspection.
- **Tried, not accepted:** Stopping the launchd service with `launchctl stop`
  alone did not clear a lingering `simdiskimaged`. A later explicit SIGTERM
  plus process check allowed the local repair script to proceed. This is an
  operational observation, not a recommended normal simulator recovery step.
- **Conclusion:** A simulator path needs compatible client libraries,
  CoreSimulatorService and its full dependency graph, architecture-aware
  MobileAsset selection/verification, launchd/XPC identity, runtime
  registration, and device boot. Copying device profiles or changing version
  checks alone cannot satisfy that contract.

### Other developer tools

- **Observed:** A sample project smoke build reached asset/interface tools and
  failed around `actool`/`ibtoold`; a successful Xcode project build has not
  been demonstrated.
- **Observed:** Icon Composer appeared to run in one smoke-test attempt but
  other attempts failed on an ARM-only CoreSVG dependency. Record this as
  inconsistent, not supported.
- **Observed:** Instruments encountered an ARM-only USDLib proxy. DeviceHub
  encountered a Swift metadata/callback crash. These remain unsupported.
- **Hypothesis:** Additional failures may arise from private framework slices,
  Swift ABI/value metadata, callback lifetime/stack handling, dyld imports,
  XPC service identity, or host-vs-guest framework selection. Each requires a
  minimal reproducer and evidence from the failing process; no broad
  compatibility guarantee follows from these possibilities.

### Packaging and release work

- **Observed:** The installer has checkpointed user-support storage, log
  output, a GUI launcher, a bundled Hao build/archive, and checksum-pinned
  helper tools. A completed XIP may be reused on rerun; an interrupted XIP
  transfer is not guaranteed to resume at a byte boundary.
- **Observed:** The current alpha package was deliberately kept for USB testing
  and was not installed on this Mac after the user declined local installation.
  A second-Mac USB acceptance run remains pending.
- **Observed:** The local keychain had no valid Developer ID signing
  identities. An unsigned preview is not a public-ready distribution. The
  implemented release path still requires Developer ID Application,
  Developer ID Installer, notarization, stapling, and acceptance on the
  second Mac.
- **Boundary:** Do not publish Xcode, Apple system packages/frameworks, Apple
  restore images, dyld caches, or simulator runtimes. Keep raw crash reports,
  personal identifiers, credentials, and machine-specific backups out of
  GitHub.

### Installer startup diagnosis (2026-12-05)

- **Observed on the maintainer's Intel Mac:** The read-only installer preflight
  passed host validation on macOS 26.7.4 and then rejected the only discovered
  Xcode 27.2 bundle because `Contents/MacOS/HaoRuntime` was already present.
  The finder correctly treats an embedded app as unsuitable input for another
  embedding pass. It stopped before guest-cache work, downloads, or Xcode and
  system changes (finder exit 2).
- **Change:** Normal installation now explains this source-selection failure
  and falls through to a cached Xcode XIP or the bundled `xcodes` helper's
  authenticated Apple download flow. A completed XIP is retained under the
  installer support directory and reused on rerun. The diagnostic-only
  preflight now exits before creating installer state or a lock and never
  downloads or changes Xcode. Unexpected shell failures now report the
  current installer phase, exit status, source line, and failing command so a
  later USB run can identify the exact post-host-validation failure.
- **Additional guard:** The installer now checks the manifest-pinned macOS
  version/build before downloads and requires the pinned Xcode version/build.
  A same-version/different-build Xcode is preserved and rejected. The local
  host passed the exact 26.7.4 / 25G424 check; the source finder still returned
  exit 2 because the only matching bundle is Hao-embedded, as expected.
- **Not established:** This local result does not prove that the separate USB
  Mac's earlier `host validated` / exit 1 had the same cause. Its timestamped
  installer log is still needed to identify that exact failure. The normal
  replacement/download path has not been run on this Mac because it would
  replace the current Xcode bundle.

### Preview 18 package and USB handoff (2026-12-05)

- **Observed:** The preview app's GUI read-only preflight completed with exit
  0 in a normal macOS Terminal context. It validated host 26.7.4 / 25G424,
  found the pinned Xcode 27.2 XIP in the user cache (2,045,843,072 bytes),
  found the Hao archive and bundled `ipsw` helper, and stopped before any
  downloads or Xcode/system changes. Because the only installed Xcode is
  already Hao-embedded, the pristine-source finder rejected it as expected.
- **Correction:** The preflight initially looked for `ipsw` at the source-tree
  path rather than its packaged `InstallerPayload/tools/ipsw` path. That
  produced a false blocker. The check now follows the same tool-path fallback
  as the installer. The GUI preflight passed after rebuilding Preview 17.
- **Correction:** The XIP plan log originally implied that the read-only
  lookup had verified the archive signature. It had only checked the cached
  filename and size. The log now explicitly says signature validation remains
  for `xcodes`/macOS during installation, before expansion. Preview 18 was
  rebuilt and its GUI preflight passed with the corrected wording.
- **Observed:** All 17 shell scripts packaged in Preview 18 passed `bash -n`,
  as did the PKG postinstall script. The package payload contains the pinned
  `ipsw` and `xcodes` helpers; source and package checksum checks passed.
- **Observed:** The mixed source archive contains `source/hao-runtime`,
  including its license/notice and source tree. The handoff README now renders
  the version from the actual package name. The handoff builder derives the
  version from an explicit package argument or selects the newest local PKG,
  rather than relying on a stale preview number.
- **Artifact:** Preview 18 PKG SHA-256 is
  `ba53c5ed6f4b9ac7530ad520d64811c8a82c4cfe30c290ada78e5c306dcd4801`;
  the matching source archive digest is recorded in that handoff's
  `SHA256SUMS` file so the log does not embed a stale digest of itself.
- **Not established:** XIP authenticity was not verified during read-only
  planning; the XIP installer path delegates that check to `xcodes`/macOS.
  The Preview 18 PKG is unsigned, was not installed on the maintainer Mac, and
  has not been accepted on the second Mac. Invoking “Show Xcode in Finder” did
  not produce an AppleScript error in the installer UI; Terminal completion
  was not independently observed. No public upload was made.

## Decisions that prevent repeating unsafe or misleading experiments

1. Preserve an untouched Apple XIP as the restoration source before embedding.
2. Do not feed a Hao-modified Xcode executable back into the embedding tool;
   restore pristine Xcode first if installation state is ambiguous.
3. Keep Library Validation enabled for the launcher stub. Do not hex-patch
   Xcode/helper checks, weaken SIP/AMFI, or spoof Apple signing identity.
4. Do not use Xcode 26 host frameworks or local repair scripts as an
   installer dependency. They did not fix the end-to-end simulator flow and
   would make the release depend on another Apple product.
5. Do not claim that every scanned binary is pretranslated. Skeleton coverage,
   successful app launch, and executed JIT/AOT coverage are different metrics.
6. Treat each GUI action as an individual acceptance test. “Window visible,”
   “Settings open,” “component install finished,” “project builds,” “runtime
   installed,” and “simulator boots” are separate outcomes.

## What would change the status

For Settings: a repeatable opening and navigation test across fresh launches,
with a new timestamped report after each test and no crash, on the pinned
runtime and host.

For a simulator: a GUI-initiated runtime download that completes, is listed as
installed by the matching Xcode toolchain, creates a device, and boots it;
record the runtime artifact identity and all host service/framework versions.

For the installer: a clean second-Mac USB installation, in-app Terminal action,
recovery/rerun test, app launch, and source/package checksum verification.

For public distribution: all preceding product claims scoped accurately, valid
Developer ID signatures, notarization/stapling, and a tested release artifact.

### x86_64-only host cache fallback (2026-12-09)

- **Issue evidence:** Issue #1 reports that a MacPro6,1 / Xeon E5-2697 v2
  running macOS 26.7.4 has a plain `x86_64` dyld cache UUID
  `164556E0FBB33F218E754B0A728024FB`, while the distributed skeleton set is
  pinned to `x86_64h` UUID `196F330150DA380B8364BE52D4538D1B`.
- **Change:** The embed stage now uses the host's native cache identity. When
  the release payload does not match, it regenerates host-specific linker
  skeletons locally and validates coverage before the first Xcode write. It
  does not copy Apple's dyld cache into the project or package.
- **Status:** The mismatch fallback is implemented and described in the
  runbook. The maintainer machine has the pinned x86_64h cache; the issue
  reporter's Ivy Bridge / plain-x86_64 end-to-end embedding result is not yet
  available. This is not yet a claim that the reporter's Mac is fixed. OCLP
  root patches are not shown to cause the UUID mismatch.

### Swift plug-in server linker and embedding repair (2026-12-09)

- **Failure:** A second-Mac installer run stopped during Swift plug-in server
  embedding. Investigation showed that relinking this self-contained helper
  requires a native Intel Apple linker and SDK. Selecting tools implicitly
  through Xcode shims could pick an unsuitable toolchain.
- **Change:** `scripts/embed-xcode.sh` now explicitly tries the installed
  Command Line Tools first and the selected Xcode 27 toolchain second. It
  requires x86_64 clang and linker slices, a matching SDK, and a successful
  small native link before it changes the Xcode bundle. On the tested host,
  the Command Line Tools linker passed this smoke test; the Xcode 27 linker
  had aborted in the earlier direct attempt. If no candidate passes, the
  phase exits before Xcode mutation and asks for Apple's Command Line Tools.
- **Change:** The specialized Python embed step now emits complete child
  stdout/stderr on errors, handles an absent optional iOS platform/server,
  rejects symlinks escaping the Xcode bundle, and validates both the final
  architecture slices and the `__HAO_MAIN` segment.
- **Test:** In an isolated Xcode-like fixture, native CLT clang/SDK embedded
  a Swift plug-in server containing an ARM slice; the result had x86_64 and
  ARM slices and the expected self-contained segment. Shell syntax, Python
  compilation and `git diff --check` passed. A clean second-Mac installer
  acceptance run remains pending.

### Alpha17 preview3 local signing and notarization (2026-12-09)

- **Observed:** The local preview3 app was signed with Developer ID
  Application and its package with Developer ID Installer. Apple returned
  Accepted for both notarization submissions; stapling validation passed.
  `pkgutil --check-signature`, Gatekeeper package assessment, and app execute
  assessment passed on the maintainer host.
- **Boundary:** These checks establish signing and notarization of those local
  artifacts only. They are not committed here, are not a GitHub Release, and
  have not yet passed the second-Mac installation test. Source changes after
  that build require a fresh package, signature and notarization.
