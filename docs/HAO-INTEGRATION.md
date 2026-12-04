# Hao integration

## Upstream source

- Repository: <https://github.com/lythka/hao-runtime>
- Base commit: see `patches/hao-runtime/BASE_COMMIT`.
- License: MIT; full license text is in `third_party/licenses/hao-runtime-MIT.txt`.
- Local modifications: `patches/hao-runtime/xcode27-tahoe.patch`.

The patch is a reviewable delta, not a copy of the complete Hao project. The
installer checks out the pinned base before applying it.

## What embedding must cover

Xcode's main executable is universal, so the installer uses Hao's
`--translate --in-place` mode for its existing x86_64 slice. Other
ARM-only executables in Xcode's bundle, including helper and XPC executables,
must be found by `hao-embed --scan` and embedded individually. Each stub must
load Hao from a path inside the Xcode bundle, not from a developer's checkout
or the system's `/usr/lib/hao`.

## Xcode Components and system-installed simulator services

The requested flow is Xcode → Settings → Components. Its installer talks to
system-installed services under `/Library/Developer`; embedding the Xcode app
alone does not make those services Intel-capable. On the current host,
`CoreSimulator`, `CoreDevice`, `CoreDeviceUtilities`, `ROCKit`, and the
`CoreSimulatorService` executable are arm64e-only. `DVTDownloads` has arm64 and
arm64e slices, but no x86_64 slice.

The pinned Hao source has `tools/hao-prepare-installed` for selected Apple
executables under `/Library/Developer`. That upstream tool explicitly says it
needs security review: it relies on a root-owned installed-identity list read
by Hao-integrated code in the system `Security.framework`. This project does
not patch Tahoe's protected system framework or install that identity system.
Also, `hao-embed` accepts only `MH_EXECUTE` files with `LC_MAIN`; it does not
turn a dynamic library such as `DVTDownloads.framework` into a native Intel
framework. Do not copy Xcode 26 binaries over Xcode 27 or call this path fixed
until the Xcode UI download has completed and the needed Intel/translated
service path has been validated on this host.

### JIT route under investigation

The universal iOS 26.5 runtime is not itself the missing Intel host service.
Hao can execute an ARM-only executable or dynamic library as guest code inside
a Hao-managed process; its Mach-O loader has a guest `dlopen` path for ARM-only
`MH_DYLIB` images. This makes an in-process guest load of ARM `DVTDownloads`
plausible, subject to its imports and ABI crossings. It does not create an
x86_64 Mach-O slice on disk.

`CoreSimulatorService` is a separate launchd/XPC process. A JIT running inside
Xcode cannot translate that service unless the service itself is started under
a Hao entry point. The pinned runtime has a limited `posix_spawn` route for
verified Hao spawn generations, but that is not a general launchd service
router. Hao's `hao-prepare-installed` can prepare selected installed Apple
executables, yet its own source marks the identity mechanism as needing
security review and it relies on Hao-aware system `Security.framework` code.
This project does not currently install that system integration. Therefore
neither wrapping the Xcode app nor translating only `DVTDownloads` is enough
to claim the Components simulator download works.

The relevant upstreams are research references, not drop-in fixes. Rebar has a
Mach-O loader/JIT and its local Xcode notes identify ARM XPC helpers as a
separate launch problem. Maclator has loader, syscall and JIT design material,
but its README lists Swift-heavy Apple and sandboxed apps among unsupported
areas. Liberator's `stock27` approach is a system-wide exec-hook design and its
code is PolyForm Noncommercial; it is not included in this installer. Do not
copy code or binaries from these projects into a release without checking the
specific source license and preserving its notices.

NullMoth Liberator's `stock27` mechanism is broader: it installs an exec-hook
kernel extension and adds files to the system volume so ARM programs can start
through its interpreter. It is not a drop-in per-Xcode component translator
and is outside this installer's current no-system-volume-change design.

The x86_64 or x86_64h dyld cache of the target macOS release helps Hao determine
which native dependencies to link into each stub. The cache's UUID should be
recorded in the installation log. Neither the cache nor its subcache files are
redistributed.

