# Hao integration

## Verified real-project builds

The current installer uses Xcode 27.2 with Hao translation. On the
maintainer's Intel Tahoe host, ChemSplash iOS Release and OceanMapDownloader
macOS Release completed after installation. The local builds were unsigned
and used the trusted-source Swift plugin override. PyManager iOS exceeded
the test limit during storyboard compilation. See
[post-install evidence](BETA4.13-POSTINSTALL-TESTS.md).

The Xcode 26.5 native asset fallback remains available. Simulator boot and
distribution upload have not been verified. Earlier runtime evidence is
recorded in the [runtime report](BETA4-BUILD-TESTED-RUNTIME.md).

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
  executable files across the full `Xcode/Contents` tree as Hao stubs, allowing
  developer apps such as Icon Composer to enter Hao's guest dependency
  resolver instead of using their native x86_64 slices. Tool launch and
  provider ABI behavior still need end-to-end validation.
- Settings remains intermittent, project builds fail in asset/interface
  tools, and Simulator is outside alpha scope.

Do not treat old simulator host overlays, Xcode 26 framework copies, or local
repair scripts as installer dependencies. They are excluded from the alpha.

## Executable coverage audit

`scripts/inventory-xcode-mach-o.py Xcode.app/Contents --output report.json`
inspects Mach-O headers across the bundle. It records architectures, image types
and whether the Intel executable loads Hao or contains a self-contained guest.
The report is an inventory, and does not prove that the image executes correctly.
`--verify-list paths.txt` checks the executable paths selected by the embedder.
The installer now runs that check after embedding.

On 2026-12-25, the isolated staging bundle contained 345 universal executable
paths, of which 292 had Hao loads and 53 still used their original Intel slices.
The 53 were embedded in a separate local copy using newly generated skeletons.
All 345 then had Hao loads, and `xcodebuild -version` returned Xcode 27.2.
The candidate also contained 909 ARM-only dylib paths and 50 ARM-only Mach-O
bundles. Those counts include platform SDK and simulator assets; they must not
all be loaded as macOS host libraries. Libraries and bundles use Hao's guest
loader or a validated NullMoth provider where supported. The executable stub
format cannot directly replace a dylib or bundle. No complete translation or
successful launch of those images has been established. The runtime remains
ineligible for release until its cache ABI and end-to-end build gates pass.

The 345-path audit describes the fully embedded local copy before the Python
launcher control experiment. Embedding the universal `python3.9` launcher
caused its `posix_spawn` handoff to fail. The Python.app executable itself ran.
Restoring only the original launcher in the isolated copy restored `python3.9 -V`.
This is a remaining process handoff issue. The installer does not currently
apply that native control exception. Actual builds with the control copy
reached `actool` and `ibtool`; see the build logs in `.work/coverage-builds`.

The audit also reads Mach-O build platforms. Among the 909 ARM-only dylib
paths, 693 report macOS, 79 report macOS and Mac Catalyst, 6 report only Mac
Catalyst, and 131 target other Apple platforms. The optional NullMoth scan
now skips known non-host platforms. Unknown platform metadata remains eligible
for diagnosis. A provider translation of AccessibilitySupport still failed
because the image has no recoverable function boundaries. A reexport-only
framework requires resolving its reexports; no provider was published.

With the native Python launcher control in place, the PyManager iOS device
build reached `actool --print-asset-tag-combinations` and `ibtool --version`
then exceeded the 150-second limit. The RAM - Disk macOS target reached build
description creation and failed to write `Session.modulevalidation`. These
runs do not establish successful compilation. Logs are in
`.work/coverage-builds/ios-real.log` and `mac-ram.log`. The macOS retry uses
explicit module cache paths and is recorded in `mac-ram-cache.log`.

The macOS retry with explicit module cache paths still failed to write
`Session.modulevalidation` (exit 65). The iOS run timed out at 150 seconds.
Both retained logs show CoreSimulator XPC failures. No successful full build
was established. The 24 installer regression tests passed. The local candidate
contains a native Python launcher control and is not a distributable runtime.

### Python bootstrap and build coverage follow-up

A fully translated Python 3 framework launcher reproduced `posix_spawn` error
86 (EBADARCH) when it requested the ARM slice of its embedded Python.app.
Keeping the universal `Python3.framework/Versions/*/bin/python3.9` launcher
native while embedding the Python.app executable restored `Python 3.9.6`.
The universal scan preserves that bootstrap launcher. Other launchable Xcode
images continue through the normal scan. This exception is not evidence that
all child-process launches work.

A small Objective-C module probe compiled through the embedded Clang with a
fresh module cache. A full RAM - Disk build under the restricted command
sandbox reported an unwritable module session file, including with explicit
cache paths. With normal Xcode cache/service access, a separate build reached
external tool execution. See the bounded build logs under
`.work/coverage-builds/` for the final results. The local CoreSimulator host
reported 1051.54 against Xcode's expected 1174.21.

