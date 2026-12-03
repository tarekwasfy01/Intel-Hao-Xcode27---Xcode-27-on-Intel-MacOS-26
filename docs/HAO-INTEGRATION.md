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

The x86_64 or x86_64h dyld cache of the target macOS release helps Hao determine
which native dependencies to link into each stub. The cache's UUID should be
recorded in the installation log. Neither the cache nor its subcache files are
redistributed.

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

The embedding and launcher scripts are prototype automation; inspect their
code and `docs/STATUS.md` before running them. No end-to-end installation has
passed yet.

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
Components pane reported the iOS 27 simulator as unavailable; no older
simulator installation has been verified. See `docs/STATUS.md` for the
observed launch and crash boundary.

The installer no longer enables `DVTEnableStructureLayoutCycleDetection`:
although Xcode's `DVTStructuredLayoutKit` names this preference in a diagnostic,
the Components → Info crash repeated with the preference set. This SwiftUI
crash instead showed a synchronous cycle through AppKit `layoutIfNeeded`, Hao's
Objective-C message bridge, and a translated callback. The current experiment
tracks `layoutIfNeeded` depth per Hao thread and skips nested requests while
allowing the outer layout pass to finish. It is installed in the local Xcode
bundle, but the first fresh-process test is pending; do not describe it as a
confirmed fix yet.