`scripts/build-hao-release.sh` and `scripts/embed-xcode.sh` discover the cache
from the current host installation (including the active Preboot Cryptex) and
validate its UUID. On this Intel Tahoe host, the selected cache is
`dyld_shared_cache_x86_64h`, UUID `196F330150DA380B8364BE52D4538D1B`, for
macOS 26.7.4 build `25G424`. The release manifest records that identity, not
the cache bytes. The previously staged skeleton archive is still from macOS
26.7.2 build `25G332`; it is not valid for this host. Generate and review a
fresh skeleton set before publishing or embedding. Skeletons are pinned to the
exact macOS build, Xcode build, and cache UUID; a GitHub release built here is
not automatically valid on another Tahoe installation.

This host cache is x86_64/x86_64h. It cannot provide Hao's arm64e guest system
libraries or replace the separate guest cache. The Intel macOS installation
does not contain an arm64e dyld shared cache. The current guest-cache manifest
therefore remains pinned to the Apple Silicon restore-image cache for macOS
26.6.2 build `25G83` (`Mac14,8`). Both caches stay local; neither is committed
to GitHub or embedded in the installer.

## Build inputs and alternatives

1. Apple's Command Line Tools already installed on the host.
2. Xcode 26 selected as the build toolchain, if installed.
3. Stop with a clear message if neither provides a suitable Apple clang and
   macOS SDK. The installer must not download a random LLVM build as a fallback.

The Hao build target is macOS 26. The initial prototype uses `make` and the
local SDK; it does not install HaoExec, patch the System volume, change SIP,
change NVRAM, or spoof hardware identity.

## Runtime dependencies and current progress

The host does not provide an ARM64 `libc++.1.dylib` in Xcode's SDKs. The
experiment uses a local macOS 26.6.2 arm64e shared-cache sysroot to supply
signed guest system libraries. `HAO_GUEST_ROOT` is enabled only in the
Xcode-specific Hao build; guest code-signature and page-hash checks stay on.
The launcher records this user-local sysroot and does not include Apple system
files in the repository or installer.

The upstream pin is `f3abab48c2a6022c2bd1a24aede6ba42fdb7076e`; its Xcode
documentation describes plugin loading, XPC service discovery, SourceKit,
IndexStoreDB, SwiftPM and macro-server fixes. These are useful implementation
references, but the upstream's physical Xcode acceptance is on macOS 27, not
this Tahoe 26 host.

The Tahoe patch resolves arm64e shared-cache class pointers through
`hao_dsc_load_ptr`, includes compatibility for the Tahoe SDK, and records the
other narrow local changes in the patch. Its runtime builds with Xcode 26's
Apple clang. The new libraries have been inserted into the installed Xcode
bundle. A LaunchServices run with those libraries registered frameworks
through `Xcode3Core`; a later run reached the visible Xcode GUI. Hao also
reported unresolved imports in `SymbolicationDT` and `MZXMLMarshalling`; their
impact is not yet established. Read `docs/STATUS.md` for the latest run
evidence before changing the installer.

The experimental sysroot is large and local. The installer should fetch or
provision a compatible user-owned sysroot only after its source, integrity and
Apple licensing constraints are documented; never bundle extracted Apple
caches or dylibs in the public repository or release.

## Current implementation steps

End users receive prebuilt Hao artifacts from a versioned GitHub Release and
verify the checked-in SHA-256 manifest. They do not compile Hao. Maintainers
use `scripts/build-hao-release.sh` to build Hao from the pinned source, apply
the patch, generate the supported skeleton set and package the release.

At install time, the embedder fills a matching skeleton with bytes from the
user's own Xcode files. The skeleton set contains no Apple executable bytes;
it is invalid for any Xcode build, Tahoe build or shared-cache UUID that does
not match its manifest. A local-linker fallback is separate and requires the
target machine's matching shared cache and Apple linker.

The embedding and launcher scripts remain experimental. The currently
working local setup uses the patched runtime, retains library validation, and
starts Xcode through an on-demand LaunchAgent in the logged-in GUI domain. The
user has confirmed that Xcode's System Components flow now proceeds without
the previous DisableLV connection error. Full package completion and general
release acceptance remain separate checks; see `docs/STATUS.md`.