### Self-contained asset tools

For CLI builds, set `INTEL_HAO_ASSET_VERSION_CACHE` to a private writable
directory to opt into caching successful `actool --version --output-format xml1`
responses. The wrapper keys entries by the tool and runtime hashes, guest root,
and JSC policy. Other invocations are forwarded to Xcode's asset compiler.
Build service environment propagation still needs validation on a full build.

The embedding pass also handles the macOS and iPhoneOS platform copies of
`swift-plugin-server`. The macOS copy is needed for SwiftUI macros such as
`@State`. An unsigned local RAM - Disk debug build completed with this server
embedded and the compiler plugin sandbox enabled. Other platform copies still
require separate validation.

The embedding step builds self-contained Hao entry points for `actool`,
`ibtool`, and `ibtoold` after the regular image scan. These tools retain
library validation. The installer uses the same embedding script as the
isolated test candidate. This covers the executable entry points, not every
possible external service or plug-in.

On the Intel Tahoe 26.7.4 test host, an isolated candidate with the current
runtime successfully queried asset-tag combinations, compiled an iOS asset
catalog to `Assets.car`, and compiled a macOS storyboard to a
`.storyboardc` directory. Cold invocations took approximately 73–87 seconds.
The smoke runner therefore allows 240 seconds for asset probes by default
(`--asset-timeout`). A generated local AOT cache was rejected by the
runtime's trust policy for these library-validated tools. These successful
probes used the normal JIT path. Full project builds and simulator support
must be evaluated separately.

### Native Interface Builder for CLI builds

A stack sample of the stalled PyManager iOS storyboard compiler showed
`ibtoold` waiting in `xpc_connection_send_message_with_reply_sync`. The
stack does not identify the remote service. Native Xcode 26.5 Interface
Builder compiled and linked the same LaunchScreen with PyManager's target
devices and deployment version.

For projects compatible with a locally installed Intel Interface Builder,
set `INTEL_HAO_NATIVE_IB_DEVELOPER_DIR` to that installation's absolute
`Contents/Developer` path when invoking `scripts/xcodebuild-hao.sh`.
The wrapper sets `IBC_EXEC` for the build. Xcode 27 still selects the SDK
and handles asset catalogs. Use the same DerivedData path on retries to
reuse successful build steps. Leave the variable unset for projects that
require Xcode 27's storyboard compiler.

### Child process architecture selection

When an intercepted posix_spawn returns EBADARCH, Hao can retry an embedded
Xcode helper using its verified x86_64 slice. The retry preserves file actions,
arguments and environment. It applies to ordinary user processes and only to
recognized spawn attribute layouts. Both slice signatures and the Hao binding
are checked before the retry. Native calls passing through libhao_identity
also use this retry when libhao is loaded.

An ARM-only executable still needs an embedded Intel stub before it can run.
XPC services launched independently by launchd need their own executable and
compatible service identity. The runtime cannot change launchd's architecture
selection through a guest posix_spawn hook. Unknown spawn attributes and
unverified programs retain the original error.

The same fallback is available for intercepted posix_spawnp and execve/execvp
calls. PATH searches use the first executable candidate. Exec retries use
POSIX_SPAWN_SETEXEC with the Intel architecture preference. Verification is
skipped in a fork child before exec because Security.framework calls there
are not safe. Direct syscalls and independently launched services can bypass
these interposers.

### Skeleton coverage audit

The audit distinguishes Hao-linked executables, unwrapped macOS executables
with or without a matching skeleton, and binaries built for other platforms.
It only inspects files. A ready skeleton does not prove that the installed
executable uses it or that the tool runs successfully.

```bash
python3 scripts/audit-hao-skeleton-coverage.py \
  --tools /path/to/hao/tools --skeletons /path/to/skeletons \
  --paths /path/to/executable-list.txt --report /tmp/hao-coverage.json
```

Use `--xcode /path/to/Xcode.app` instead of `--paths` to scan the entire
application. The scan reports load-command linkage, not execution success.

Skeleton pairs are keyed by the original image hash. The installer checks
their Mach-O section layout and zeroed carried sections before reuse.
If filling a pair fails, the embedder attempts a native relink when the
local toolchain is available. The recovery path selects Command Line Tools
and its SDK when installed. Linker skeletons do not translate dylibs,
simulator targets or missing XPC service identities.

### Xcode child executable routing

When an intercepted spawn or exec returns `EBADARCH`, Hao first tries the
existing verified embedded Intel slice. For an unembedded ARM-only executable
inside an Xcode app bundle, it can instead launch the sibling Hao CLI on x86_64.
The CLI checks the guest signature and translates the guest. The original
argument vector (including argv[0]), environment and spawn file actions are
passed through the routing path. Native executables are left alone.

