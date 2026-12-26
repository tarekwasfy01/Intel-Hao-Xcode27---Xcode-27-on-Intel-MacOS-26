# Upstream and translator research

This note separates upstream project capabilities from what this repository
actually builds. Reading a README or observing a different project succeed is
useful for generating hypotheses; it is not proof that its code can be copied
into Hao or that Xcode 27 on macOS 26 will work.

## Hao runtime: the actual foundation

Upstream: [lythka/hao-runtime](https://github.com/lythka/hao-runtime), pinned
here at `d25585f7d4ad1215953fc0ee2fe9876c339e5944`. The repository was cloned
and checked on 2026-12-13; `main` still points to this exact commit, dated
2026-12-08. The newest other fetched branch is
`runtime/20261124-xcode-ios` (2026-11-24), so no newer commit was available to
integrate. The clone is retained at
`.work/hao-runtime-upstream-20261213-retry`. Every one of its 1,140 source
paths exists in the 1,629-file vendored tree, with 40 common files differing
because this tree also carries project modifications; preserve those local
differences during future upstream refreshes. The integration patch's last
recorded SHA-256 is
`685401a2dc2a0566e1ecc9b92663c9c6bb0cc34b5d0e0419c2cb4176d716f44c`, but the
patch is stale: reverse-apply fails in `runtime.c` and `dsc.c`. Treat the full
vendored source tree as canonical until the patch is regenerated from the exact
pinned upstream tree. Existing prebuilt release artifacts still use the
earlier base recorded in their manifest; updating vendored source alone does
not update those binaries.

The upstream describes an ARM64/ARM64e-on-Intel runtime with a Mach-O loader,
interpreter, JIT, AOT cache support, and bridges between guest code and native
host libraries. It also has a broader system-integration project involving
HaoExec, system executables/frameworks, a kernel extension, and reduced
platform security on its macOS 27 target. This Xcode project does **not** use
that system installation route: it embeds Hao's launcher/runtime into the
Xcode application bundle and keeps SIP enabled. The project's patch and
payload are pinned to this experiment's exact cache and Xcode identities.

Relevant implementation areas in the vendored tree include the Mach-O and
shared-cache loader, `src/jit.c`, native call and callback bridges,
Objective-C/Swift metadata handling, guest code-signature policy, and
`tools/hao-embed`. Read the source and upstream compatibility docs before
changing a boundary. A change to import resolution, memory lifetime, unwind
behavior, or signing policy can make the app appear to progress while
silently corrupting state.

## Rebar

Local research copy: `.work/rebar` (development scratch space, not shipped).
Upstream: [OverlordDev/rebar](https://github.com/OverlordDev/rebar). The local
README describes an ARM64 interpreter, x86_64 JIT, Mach-O loader, and bridge
to host libraries. Its `rebar-wrap` concept wraps an app executable with a
native x86_64 shim while preserving the original ARM payload and bundle
metadata.

The local changelog claims a separate test environment ran Xcode-beta,
DeviceHub, and a SwiftUI `xcodebuild`/asset-tool path. It also mentions
Swift optional extra inhabitants and Optional<any P> State/Binding conversions,
among other SwiftUI and DeviceHub fixes. This is a valuable list of candidate
areas to compare against Hao's ABI and callback implementation.

**It is not a validation of this project.** The reported environment was
macOS 27.2.1 build 26B131 on a different Intel Mac, not this pinned macOS 26
target. The local Rebar source was inspected for behavior and licensing; no
Rebar patch was transplanted into the Hao build and no equivalent fix is
confirmed. Rebar is MIT-licensed according to its included local license;
verify the current upstream license and notices before redistributing any
code copied in the future.

## Maclator

Upstream: [linuxkid473/maclator](https://github.com/linuxkid473/maclator).
The useful integration idea already represented in this repository is
recognizing an existing Maclator-style guest sysroot/cache layout. The
`scripts/prepare-hao-guest-root.sh` flow can use a compatible guest shared
cache as a source for Hao's expected guest-root layout.

That is a **guest environment/cache source**, not an ARM translation engine,
not an Xcode downloader, not a CoreSimulator XPC proxy, and not a way to make
an ARM-only system service load as native x86_64. The exact cache identity
still has to match the release manifest. Maclator itself is not bundled in the
alpha; review its current license before incorporating code or artifacts.

## NullMoth / LLVM translator experiments

The bundled source and prebuilt x86_64 LLVM tools are under
`source/nullmoth` and are copied into the installer app as
`InstallerPayload/upstream/nullmoth`. This is a separate NullMoth translator,
not part of Hao's cache/runtime. Its license is PolyForm Noncommercial 1.0.0;
the bundle is suitable only where those terms permit the intended use.

This repository now carries a small local source adaptation in
`source/nullmoth/lib/arm2x86/interp/host_facts.c`: `a64_is_rf_callee` is
strong and image-local instead of weak-coalesced. Separate translated dylibs
have distinct return-fallthrough tables; routing this predicate through one
process-global weak symbol could consult the wrong provider. This local delta
is included in the installer payload and is not an upstream release claim.

Earlier local attempts were incomplete:

1. One run had no x86_64 slice in the requested input and stopped because
   `ARM_IMAGE` was unset.
2. A later run stopped because the image contained data segments but
   `ARM_FIXUPS` was unset. Chained-fixup pointer words cannot be treated as
   ordinary raw data.
3. Runs that reached xlat2 aborted during dyld initializers. The logs show
   abort/SIGABRT paths, not a completed native executable or a simulator boot.

The selected universal `simctl` launcher successfully ran `--version`. The
first `list runtimes` attempt stopped at the missing
`sim_NonNullUTF8String` Objective-C category method in CoreSimulatorUtilities.
The dependency-closure pass now includes ARM-only absolute dylibs. A local
bridge for `NSEnumerateHashTable` fixed the link, and a two-phase ObjC
registration change resolves classes across all translated images before
patching references and adding categories. After those changes, `--version`
continues to work and `list runtimes` reaches `SimServiceContext`, but throws
while connecting to CoreSimulatorService. The translation script's initial
service search missed the XPC bundle because it searched under `Resources`;
that path is now corrected. The service and its ARM-only closure have now also
translated and linked (11,343 analyzed functions; 12,468 translated over eight
shards). This output is still not a supported XPC service: it was not launched,
and its launchd registration, code identity, and entitlements have not been
validated.

## LLVM, lld, classic ld, and the “concatenate shards” idea

The earlier linker work concerned hundreds of Mach-O object shards and a
multi-gigabyte output. Object files are not independent byte ranges that can
be concatenated to create an executable: the linker resolves symbol tables,
relocations, section placement, chained fixups, Objective-C/Swift metadata,
initializers, and load commands. Copying object bytes would leave those
relationships unresolved.

Mach-O section file offsets and relocation fields impose format/range
constraints. On x86_64, common PC-relative call and RIP-relative data
relocations use signed 32-bit displacements; a layout beyond that range needs
appropriate code generation or a correct linker transformation. Splitting
into dylibs would require explicit exports, data/GOT semantics, dependency
edges, and ABI handling; `-undefined dynamic_lookup` does not automatically
solve global-data references or cycles. The historical shard-link exercise
was not turned into the current installer or runtime build pipeline. LLVM/lld,
Xcode 26 object files, and concatenation scripts are not installer
dependencies.

## Ideas investigated but not adopted

### Redirect Xcode's simulator download

A background watcher that kills `simdiskimaged` and invokes `xcodes` is not a
safe redirect. The GUI downloader owns download state, authentication,
integrity checks, package metadata, and installation transactions; killing
its service can leave a partial transaction. `xcodes` installing a runtime
does not guarantee that the matching Intel service stack can mount or boot it.
No watcher is included.

### Spoof host architecture or runtime availability

Changing `uname`, `sysctl`, version strings, or Xcode wrapper guards can make
an asset appear selectable, but it does not create missing x86_64 code,
correct pointer fixups, compatible XPC identity, or a runnable service. Local
wrapper version-guard edits did not complete installation. The public alpha
does not spoof architecture or claim simulator compatibility.

### Pretranslate every ARM image during install

The current AOT worker is usage-aware and incremental: it observes JIT-used
Xcode bundle images and invokes Hao's own cache mechanism for eligible images.
The NullMoth action separately translates the selected Simulator host command
and its ARM-only absolute dylib closure into NullMoth's own output bundle.
There is no verified path that converts those outputs into Hao cache entries,
transforms arbitrary unloaded plugins, or replaces launchd/XPC-managed system
services. Hao cache entries remain subject to Hao's format, identity, and
validation rules.

## Adoption checklist for any upstream code

Before porting a fix, record the exact upstream commit, license, source file,
behavioral contract, and the closest Hao equivalent. Then identify differences
in guest ABI, host OS, cache identity, signing, and callback conventions. Add a
small reproducer and a regression test in the relevant runtime test suite;
compare native ARM behavior with Hao behavior; confirm invalid inputs still
fail safely; and update the patch/provenance record. Do not copy binaries,
Apple assets, or code with incompatible licensing into a public release.
