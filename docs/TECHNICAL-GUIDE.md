# Technical guide

## Current verified build scope

The published Beta 4 runtime has recorded unsigned Release builds for
BigTIFFViewer (macOS), PyManager (iOS device SDK), and ChemSplash (iOS device
SDK) on the maintainer's Intel macOS 26.7.4 / Xcode 27.2 setup. Those builds
used the Xcode 26.5 asset-tool fallback and a local CoreDevice client overlay.
Installer Beta 4.8 is the current GitHub Latest release. It fixes selection of
the Universal Xcode 26.5 fallback: Apple's release list contains duplicate
ARM-only and Universal entries for the same version, and xcodes can otherwise
choose the ARM-only first entry on Intel. The installer refreshes the release
list, filters the requested release to its x86_64-capable entry, and moves an
earlier non-native fallback aside. The Universal app was extracted locally;
`actool`, `ibtool`, `ibtoold`, and `clang-stat-cache` each report `x86_64 arm64`.
The Beta 4.8 app and package are Developer ID signed and notarized. The Xcode
26.5 fallback is the asset-tool/host-tools route; Xcode 27.2 remains the
selected SDK and compiler for the recorded builds. Xcode 27 Simulator
service operation is still unavailable, app signing/upload and compatibility
with other cache UUIDs remain unverified, and the published runtime's ABI-table
status remains `unverified-cache-mismatch`. The current repository source is
newer than that runtime and is not yet a reproducible binary build. For exact
hashes and evidence, see [BETA4-BUILD-TESTED-RUNTIME.md](BETA4-BUILD-TESTED-RUNTIME.md).
The historical sections below retain their original dates and candidate scope.

This document is the authoritative engineering reference for Intel-Hao-Xcode27.
It describes the current prototype, exact build pins, installer behavior,
Hao changes, known failures, release boundaries, and how to reproduce the work.
The short acceptance matrix is in [STATUS.md](STATUS.md).
Chronology and evidence labels are in [EXPERIMENT-LOG.md](EXPERIMENT-LOG.md);
comparisons with other projects are in [UPSTREAM-RESEARCH.md](UPSTREAM-RESEARCH.md),
and reproducible triage commands are in [DIAGNOSTICS.md](DIAGNOSTICS.md).

## 1. Goal and support boundary

The experiment runs Xcode 27.2's ARM64/ARM64e program images on an Intel
x86_64 Mac running macOS Tahoe 26 by embedding the open-source Hao runtime.
The current result is an experimental GUI launcher. It is not a general ARM
compatibility layer, a supported Xcode port, or a working iOS Simulator port.

The exact prebuilt payload is valid only for this matrix:

| Component | Pinned identity |
| --- | --- |
| Host | Intel x86_64, macOS 26.7.4, build 25G424 |
| Xcode | 27.2, build 25400.63.5 (27B52) |
| Native host dyld cache | x86_64h, UUID 196F330150DA380B8364BE52D4538D1B |
| Hao guest dyld cache | arm64e from macOS 26.6.2 build 25G83, device Mac14,8, UUID F2E86C53-6052-388B-BA71-5A0C9B569413 |
| Current vendored Hao source | lythka/hao-runtime commit d25585f7d4ad1215953fc0ee2fe9876c339e5944 |
| Tahoe integration patch | `patches/hao-runtime/xcode27-tahoe.patch`, SHA-256 `685401a2dc2a0566e1ecc9b92663c9c6bb0cc34b5d0e0419c2cb4176d716f44c`; stale relative to the vendored tree and not reproducible until its exact pinned upstream base is restored |
| Existing prebuilt release base | f3abab48c2a6022c2bd1a24aede6ba42fdb7076e (see `releases/prebuilt-tahoe.json`) |

The full vendored source is updated independently from released binaries. The
vendored tree compiles with `XCODE27_IBTOOL_COMPAT=1` and the project Tahoe
flags, but the standalone integration patch has not been validated against its
declared base. The already-built prebuilt artifact and Beta2 installer still
contain the prior runtime; a new runtime payload and installer must be built
and tested before a later release can claim the refreshed implementation.

The release manifest is `releases/prebuilt-tahoe.json`. The payload archive
SHA-256 is `a7a7c8fa0f00fe19f61e4f28e618703d9d4271fc2a3cd36fc08140a5088af55a`.
Changing macOS build, Xcode build, host cache UUID, guest cache UUID, Hao
revision, patch, or generated skeletons requires a new reviewed payload and
manifest. The installer checks the exact host version/build before downloads,
and only accepts the exact Xcode version/build from the manifest. The embed
script checks the remaining identities and refuses a mismatch.