The installer copies the matching CLI next to libhao in HaoRuntime. Root,
set-ID processes and fork children before exec are excluded. This does not
intercept independently launched launchd/XPC services or guarantee support for
every guest instruction. The routing unit test uses a mock spawn and an
ad-hoc-signed ARM fixture, so it checks handoff construction, not successful
translation of an arbitrary Xcode tool.

Run `scripts/test-hao-child-routing.sh <runtime-build-directory>` after
building the runtime on an Intel Mac with the Command Line Tools installed.

### Shared leaf dispatch for asset tools

Hao remains responsible for guest control flow, memory, native calls and
process creation. The optional leaf adapters accept only the existing
register-only instruction allowlist. With `INTEL_HAO_JIT_LEAF=1`, JIT
interpreter helpers may use the same adapters without disabling native
JIT blocks. A result is committed only after comparison with Hao's
reference interpreter. A disagreeing backend is quarantined for the
process; a declined instruction falls back normally. The existing
interpreter race remains available separately.

`INTEL_HAO_BACKEND_TRACE=1` reports library loading and the first
reference-validated execution per backend. A load message alone does not
prove execution. `INTEL_HAO_BUNDLED_DYNARMIC=1` enables the optional
Dynarmic adapter. These experimental paths are opt-in because running
another JIT inside a translated process has performance and exception
handling implications. See `source/lumenwing/INTEGRATION.md`.
# NullMoth installation prewarming

After Xcode launches, the installer schedules a per-user background scan using
`translate-full.sh`. It prepares separate x86_64 providers for eligible
ARM-only libraries in the selected Xcode and developer framework locations.
Completed providers are reused. The scan can pause when disk space is low.
Set `INTEL_HAO_NULLMOTH_PREWARM=NO` to skip automatic scheduling.

Hao checks provider metadata when loading a matching library and retains its
guest/JIT path when no usable provider exists. Translation does not establish
that a library is safe to execute independently. Executable translation and
CoreSimulator XPC services require separate validation. The scan does not
replace system frameworks or start translated system services.

The background log is in
`~/Library/Logs/Intel-Hao-Xcode27/nullmoth-prewarm.log`. Use the installer’s
Translate / cache ARM-only libraries action to run the scan manually.
The local provider execution smoke test is available with
`scripts/test-nullmoth-provider-call.sh`. It builds a small ARM64 dylib,
translates it, resolves its callable export through Hao's provider interface
and invokes it from an x86_64 process. This tests the basic bridge, including
canonical image paths. It does not establish compatibility with complex
Swift, Interface Builder, or CoreSimulator services.
# Background executable translation

The background prewarm also inventories macOS ARM64 executables under the
selected Xcode bundle. NullMoth attempts each image independently and keeps
successful outputs under `~/Library/Application Support/Intel-Hao-Xcode27/translations/xcode-tools`.
The scan continues past unsupported images and pauses at the free-space
reserve. Rerunning `scripts/translate-full.sh --executables-only` reuses
matching cached outputs. The ordinary library provider scan runs separately.

These are standalone NullMoth outputs, separate from Hao's library providers.
They remain pending runtime validation. For an explicit experiment,
`scripts/run-nullmoth-tool.sh /path/to/embedded/tool [arguments]` selects a
matching cached executable or starts the original embedded tool. The rebuilt
Hao runtime also checks this cache during intercepted architecture retries.
The launcher enables selection by default when the translator fingerprint is
available. Set `INTEL_HAO_NULLMOTH_EXECUTABLES=0` before launching to disable
selection. Source and output hashes and the embedded tool identity are checked
before use. An immediate spawn failure retries the embedded executable.
Successful spawning does not establish that the translated tool completes
correctly. Hangs, later crashes and incorrect output do not trigger this
fallback. Independently launched XPC services are not intercepted.
System XPC services, SDK target binaries and non-executable bundles are not
made runnable by this scan.

For experimental CLI builds, set `INTEL_HAO_NULLMOTH_EXECUTABLES=YES` when
invoking `scripts/xcodebuild-hao.sh`. Its asset and Interface Builder wrappers
then select matching cached NullMoth executables, falling back to the embedded
Hao tool when no cache entry exists. This mode is opt-in until real project
builds validate those outputs. This CLI option is separate from the native
Hao GUI child-routing setting.
# Parallel background scheduling

The installer schedules executable translation and library inventory
independently. The library inventory queues one path per file for the existing
NullMoth worker. Live Hao misses are handled before queued prewarm entries.
The worker processes one prewarm entry at a time and retains its existing
retry, disk-reserve and provider-validation behavior. Manual
`translate-full.sh` remains available for an explicit full scan.
The executable cache remains separate from the library provider cache. Native
child routing can select it on an architecture retry; explicit invocation is
also available for individual validation. The installed Hao binary must be
rebuilt and embedded for the native routing changes to take effect.
