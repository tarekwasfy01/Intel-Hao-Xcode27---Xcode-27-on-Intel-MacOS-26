# Hao integration

This page is a short entry point. The full source lineage, exact build pins,
runtime model, Xcode embedding pass, project-specific runtime changes,
diagnostic evidence, and unresolved compatibility boundaries are documented
in [TECHNICAL-GUIDE.md](TECHNICAL-GUIDE.md#2-what-the-runtime-does) and its
[Hao integration section](TECHNICAL-GUIDE.md#3-hao-integration).

## Source and provenance

The complete source used by the Hao build is in `source/hao-runtime/`.
The vendored source declares upstream commit `d25585f7d4ad1215953fc0ee2fe9876c339e5944`. A fresh remote check was unavailable in this session. The integration patch is `patches/hao-runtime/xcode27-tahoe.patch` (SHA-256 `685401a2dc2a0566e1ecc9b92663c9c6bb0cc34b5d0e0419c2cb4176d716f44c`), but it is stale relative to the vendored source: its reverse-apply check fails in `runtime.c` and `dsc.c`, and the exact pinned upstream base is not available locally to regenerate and validate it. The complete vendored tree is canonical for review; do not use the stale patch to produce a release. A targeted Foundation indirect-result fixture passes, but iOS asset compilation and real-project builds remain unresolved. The upstream license and notice remain beside the source.

## Key boundaries

- Hao performs runtime guest translation; embedding skeletons are not AOT
  machine-code translations.
- The prebuilt payload is tied to one macOS build, one Xcode build, and exact
  host and guest shared-cache UUIDs.
- Library validation remains enabled. Do not patch Xcode's privileged
  component installer, disable SIP, weaken AMFI, or fabricate an Apple
  signature.
- The optional AOT worker is usage-driven and resumable. It does not guarantee
  that every image can be translated, and it does not repair XPC identity or
  missing guest ABI support.
- NullMoth has a separate provider cache for prepared ARM-only dylibs. The
  scan covers the selected Xcode bundle and Developer private frameworks.
  Hao resolves callable exports from the translated Mach-O export trie because
  dyld `dlsym` does not expose xlat2's generated wrappers on this host. The
  Xcode launcher tries a matching provider before ordinary guest/JIT loading
  for app-domain libraries; missing or rejected providers fall back to Hao's
  guest/JIT path. Providers are not HAOAOT2 and do not provide
  launchd/XPC service identity. The installer now also embeds universal
  executable files under `Xcode/Contents/Applications` as Hao stubs, allowing
  developer apps such as Icon Composer to enter Hao's guest dependency
  resolver instead of using their native x86_64 slices. Tool launch and
  provider ABI behavior still need end-to-end validation.
- Settings remains intermittent, project builds fail in asset/interface
  tools, and Simulator is outside alpha scope.

Do not treat old simulator host overlays, Xcode 26 framework copies, or local
repair scripts as installer dependencies. They are excluded from the alpha.