The distributed skeletons are built against the pinned `x86_64h` host-cache
UUID above. If an install host has another x86 cache UUID, `embed-xcode.sh`
selects that host's native cache and can regenerate Xcode linker skeletons
locally before the first Xcode write. This covers the embedding inputs only.
The runtime itself also contains cache-derived ABI tables, which must match
the target OS/cache; the currently vendored tables do not match Tahoe 25G424.
Therefore an x86_64-only cache is recognized, but the current source build
cannot produce a validated compatible runtime until those ABI tables are
regenerated. Do not describe the Ivy Bridge/plain-`x86_64` profile as
installable yet. OCLP involvement is not established by a cache UUID mismatch
alone.

For the reported Ivy Bridge MacPro6,1, the mismatch was specifically between
the release's x86_64h UUID and a host that exposed only a plain x86_64 cache.
The new path is intended to regenerate compatible skeletons for that host;
the issue reporter must still run it to establish the actual outcome. The
CPU's lack of AVX2 is not, on its own, evidence that the x86_64 JIT is
unsupported. Do not copy or ship another Mac's dyld cache as a workaround.

## 2. What the runtime does

Hao executes guest ARM instructions in the x86_64 process. It is not a
whole-program static translator that replaces every ARM image with native
x86_64 code. The loader maps the guest Mach-O image, resolves imports against
the pinned guest environment, and translates guest blocks through Hao's JIT as
they execute. Native Intel images continue to run natively.

The prebuilt skeletons are linker/layout metadata used by the Hao embedder to
prepare a compatible launcher for exact Mach-O inputs. They are not translated
machine-code caches. The current payload covers 306 scanned Xcode program
paths and 305 unique image/skeleton pairs. Embedding the bundle therefore
does not mean all code has been JIT-compiled, AOT-compiled, or validated.

At installation, the project copies the matching Hao libraries into
`Xcode.app/Contents/MacOS/HaoRuntime`, replaces the universal Xcode launcher
with Hao's universal stub through `hao-embed`, and embeds a stub into each
scanned ARM-only program image. The original signed ARM64 executable is
validated before the first write. The tool requires the patched
`--keep-library-validation` behavior and checks that the x86_64 stub has
Hardened Runtime plus `allow-jit` without `disable-library-validation`.
Embedding changes the bundle and its original Apple signature state; keep the
Apple XIP available as the restoration source. The installer does not create
a second full Xcode bundle backup.

The complete Hao tree under `source/hao-runtime/` includes the
project-specific changes and keeps the upstream `LICENSE` and `NOTICE.md`.
The original patch records the delta used for the pinned payload. Maintain
runtime changes directly in the integrated tree. The installer uses a
compiled Hao payload selected by the release manifest.

## 3. Hao integration changes

The patch is isolated to the Xcode/Tahoe build flags and runtime paths. Review
the exact diff before changing it. The main changes represented by the current
patch include:

- Permit the guarded `HAO_GUEST_ROOT` setting only in the special Xcode build
  so Xcode's ARM imports can resolve against the matching guest root. Guest
  image signer and page-hash checks remain enabled; this does not authorize
  arbitrary guest images.
- Increase the per-thread Swift Optional nil-witness ring from 64 to 4096
  entries in the Xcode Settings build to handle larger callback bursts.
- Add a report-only fallback for guest Swift storage whose layout cannot be
  certified, with bounded diagnostic output. This avoids invoking a native
  destruction witness on unknown bytes; it can retain/leak those objects and
  is an experiment, not a proof of memory safety or a complete Swift ABI.
- Add narrowly scoped AppKit window-layout/re-entrancy diagnostics and a
  guard around nested `setContentSize:` work. Settings still crashes in later
  runs, so this is not accepted as a permanent fix.
- Improve guest dyld shared-cache reverse symbol lookup and handling of
  Objective-C metadata, cache page protections, and native bridge paths used
  by Xcode. These changes remain bound to the exact guest cache identity.
- Increase the guest JIT thunk pool from 2^18 to 2^20 entries. This increases
  capacity; it does not make the JIT multithreaded or make a failed translation
  safe to ignore.
- Add bridges for variadic Objective-C formatting calls such as
  `appendFormat:` and `stringByAppendingFormat:`, and retain initializer
  timing/targeted diagnostics for failure analysis.
- Build the Swift compatibility shim with a private module-cache directory.
- Before relinking the self-contained iOS Swift plug-in server, probe Apple
  toolchains for x86_64 clang/linker slices, an available SDK, and a successful
  minimal link. Prefer Command Line Tools; use the selected Xcode 27 toolchain
  only if it passes the same probe. This avoids starting the destructive
  embedding phase with a linker that aborts on the host. A fixture passed with
  the maintainer host's CLT; second-Mac end-to-end validation remains open.