## Legacy flat agent bundles

Xcode 27.2 includes platform preview agents in a legacy flat bundle layout:
the executable, `Info.plist`, and `_CodeSignature/CodeResources` sit directly
inside `XCPreviewAgent.app`, without a `Contents` directory. Hao's embedder now
recognizes that layout when `CFBundleExecutable` matches the binary filename.
It verifies the special-slot hashes against the original bundle files before
creating the stub, preserving the bundle-bound identity. The local maintainer
staging run completed for 582 manifest entries after this fix; this does not
mean every agent has been run or that Xcode's GUI/install flow has passed.

## Swift metadata resolution guard

`src/swiftvalue/Common.c::field_type` resolves a field's mangled type with a
null generic-argument vector. It now first rejects descriptors whose context
chain is generic. The 2026-12-03 Xcode crash report showed the native Swift
runtime aborting while it decoded a dependent member type from SwiftUI metadata
in that path. Returning unresolved lets Hao's existing report-only/fallback
policy handle the value without entering the fatal decoder path. A fresh
LaunchServices run with this change stayed alive through
`XcodeOnboardingLargeLabelStyle`; visible onboarding and interaction remain to
be confirmed.

## Uncertified guest Swift storage at destruction

The Settings-panel run on 2026-12-04 ended its Xcode log with an unresolved
active representation for `Optional<SymbolCache._SymbolCacheSwiftType<String>>`
while destroying captured storage. The Xcode/Tahoe build now has an opt-in
`QUARANTINE_UNCERTIFIED_SWIFT_STORAGE=1` compile flag. When an array or generic
box was created by guest ARM code and the value walk cannot certify its active
representation, Hao keeps that storage allocated until process exit rather
than handing unproven guest bytes to the native Swift destroy witness. This
may leak storage, and the change is only a targeted crash-avoidance hypothesis;
it must be validated against a fresh Settings launch before being described as
a fix. Other Swift values and the runtime's strict/report-only policy are
unchanged.

## Swift Optional callback result ring

The next Settings attempt after the storage quarantine still crashed. Its Hao
log separately reported that entries in the fixed 64-slot per-thread ring of
guest-created Optional nils had been overwritten before a callback returned
its indirect result. That can leave a guest-encoded nil for native SwiftUI to
read. The Xcode/Tahoe build now has an opt-in
`XCODE27_SETTINGS_NIL_RING=1` option that expands this ring to 4096 entries
(about 160 KiB extra per HAO thread). The upstream default remains 64. This is
based on a direct runtime warning; Settings must be retested to determine
whether the larger ring removes this crash.

## XPC executable coverage and current signing boundary

The first visible launch did not prove that the Xcode helper programs were
launchable: 281 arm64-only executable images remained in the installed bundle,
including SourceKit and SwiftBuild services. The in-place embed script now
fills matching Hao skeletons for these programs. Its local staged-build opt-in
is `INTEL_HAO_ALLOW_STAGED=YES`; `INTEL_HAO_EMBED_JOBS` controls concurrency
(default 12). The concurrent worker groups hard-linked aliases by inode to
avoid simultaneous in-place writes. A later architecture scan found no
remaining arm64-only executable images, and `SKAgent` plus `SWBBuildService`
were observed running.

Re-embedding the main Xcode image invalidated the bundle-level signature state
and Taskgated rejected the next launch. A whole-bundle ad-hoc re-sign failed at
an embedded QuickLook extension. The local experiment resumed by signing only
the x86_64 Hao stub as a standalone Mach-O, preserving its entitlements, then
merging it with the original arm64 slice. This avoids binding that x86_64
signature to the outer `Info.plist` and `_CodeSignature/CodeResources`; the
standalone signature verifies and the GUI launches, but the Xcode bundle does
not pass complete code-signature verification. This approach must not be
described as release-ready or used to claim package-installation compatibility.

