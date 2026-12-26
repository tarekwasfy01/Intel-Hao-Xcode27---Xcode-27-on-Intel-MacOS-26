# Local-only experiments and script inventory

This source checkout contains investigative scripts that are **not part of
the alpha installer**. Their presence in the repository does not mean they are
supported, safe for unattended use, or suitable for a GitHub one-click
installation. Some require `sudo` and modify system-wide developer files.
Read this page and each script before running anything.

## Why these files exist

They preserve the investigation into the Intel simulator host stack and a
separate static-translation attempt. They are retained for review so a future
developer can see exactly what was tried and can restore backups. The current
USB handoff builder explicitly excludes these paths; the installer app
payload also selects a narrower list of scripts. Do not remove the exclusions
without a new end-to-end acceptance plan and licensing review.

## Simulator host overlays

| Script | Effect | Evidence/status |
| --- | --- | --- |
| `scripts/install-intel-simulator-host-frameworks.sh` | Requires root and a local Xcode 26.5 app; expands its System Resources package, replaces selected system frameworks under `/Library/Developer/PrivateFrameworks`, and retains originals plus a marker. | Tried locally; did not complete the Xcode 27 runtime download/boot. Not a supported fix. |
| `scripts/restore-xcode27-simulator-host-frameworks.sh` | Restores system frameworks from the recorded backup and keeps the Intel donor set in a dated folder. | Used to restore during the experiment; inspect backup/marker before relying on it. |
| `scripts/install-xcode26-simulator-device-profiles.sh` | Requires root and Xcode 26.5; copies eligible legacy device profiles into `/Library/Developer/CoreSimulator/Profiles/DeviceTypes`, keeping replaced profiles in a backup folder. | 124 profiles were copied in one run; this did not make runtime installation succeed. |
| `scripts/restore-xcode27-simulator-device-profiles.sh` | Restores the matching original device profiles using the recorded backup lists. | Recovery helper; not part of product acceptance. |
| `scripts/repair-xcode27-simulator-profile-compat.py` | Adds legacy screen fields to current Xcode 27 profiles from each profile's own `capabilities.plist`; supports dry-run, dated per-file backup, and restore. | Dry-run found 124 profiles. Three copied fixtures passed apply/field-check/restore. Not yet applied to `/Library` or validated by a healthy CoreSimulatorService. |
| `scripts/patch-xcode27-simulator-version-guards.sh` | Edits `simctl`/`devicectl` wrapper `EXPECTED_VERSION` strings in Xcode 27 and stores copies/metadata under the system private-framework tree. | Set wrapper versions to observed host versions (simctl 1051.54, devicectl 518.31); did not solve runtime install. |
| `scripts/restore-xcode27-simulator-version-guards.sh` | Restores the saved wrappers and removes the active marker. | Recovery helper. |
| `scripts/repair-local-intel-simulator.sh` | Runs the framework overlay, same-Xcode profile schema conversion, and wrapper edit in sequence. | Convenience orchestrator only; the schema conversion is tested on fixtures, but service discovery and simulator install remain unverified. |
| `scripts/restore-local-intel-simulator.sh` | Runs the corresponding restore helpers, including the newest profile-schema backup when present. | Not proof that the host is restored; independently inspect the current files and backups. |

The framework installer does not change the Xcode 27 System Resources receipt,
but it does change system-wide framework files used by developer tools. It
requires Xcode/CoreSimulator services to be stopped and performs a backup /
rollback transaction. Do not run it against a machine needed for development
or use Xcode 26 as an unreviewed release dependency. The experiments showed
why replacing a subset of private frameworks is incomplete: transitive
dependencies, code signing, XPC service launch, version contracts, runtime
verification, and device boot all remain involved.

## NullMoth translation attempt