- The Swift plug-in embed helper preserves full child-command stdout/stderr,
  validates the final x86_64 and ARM slices plus `__HAO_MAIN`, and skips the
  optional server when the iOS platform/server is absent. It rejects symlinks
  that resolve outside the selected Xcode bundle.
- For selected host dependencies, avoid taking an ARM-only Xcode private
  framework from `DYLD_VERSIONED_FRAMEWORK_PATH`; preserve the guest Mach-O
  lookup rules for translated images.

These are targeted compatibility experiments. A report-only fallback may
avoid one abort while leaving invalid UI state or leaked guest storage. It is
not a blanket instruction to suppress exceptions, aborts, or memory faults.
Do not silently remove Hao's bounds, signer, or page-hash checks.

## 4. Installer phases and recovery

The SwiftUI app invokes only packaged shell scripts. Its state and downloads
are user-owned in `~/Library/Application Support/Intel-Hao-Xcode27`; logs are
written to `~/Library/Logs/Intel-Hao-Xcode27`. The setup is checkpointed and
rerunnable:

1. `check-host.sh` confirms the Intel architecture and exact supported host.
2. `find-xcode.sh` accepts only the expected pristine Apple-signed Xcode
   bundle. If missing, `download-xcode.sh` uses the bundled, checksum-pinned
   `xcodes` helper and Apple's interactive authentication flow.
3. Completed XIP downloads are cached and reused; an existing matching XIP in
   Downloads is adopted. Partial XIP data is not trusted as a completed
   archive and may need to be fetched again.
4. `fetch-prebuilt-hao.sh` verifies the archive against the manifest and
   extracts to persistent user support storage.
5. `fetch-guest-cache.sh` first allows an existing compatible local guest
   cache/sysroot. Otherwise bundled `ipsw` performs ranged APFS/file-extent
   reads from Apple's restore image. The flow does not intentionally save a
   complete IPSW or DMG. The guest cache is validated before Xcode is changed.
6. `embed-xcode.sh` checks all identities and the pristine Apple ARM signature
   before embedding the Hao runtime into the bundle. This is the destructive,
   non-atomic boundary; a failure during writes may require restoring Xcode
   from its Apple XIP.
7. Unsupported optional platform bundles are moved to a persistent support
   directory by `disable-unsupported-platforms.sh`. The companion
   `restore-unsupported-platforms.sh` restores them.
8. `build-launcher.sh` creates the user-facing launcher, then the installer
   places it at `/Applications/Xcode 27 via Hao.app`, registers it with Launch
   Services, hides the embedded Xcode bundle with `chflags hidden`, and starts
   the launcher.
9. Xcode itself handles its own System Components prompt. The installer does
   not patch InstallHelper, manually install Xcode's internal packages, or
   replace Apple frameworks from another Xcode release.
10. The optional AOT worker starts after GUI launch. AOT failure must not undo
    an otherwise successful GUI launch.

An installer lock prevents concurrent runs. The phase file records the last
completed step. Existing downloads, guest data, verified caches, and the
embedded Xcode path are reused where safe. In particular, a rerun must not
feed an already Hao-modified Xcode executable back into the destructive
embedder. If Xcode was modified but the embedded path was not recorded, restore
the pristine Apple bundle from the XIP before retrying.

There is no full Xcode backup by design. The XIP is the recovery copy. The
launcher can reveal the hidden Xcode bundle; the unhide action does not restore
the original Apple executable. System-wide simulator repair scripts are local
experiments and are excluded from the Alpha package.

## 5. GUI launch, CLI, and process identity

The tested GUI route uses an x86_64 native launcher and a one-shot LaunchAgent
in the logged-in `gui/<uid>` launchd domain. Starting AppKit Xcode as a child
of a headless Codex/Terminal process previously aborted in HIServices during
application registration. `launch-xcode.sh` therefore creates a temporary
on-demand LaunchAgent and lets launchd start the app in the user's GUI
bootstrap session. This is not a login auto-start agent.

The launcher has the same user-visible bundle identity, starts the embedded
Xcode stub, and passes `-ApplePersistenceIgnoreState YES`. Runtime logs are
under the user's log directory. Diagnostic mode is opt-in. The launcher
configures `DEVELOPER_DIR`, guest sysroot paths, and selected Hao environment
variables. It also avoids loading selected ARM-only versioned host frameworks
for Intel dependencies. `DVT_PLUG_INS_TO_IGNORE` is used for optional paths
that are not supported by this alpha; it is not evidence that all those
plugins work.