At 16:19:48 on 2026-12-03, clicking Info in Settings → Components crashed the
main process during SwiftUI/AttributeGraph layout. The report enters SwiftUI's
`AXIsVoiceControlEnabled`, ends at `__stack_chk_fail`/`abort_report_np`, and
unwinds through Hao's translated callback stack. This occurred after XPC
services were running and is a distinct unresolved UI/runtime issue. The same
Components pane reports the iOS 27.2 simulator as unavailable on this Intel
host. Treat that as unsupported for now; do not attempt to download it or
claim the Intel host-framework fallback enables it. Translating and distributing
an iOS 27 runtime is deferred. The iOS 26.5 runtime is the relevant Intel-host
test; its download currently remains at “Preparing”. See `docs/STATUS.md` for
the observed launch and crash boundary.

Apple documents universal simulator runtimes for Intel and Apple silicon. The
Xcode UI download for iOS 26.5 remains at “Preparing” on this machine; the
separate Hao-wrapped command-line probe reaches runtime discovery and then
loses the CoreSimulatorService connection. Live architecture inspection shows
the Xcode 27 system host components currently lack x86_64 slices. The local
Xcode-26 framework overlay is experimental and is not part of the public
installer. Making the UI download work without Xcode 26 payloads remains
unresolved. An ARM-only iOS 27.2 runtime remains unavailable and out of scope.

The installer no longer enables `DVTEnableStructureLayoutCycleDetection`:
although Xcode's `DVTStructuredLayoutKit` names this preference in a diagnostic,
the Components → Info crash repeated with the preference set. A prior
`layoutIfNeeded` reentrancy guard also did not fix the Settings crash. The
2026-12-04 report pinpoints repeated `NSWindow setContentSize:` calls through
Hao's Objective-C bridge during recursive SwiftUI/AttributeGraph layout. The
first guard only skipped a second setter while that setter was already active;
that can be too late when the first nested callback starts recursion. The
current experimental guard also skips a window resize from any nested guest
callback (`hao_thread.depth > 1`). This may leave a Settings window at its
default size. The runtime has been rebuilt and installed with this behavior.
On PID 8013 it logged a skipped nested resize at HAO depth 4 and registered
`IDESettingsPanel`, but the user reports Settings still aborts. The latest
saved `.ips` file still belongs to the previous runtime, so the exact new
post-fallback crash frame is unavailable. A fresh bundle scan also finds 305
remaining arm64-only `LC_MAIN` executables, including helper XPCs; these are
separate launch gaps and are not present in the observed in-process SwiftUI
crash stack.

The host `SwiftUI`, `SwiftUICore`, and `AttributeGraph` images in the reported
26.7.2 crash are native x86_64 system frameworks. The report's recursive
AttributeGraph/SwiftUI frames and Hao callback boundary do not point to a
missing host dyld cache. The generic Swift metadata guard and the narrow
`layoutIfNeeded` guard address separate observed hazards; neither has yet been
shown to fix the Components crash. Further SwiftUI changes should first log the
guest callback PC and the Swift value/metadata conversion at that boundary, so
any fallback is limited to a value whose ABI is known. Returning arbitrary
zero values or suppressing all strict failures could corrupt SwiftUI state and
would hide the actual fault.

## Components installer launch mode

The working local combination is: the Xcode-specific Hao build with
`ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1`, embedding with
`--keep-library-validation`, preserved source entitlements, the matching
arm64e guest root, and Xcode started by an on-demand LaunchAgent in the
logged-in `gui/<uid>` launchd domain. Do not remove library validation, bypass
signature/page-hash checks, or substitute a direct child-process launch. The
user confirmed on 2026-12-04 that Xcode's System Components installation now
starts without the DisableLV connection error. Do not claim completion until
the UI reports the components installed.

Keep the embedding safeguards intact: `scripts/embed-xcode.sh` requires the
original Apple-signed ARM source, preserves its entitlements, and refuses to
re-embed a transformed executable. Do not re-sign or lipo-replace the
embedded executable after `hao-embed`; the stub's `__hao_slice` record binds
it to the ARM slice's CDHash. Never patch Apple's installer service or
fabricate Apple's signing identity. No internal package is installed
manually by this project.