The current working tree adds a runtime interface for loadable
NullMoth-translated dylibs. `prepare-nullmoth-provider.sh` emits a
source-hash-keyed provider, the matching `abi-compat.dylib`, its translated
dependency closure, and a hash record. `translate-full.sh` now scans the full
selected Xcode `Contents` tree and Developer private frameworks for ARM-only
dylibs, while translating the known `simctl` and CoreSimulatorService
executables separately. For app-domain guest dependencies, Hao's launcher
prefers an exact-source-hash provider before the ordinary guest/JIT load; for
other dependency loads, Hao checks a provider after native `dlopen` fails. It
loads the weak-ABI bridge globally and retains guest/JIT fallback when a
provider is absent or rejected. Providers use disjoint 1 GiB guest address slots, and the
per-image return-fallthrough predicate remains local to each translated
provider. The first smoke gate checked only `dlopen`; subsequent tests found
that `dlsym` did not expose xlat2's wrappers although they were present in the
Mach-O export trie. Hao now reads callable exports from that trie directly.
Cache v5 publication checks every externally defined text symbol with the
same resolver used by Hao, ad-hoc signs both provider dylibs, and records the
translated Swift calling-convention counts. The one-symbol provider passes,
and a guest test run through Hao loaded the provider, bound
`_nm_provider_value`, executed it, and returned 73 (exit 0). A v4
`IconComposerFoundation` provider passed export validation and loaded under
Hao, but `ictool --help` crashed in the translated Swift initializer after
binding `toolMain` (SIGSEGV at guest address `0x706c6548`). With that provider
temporarily unavailable, the same isolated `ictool --help` exited 0 through
Hao's guest/JIT path. Runtime v5 therefore rejects providers with translated
Swift async/`swiftcc` functions and falls back to JIT; the C-only provider
remains eligible. A separate ARM64 guest linked to the Xcode-bundled CoreSVG
ran under rebuilt Hao: the v5 CoreSVG provider was logged as loaded,
`CGSVGAtomFromCString("svg")` returned atom `61`, and the process exited 0.
This verifies one C export end-to-end, not the full CoreSVG API. The earlier
small `nm_provider_value` test also returned 73. These tests do not establish
general Swift, floating-point, structure-return, callback, or exception
ABI coverage. The provider interface handles dylib dependency loads only. The
current Xcode bundle's x86_64 Icon Composer executable has HaoRuntime load
commands, and its local Icon Composer frameworks are ARM-only. The release
builder and installer now embed universal executables under
the full `Xcode/Contents` tree as Hao stubs. The earlier focused scan found 15
programs in six developer apps, including Icon Composer, its extensions,
`ictool`, and `icrtool`; all 15 skeletons were generated successfully. The
expanded read-only scan found 341 universal `LC_MAIN` executables in the
existing isolated staging bundle, including `actool`, `ibtoold`,
`swift-frontend`, and `altool`. That staging bundle is already Hao-modified,
so this count is not a clean-XIP baseline and some ARM-only programs may
already have been turned universal. It also contained local `.hao-*` backups,
which the scanner deliberately excluded. The new candidates have not been
embedded or launch-tested. This confirms scanner operation on that copy only,
not successful app launch or full ABI compatibility.
The standalone
`simctl`/service experiment described below remains separate.

| Script | Effect | Evidence/status |
| --- | --- | --- |
| `scripts/translate-full.sh` | Uses the bundled `source/nullmoth` payload (or the same payload embedded under `upstream/nullmoth` in the app) to translate installed `simctl` and `CoreSimulatorService` images plus resolvable ARM-only absolute dylib dependencies into a resumable user cache. | Fixed the service lookup to find the XPC executable under `CoreSimulator.framework/Versions/A/XPCServices`. `simctl` closure: seven images, 12,716 analyzed and 14,038 translated functions; `CoreSimulatorService` closure: seven images, 11,343 analyzed and 12,468 translated functions. Both link and produce universal self-loading outputs. The script now runs `arch -x86_64 simctl --version` for new and resumed output; the isolated cache returned `PROGRAM:simctl PROJECT:CoreSimulator-1174.21` (exit 0). This is only a self-loader smoke check. On 2026-12-05, `list runtimes` crashed on queue `SimServiceContext.loadValidCoreSimulatorService`: `objc_exception_throw` → `__cxa_throw` → `_Unwind_RaiseException`, SIGSEGV at null. The report has no exception reason and no service frames; launchd rejection is not proven. The translated service was not registered or launched through launchd/XPC, so service identity and runtime listing remain unverified. Output remains experimental; no system files are replaced. |

The app bundles NullMoth 2.7.0 and uses Apple's already-installed Python and
native developer tools; it does not install Homebrew or download Python/LLVM.
Dependency closure is opt-in in the upstream translator patch and includes an
absolute ARM dependency only when it has an ARM slice and lacks x86_64. This is
needed for Objective-C categories such as `NSString(CoreSimulator)` methods,
which are registered when CoreSimulatorUtilities is loaded. It intentionally
does not replace system files, patch launchd, synthesize entitlements, or claim
that a translated executable can be launched as an XPC service. Hao's live AOT
worker remains a separate cache format and path. NullMoth's PolyForm
Noncommercial license prohibits commercial-purpose use; review its full
license before redistribution or use in a commercial setting.

The local source was compared with upstream Liberator commit `ea74e99`
(2026-12-05). Its 2.7.2 changelog mentions exception and older-DWARF fixes for
the live interpreter, but upstream `xlat2` still documents exception
unwinding across translated frames as unsupported and does not read DWARF
LSDA. Do not treat the interpreter changelog as a fix for this standalone
translated `simctl` path without an AOT-specific implementation and test.

## Package and handoff allowlists

The package builder uses an explicit script allowlist in
`scripts/build-installer-app.sh`. The USB source archive excludes the simulator
repair/restore scripts and `scripts/translate-full.sh` in
`scripts/build-usb-alpha-handoff.sh`. Keep both lists synchronized with any
new local-only experiment. The Git repository may still retain these scripts
for engineering history; clearly label them and do not call the repository
checkout itself a tested one-click installer.

Before creating a new USB handoff, review the script allowlists and run the
acceptance checks in `TEST_PLAN.md`. Before executing a system repair, inspect
the script, the active marker, backups, target Xcode version, and currently
running processes. Never delete retained backups until the host state and
recovery path are confirmed.