The CLI wrapper has only demonstrated basic Xcode version/SDK discovery in
some runs. `xcrun simctl` has also failed under Hao with unresolved imports
such as `_objc_debug_tag60_permutations` and `dyld_stub_binder`, followed by a
Hao/native bridge fault. Do not equate `xcodebuild -version` or
`-showsdks` with a successful project build.

## 6. Usage-aware AOT cache

The worker watches Hao's local Unified Log records for JIT use by Xcode. It
rescans every 30 seconds by default while Xcode is open, and queues recorded
images with positive JIT block counts from the Xcode bundle, the selected Hao
guest root, and root-owned macOS developer system roots. It rejects paths
outside those roots and requires system-root images to be root-owned before
the privileged cache generator reads them. A cache key includes the Hao
runtime identity, canonical image path, UUIDs, modification time, and size.
Hao validates cached entries when it loads them and uses JIT when a suitable
cache is absent or rejected.

The worker is incremental and resumable. It records per-image completion,
retains valid entries, can pause between images, and watches for later plugin
activity while Xcode is running. It does not claim to translate every image in
advance. For the library-validated Xcode process tier, generated executable
cache data is written to Hao's root-owned `/private/var/db/hao` cache; the
per-user queue and status stay under Application Support. New JIT-use records
are checked on later polling passes, so an image first loaded after Xcode's
window appears is queued without restarting Xcode. An administrator
authorization may be required to continue after the initial credential
window expires. AOT is not multithreaded compilation in this project and does
not repair unimplemented guest instructions or XPC service identity.

NullMoth's `xlat2` output is not Hao's AOT cache format. Hao's `HAOAOT2` v8
entry contains the guest UUID and code identity, the generating `libhao`
identity, guest image size, CPU profile, per-block guest and x86 code offsets,
relative-link records, and emitted block code. Hao validates these fields
against the mapped guest image before copying blocks into its executable code
cache. NullMoth instead emits a separate x86_64 executable or bundle, plus
bootstrap logic and ARM-image/fixup metadata used by its own self-loader; it
does not emit Hao's per-block cache records or plug into `hao_aot_load`.

### Hao NullMoth provider interface

The installer now has a narrow runtime bridge for NullMoth-translated Mach-O
dynamic libraries. `scripts/prepare-nullmoth-provider.sh` translates one
ARM-only `MH_DYLIB` with the bundled xlat2 source and publishes the universal
output to `~/Library/Application Support/Intel-Hao-Xcode27/nullmoth-runtime-cache/<source-sha256>/`.
The GUI's full-translation action uses a header-only Mach-O scanner to
inventory the selected Xcode `Contents` tree and
`/Library/Developer/PrivateFrameworks`; it avoids invoking `lipo` on resource
files, serializes cache publication, and pauses before a configurable
free-space reserve. `provider-manifest.tsv` records ready and failed entries.
The broad scan is resumable and completed exact-hash entries are reused.
The cache contains `provider.dylib`, `abi-compat.dylib`, the sibling
`MacOS-arm2x86` translated dependency closure required by xlat2 constructors,
and a `provider.meta` record binding the source, provider, and ABI bridge hashes
to a fingerprint of the NullMoth translator, LLVM tools, Hao export bridge,
embedded Python and `libhao.dylib` when present, and compiler file identity.
The launcher passes the same fingerprint into Hao. If the bundled translator
or runtime changes, Hao declines an old provider and queues the source for
refresh; the existing guest/JIT path stays available.
The launchers export `HAO_NULLMOTH_CACHE` and `HAO_NULLMOTH_MISS_QUEUE` to the
user cache and enable `HAO_NULLMOTH_ENABLE_PROVIDERS=1`. On a provider miss,
Hao appends only the canonical image path to a private per-user queue; it does
not hash the library on Xcode's load thread. Hao immediately continues its
normal guest/JIT path. A per-user
LaunchAgent starts `scripts/nullmoth-provider-worker.sh` after installation
and at login. It validates queued paths against the selected Xcode bundle,
Apple system framework/library directories, or Developer private-framework
tree; then it hashes the source and builds one provider at a time at low
priority. The queue resumes after interruption and duplicate paths in a batch
are collapsed. Failed attempts retry after a bounded backoff or immediately
after the translator, LLVM, or bridge fingerprint changes. A cached provider
with translated Swift async/`swiftcc` functions is recorded as unsupported,
and Hao does not enqueue it repeatedly when it declines that provider. A
shared lock prevents the worker from racing the manual broad scan. It does not
translate code while Xcode executes or patch Xcode in place. For an
Xcode-bundle dependency, Hao still
tries a prepared exact-hash provider before its ordinary guest/JIT loader for
app-domain libraries. If no provider is present or it cannot be loaded, Hao
continues through its guest/JIT path. The compatibility bridge exports NullMoth's
weak default ABI hooks so dyld can coalesce them when the provider is loaded;
it does not pretend to implement optional Hao-specific `a2x_*` acceleration
hooks.

Each provider receives a stable, collision-checked guest address slot using
NullMoth's `ARM2X86_BUNDLE_BASE`. The slot is recorded in metadata, and the
preparation step rejects a translated closure larger than the 1 GiB slot. This
prevents separate framework providers from mapping the same guest addresses
with `MAP_FIXED`. The local NullMoth source change makes
`a64_is_rf_callee` image-local, since each translated provider has its own
return-fallthrough table.

In `runtime.c`, Hao's dependency resolver can look up a provider for the exact
candidate hash after native loading fails, check user ownership/permissions
and hashes, then ask native dyld to load the x86_64 slice. It preloads the
matching ABI bridge with `RTLD_GLOBAL`. This route is not usable when the
translated Apple program requires Library Validation: Hao mirrors that policy
by setting `CS_REQUIRE_LV`, and native dyld rejects the ad-hoc/user-cache
provider because it has no matching Apple Team ID. Hao now detects that case
before hashing or queuing the provider and continues through its signed guest
loader/JIT path. This avoids repeated guaranteed-to-fail loads; it does not
make NullMoth providers available to Library-Validated processes. Supporting
those processes requires a provenance-preserving provider loader inside Hao,
not an exception that lets native dyld map arbitrary cache files. On this
macOS build, `dlsym` does not
expose xlat2's generated wrapper exports even though they are present in the
Mach-O export trie. The new `nullmoth_exports.c` resolver finds a callable
wrapper in the loaded provider's trie and binds that native address into Hao's
guest import bridge. The provider handle is matched against its exact cached
path; non-executable/data exports are not returned as callable host pointers.

Provider metadata is v5. It records xlat2's translated Swift async and
`swiftcc` function counts. Hao refuses direct provider loading when either
count is nonzero and keeps the normal ARM/JIT path. A real `ictool --help`
run with v4 metadata loaded and bound the translated `IconComposerFoundation`
provider, then crashed in its translated Swift initializer. With v5 metadata,
the runtime rejects that provider and the same command exits 0 through the
normal guest/JIT path. This is a conservative safety gate until Hao's Swift
calling convention support covers that provider.
By contrast, the v5 CoreSVG provider loaded in an isolated ARM64 guest under
Hao; `CGSVGAtomFromCString("svg")` returned atom `61` and the process exited
0. That verifies one simple C call through the translated provider, not the
full CoreSVG or Icon Composer API surface.
`prepare-nullmoth-provider.sh` ad-hoc signs both generated x86_64 dylibs so
Hao's library-validated process can map them, then enumerates externally
defined text symbols with `nm` and checks each through the same export-trie
resolver in a fresh x86_64 process. The minimal `nm_provider_value` provider
passes this gate. A Hao guest app then loaded that provider, bound the export,
called the translated function, and returned 73 with exit code 0. The launcher
sets `HAO_NULLMOTH_PREFER_PROVIDER=1`, but the runtime metadata gate permits
only providers with no translated Swift async or `swiftcc` functions. Missing,
rejected, or Swift-heavy providers keep the normal guest/JIT path. Export-trie
validation does not establish runtime ABI correctness. This does not alter
HAOAOT2, replace Apple's frameworks,
or make a translated executable eligible for launchd/XPC registration.

The v5 runtime was rebuilt with the repository's macOS 26 release flags and
tested in an isolated temporary bundle. It has not been installed over the
working Xcode runtime. The current published Hao archive and
`releases/prebuilt-tahoe.json` still refer to the earlier patch checksum;
rebuild and stage the archive, update its manifest, and rebuild the installer
before shipping v5.

On the inspected Xcode 27.2 bundle, Icon Composer's main executable, both
preview extensions, `ictool`, and `icrtool` contain universal slices. Its
`IconComposerFoundation`, `RenderBox`, `IconRendering`, `CoreSVG`, and
`IconComposerKit` framework binaries are ARM64-only. This is a dependency
compatibility problem in the app's load graph. The inspected installed Xcode
has HaoRuntime load commands in the x86_64 slice. The release builder and
installer now use `hao-embed --translate` for each universal launchable
executable across `Contents`, so developer apps and helper processes outside
the Applications folder can run
their ARM image through Hao and reach its NullMoth provider resolver. The
current target scan found 15 executables across six apps and generated their
skeletons successfully. This is coverage evidence only; app startup and
complex ABI behavior remain unverified.

The current UI preparation action scans the selected Xcode bundle and installed
Developer private frameworks for ARM-only dylibs. Existing `simctl` and
`CoreSimulatorService` translations remain separate self-loading executable
experiments; they are not treated as dylib providers. The patched Hao runtime
builds as x86_64. The v3 export-trie smoke gate and one-symbol Hao guest test
pass. No provider has yet been confirmed inside Xcode. Icon Composer, other
executable tools, Settings, and Simulator behavior remain unverified. This
bridge has not established a working
Simulator service or completed a live Xcode installation. See
`docs/LOCAL-EXPERIMENTS.md` for current evidence.

This provider integration is in the local Hao source patch and launcher
source. A new local staged payload includes the 15 universal developer-tool
stubs under `dist/prebuilt-tahoe-nullmoth-provider-tools/`; its archive is a
local preview. The published alpha archive and `releases/prebuilt-tahoe.json` still
refer to the earlier runtime build; they must not be described as containing
this integration until a new matching archive is staged and its manifest/hash
is updated. This staged build has not yet been installed or used to launch
Icon Composer.

The earlier direct invocation selected the thin `.x86` output and bypassed the
universal self-loader. Running the universal output fixed its bootstrap and
`simctl --version` worked. `list runtimes` first exposed the missing
`NSString(CoreSimulator)` category method `sim_NonNullUTF8String` from
CoreSimulatorUtilities. The app now bundles NullMoth 2.7.0 and its separate
“Prepare Intel Simulator tools” action enables a targeted absolute dependency
closure: ARM-only absolute dylibs are translated into the same NullMoth image;
dependencies with an x86_64 slice remain native. This brings category-bearing
CoreSimulatorUtilities, CoreSimulator, ROCKit, and other required ARM-only
images into the closure instead of translating only the front-end executable.

Two translator gaps found by that bundle run are patched locally: the
`NSEnumerateHashTable` AAPCS64 indirect-result bridge (24-byte result in x8),
and ObjC registration ordering. The generated start path now registers all
translated classes before it patches cross-image class references and installs
categories. This let the universal output link, kept its x86_64 and ARM64e
bootstrap slices, and removed the category-registration abort. The real
`list runtimes` action now enters `SimServiceContext` and throws during the
CoreSimulatorService connection. The app's translation script now also finds
the service in `CoreSimulator.framework/Versions/A/XPCServices` (the earlier
search incorrectly looked only under `Resources`) and translates it with its
ARM-only closure. That service build analyzed 11,343 functions, translated
12,468 over eight shards, and linked successfully. The x86_64 output still has
no verified launchd/XPC registration, code identity, or entitlement path, and
was not launched as a service. Translating the executable does not make
launchd/XPC start it.

The 2026-12-05 `simctl list runtimes` crash report (macOS 26.7.4, build
25G424; incident `4F6D22A9-12C2-40C6-808C-318C8137DB0E`) narrows the failure:
the faulting queue is `com.apple.CoreSimulator.SimServiceContext.loadValidCoreSimulatorService`.
Its last reported frames are `objc_exception_throw`, `__cxa_throw`, and
`_Unwind_RaiseException`; the latter faults with `SIGSEGV` at address zero.
The report does not include an Objective-C exception name or underlying
`NSError`, and it contains no service-process frames. It establishes an
exception/unwind failure in the translated client's service-connection path,
but does not establish whether launchd rejected or even started the translated
service.

Upstream comparison: the bundled NullMoth snapshot is 2.7.0. The official
Liberator changelog for 2.7.2 describes interpreter fixes for thrown errors
and older DWARF exception tables. Those are not automatically transferable to
this standalone `xlat2` output. In current upstream source (`ea74e99`),
`source/translator/xlat2.py` still documents that C++ exceptions unwinding
through translated frames are not implemented and that DWARF-mode LSDA is
counted but not read. The 2.7.2 changelog is a lead for the live interpreter,
not evidence that updating the offline translator will fix this `simctl`
crash. A proper fix needs an explicit exception bridge/unwind design for this
AOT path, followed by a reproducer; swallowing the exception would hide the
service error and risk corrupting execution.

Results are kept under the user's `Library/Application Support/Intel-Hao-Xcode27/translations`
directory. `simctl` must pass an explicit x86_64 `--version` smoke check and is
then marked `simctl_smoke_passed_pending_runtime_validation`; service output
remains `translated_pending_runtime_validation`. The smoke check validates
only self-loading and command startup, not service connectivity. The script
does not overwrite Apple's system frameworks, replace the `simctl` wrapper,
install or launch `CoreSimulatorService`, or put NullMoth output in
`/private/var/db/hao`.
The first dependency-closure build analyzed 12,716 functions across seven
images and translated 14,038 functions across nine shards, but failed at link
time in the first attempt because the generated ABI bridge
`__arm2x86_abi_gen_NSEnumerateHashTable` was unresolved; that bridge is now
implemented and the output links. A `--version` check succeeds, while the real
CLI list throws during service connection. Even a successful CLI list would
not prove Xcode GUI runtime download, launchd/XPC identity, device boot,
signing, or runtime installation. Hao JIT
and Hao AOT remain independent; there is no automatic conversion from a newly
observed Hao JIT image to HAOAOT2 format. The dependency-miss queue is a
separate trigger for NullMoth providers. One local inventory found 902 ARM-only
dynamic libraries (3.14 GiB of source data); this is inventory evidence, not
proof that all candidates can be translated or loaded. A large first provider
was interrupted before publication, so it is not counted as a ready cache
entry. The bundled NullMoth source is under PolyForm Noncommercial; inspect the
full license before redistribution for a commercial purpose.

## 7. System Components and code-signing behavior

The maintainer's `/var/log/install.log` confirms that PackageKit accepted the
Xcode 27.2 GUI on several earlier runs. For example, on 2026-12-05 it accepted
Xcode PID 8708 at 01:10:35 CET and wrote the System Resources receipt at
01:14:26 CET. The package's `devicectl` postinstall step reported
`Bad CPU type in executable` during that run, so the receipt cannot establish
whether all installed tools worked. The exact signing state of PID 8708
is unverified.

On 2026-12-26 PackageKit recorded `Client not entitled for connection` for
both the embedded GUI and a root `xcodebuild -runFirstLaunch` attempt. The
inspected GUI stub had Hardened Runtime and the explicit Library Validation
flag, but did not carry Xcode's original
`com.apple.private.system_installd.connection` entitlement. The Beta 3 source
did preserve it; a later `--public-entitlements-only` change removed it. The
current fix restores only this entitlement on the primary Xcode stub and
leaves it off of build tools and helper stubs. The read-only
`scripts/diagnose-system-components.sh` helper accepts an explicit Xcode
bundle path and `--logs` to show PackageKit client records for that bundle.
The source fix has not yet been accepted in a fresh Xcode Components UI run.

Do not hex-patch DVTFoundation or InstallHelper, disable SIP, weaken AMFI, or
manually install internal Apple packages to disguise a broken code identity.
The project has not established that Xcode System Components can be installed
on every clean target. Keep UI installation as a separately tested
acceptance item.

## 8. Simulator status and prior experiments

Simulator installation is not supported by the alpha. On the experiment Mac,
an iOS 26.5 runtime appeared in native `simctl` after a local compatibility
repair, but Xcode's download remained at Preparing/Installing and service
connections dropped. iOS 27.2 appeared as unavailable on Intel. The component
downloader offered a universal runtime asset; changing the reported host
architecture or reusing an existing runtime did not produce an accepted
installation or boot.

The host stack changed during experiments. At one point an x86_64
CoreSimulatorService loaded an Intel CoreSimulator framework but then failed
on another missing Intel dependency such as ROCKit. Later Xcode 27 system
components left some host frameworks arm64e-only. A local Xcode 26.5 overlay
and device profile copy was tested, then the original host frameworks were
restored. Those scripts are excluded from the installer. A direct `simctl`
call through Hao later showed unresolved imports and a native memmove fault.

These observations mean the failure is not just a missing device profile or
one architecture flag. A supported simulator path must account for the full
CoreSimulator client/service dependency graph, architecture selection,
MobileAsset download and validation, XPC service identity, runtime
registration, and boot. It must not depend on Xcode 26 binaries in a public
release. Do not claim that deleting caches, changing version strings, or
redirecting a downloader fixes this without an end-to-end install and boot.

## 9. Settings and other observed failures

Xcode has reached the project UI. Settings opened in an earlier run, but
later launches crashed while Settings was laid out. One captured stack had
SwiftUI `AXIsVoiceControlEnabled`, deep AttributeGraph recursion, AppKit
split-view/window sizing, and Hao native-call/callback frames. Other reports
pointed to guest Swift metadata and callback handling. The targeted runtime
build added diagnostics and several guarded compatibility paths, but the
crash reoccurred. Therefore Settings is intermittent and unresolved.

Other smoke tests are also outside alpha acceptance:

- A sample project build failed when `actool`/`ibtoold` were launched through
  Hao.
- Icon Composer failed on an ARM-only CoreSVG dependency.
- Instruments failed to load an ARM-only USDLib proxy.
- DeviceHub crashed in a Hao Swift metadata/callback path.
- `simctl` command discovery and direct simulator listing have failed under
  Hao, as described above.

When diagnosing a new report, capture the timestamp, Xcode build, `libhao`
UUID, thread, parent process, and the exact action that triggered it. Separate
launchd/Finder GUI failures from earlier headless-agent launches. Redact
usernames, Apple IDs, device identifiers, paths, and project names before
sharing logs.

## 10. Installer package contents and exclusions

The local alpha PKG contains the GUI installer, a small native x86_64 launcher,
selected shell scripts, the exact Hao runtime/tools archive, pinned
`xcodes`/`ipsw` helper binaries with notices, and NullMoth ARM 2.7.0 source plus
x86_64 LLVM tools (subject to its Noncommercial license). It does not contain:

- Apple Xcode, XIP archives, macOS restore images, dyld shared caches, Apple
  SDKs, internal Apple packages, or simulator runtimes;
- Xcode 26 frameworks, Xcode 26 apps, or simulator-repair scripts;
- Homebrew, a generic Python runtime, or an Xcode 26 app/framework payload.

The installer offers an explicit **Prepare Xcode 26 asset-tool fallback**
action. It reuses an existing Intel-capable Xcode 26 or downloads Apple's full
Xcode 26.5 XIP and extracts it into the user's Application Support cache. It
does not bundle Apple binaries or replace the user's Xcode in /Applications.
The target obtains Apple software through Apple's authenticated flow. The
installer does not compile Hao on the target Mac. The maintainer build needs
Swift, Clang, Go 1.27+, a writable Go module cache, and the checksum-locked
helper binaries staged locally. For the full app rebuild, custom-fix flow,
local PKG, and signing procedure, see
[`BUILDING-INSTALLER.md`](BUILDING-INSTALLER.md).

## 11. Signing and notarization for a GitHub download

The GitHub product is a direct-download macOS installer package, not a Mac App
Store submission. Its correct release chain is:

1. Sign the installer app with an Apple **Developer ID Application** identity,
   Hardened Runtime, and secure timestamp.
2. Build the outer package with an Apple **Developer ID Installer** identity.
3. Submit the package to Apple's notarization service using `notarytool` and
   a configured keychain profile; wait for acceptance.
4. Staple the notarization ticket to the final PKG, validate the staple, and
   run `pkgutil --check-signature` and Gatekeeper's install assessment.
5. Publish the exact checked PKG and its SHA-256 only after the separate USB
   acceptance run succeeds.

The build entry point is `scripts/build-notarized-release.sh`. It requires
`APP_SIGN_IDENTITY`, `INSTALLER_IDENTITY`, and `NOTARY_PROFILE`; the profile is
created locally with Apple's `notarytool store-credentials` flow and must not
be committed. Do not put a certificate private key, P12 password, Apple ID
password, API private key, or notarization credential in GitHub source,
installer logs, or this repository. A future CI workflow must import a
short-lived signing key into a temporary keychain from protected secrets,
delete it at job end, and restrict publishing to a reviewed release workflow.

At the time of this document, the local keychain reports zero valid signing
identities. Therefore preview packages are deliberately unsigned and the
distribution-signing step is not complete. An App Store **Apple Distribution**
certificate is not interchangeable with Developer ID signing for this
GitHub-delivered PKG.

## 12. USB acceptance and support workflow

The USB handoff consists of the installer PKG, one combined source archive,
README, and SHA-256 sums. The source archive includes the whole project source
and the pinned Hao source in the same tree. There is no separate Hao archive.
The test Mac must match the pinned OS build and Xcode build for this payload.

Run the package install on the second Mac and check that the SwiftUI app
opens. Then test the Terminal action itself and the setup phases. Do not press
the installer setup button until the test user is ready for the in-place
Xcode modification. Collect the last completed checkpoint and redacted log
tail. Do not upload the handoff, publish a release, or claim clean-install
success until the result is reviewed.

For new fixes, open a focused pull request with source change, rationale,
sanitized logs, exact tested versions, and the limits of the test. Do not
include raw crash reports or proprietary Apple assets.

## 13. Further engineering references

- [Experiment log](EXPERIMENT-LOG.md): dated sequence of launch, embedding,
  Settings, simulator, command-line, and packaging outcomes, with fact vs.
  hypothesis labels.
- [Upstream research](UPSTREAM-RESEARCH.md): what Rebar, Maclator, NullMoth,
  LLVM/lld, and Hao upstream actually contribute and what remains unproven.
- [Diagnostics](DIAGNOSTICS.md): safe commands for recording build identity,
  architecture, cache UUIDs, process state, crash stacks, and simulator logs.
- [Local experiments](LOCAL-EXPERIMENTS.md): privileged simulator repair and
  static translator scripts retained for research but excluded from alpha.
- [Rebuild and customize the installer](BUILDING-INSTALLER.md): maintainer
  prerequisites, exact build commands, custom fix workflow, PKG packaging,
  signing, and notarization.
