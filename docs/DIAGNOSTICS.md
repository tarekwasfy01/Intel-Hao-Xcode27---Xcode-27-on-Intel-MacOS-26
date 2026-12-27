# Diagnostic runbook

# Simulator testing

For compatible apps, use a separate Xcode 26 Simulator installation.
See [Simulator workaround](SIMULATOR-WORKAROUND.md) for setup and limitations.

## Current known-good project build evidence

The published Beta 4 Hao runtime completed unsigned Release builds for
BigTIFFViewer (macOS), PyManager (iOS device SDK), and ChemSplash (iOS device
SDK) on Intel macOS 26.7.4 / Xcode 27.2. These real-project builds used the
Xcode 26.5 asset-tool fallback and a local CoreDevice client overlay. Xcode 27
Simulator service operation remains unavailable, and the runtime cache-table
validation is still marked `unverified-cache-mismatch`. Start from the exact
hashes and boundaries in [BETA4-BUILD-TESTED-RUNTIME.md](BETA4-BUILD-TESTED-RUNTIME.md);
do not infer that a newer source checkout, another host cache, or every Xcode
tool has the same result.

## Beta 3 verification

Compare the installed runtime's SHA-256 and host cache UUID against
`releases/prebuilt-tahoe.json` before comparing results. Beta 3 repeat tests
passed unsigned macOS GeoDataConverter and iOS device ChemSplash. The
`legacy-unverified` ABI status remains a limitation. Record the exact Xcode
build, host UUID, runtime hash and full build log for failures. A plain
`x86_64` cache requires separate validation and a matching payload.



Use this page to capture enough context to reason about a failure without
guessing from one screenshot. Most commands below are read-only. Running
Xcode, `xcodebuild`, `xcrun`, or a simulator can have side effects and should
be treated as a separate test action.

## 0. Check runtime tables before spending time on a build

Hao's compiled-in ABI tables are bound to an exact native dyld cache UUID.
Run the upstream catalog gate against the cache selected for the target before
building or publishing a runtime:

```sh
python3 source/hao-runtime/tools/hao_catalog_gate.py \
  /System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_x86_64h
```

The host-specific build script runs this automatically before it generates
Xcode skeletons. A nonzero result means the runtime is not validated for that
host; do not bypass the gate by editing `generated.lock` or changing only the
cache UUID. The upstream source documents that generators for the compiled-in
tables are not included. Regeneration needs the real generator process and
matching Apple cache inputs, followed by this gate.

For the maintainer host at macOS 26.7.4 / 25G424, the native cache UUID is
`196F330150DA380B8364BE52D4538D1B`. The current vendored source has 16
cache-bound tables tied to other UUIDs, including `262FA161F25B34F2B18BC7ED4369D620`
(macOS 27.2.1 / 26B131). The source compiles, but this mismatch blocks a valid
Tahoe runtime candidate.

Also compare AOT format versions when investigating long cold builds. The
current source expects format 10; the root-owned cache files left by the
previous installed runtime are format 8. Old files are rejected and JIT is
used until caches are regenerated for the embedded runtime. Do not edit AOT
headers or make an old cache appear current; AOT code is runtime- and
image-bound.

## 1. Record the test identity

Set paths for the instance actually being tested. Do not assume `/Applications/Xcode.app`
and `/Applications/Xcode-27.2.0.app` are the same bundle.

```sh
XCODE="/Applications/Xcode-27.2.0.app"
DEVELOPER="$XCODE/Contents/Developer"

/usr/bin/sw_vers
/usr/bin/uname -m
/usr/bin/arch
/usr/bin/defaults read "$XCODE/Contents/Info" CFBundleShortVersionString
/usr/bin/defaults read "$XCODE/Contents/Info" CFBundleVersion
/usr/bin/dwarfdump --uuid "$XCODE/Contents/MacOS/Xcode"
/usr/bin/lipo -archs "$XCODE/Contents/MacOS/Xcode"
/usr/bin/shasum -a 256 "$XCODE/Contents/MacOS/HaoRuntime/libhao.dylib"
/usr/bin/dwarfdump --uuid "$XCODE/Contents/MacOS/HaoRuntime/libhao.dylib"
```

Record the time and exact action immediately before the failure. For reports,
record process architecture, parent process, macOS build, Xcode build, runtime
UUID, incident time, exception type, faulting thread, and the first meaningful
frames above the system signal machinery. Do not infer cause from exception
type alone.

## 2. Verify guest and host cache identities

The current guest cache UUID is pinned in `releases/prebuilt-tahoe.json`. The
native host cache is a separate identity. The validator takes the guest cache
path and an optional manifest path; it also checks the pinned `ipsw` helper
hash. Use it rather than substituting a cache because its filename or OS
marketing version looks similar:

```sh
cat releases/prebuilt-tahoe.json
./scripts/validate-guest-cache.sh /path/to/guest-cache
```

Do not download or distribute Apple restore images or shared caches through
GitHub. A mismatch means the prebuilt skeleton/runtime payload is not accepted
for that host/guest combination.

## 3. Check executable architecture and dependencies

For a specific binary:

```sh
/usr/bin/file "/path/to/binary"
/usr/bin/lipo -archs "/path/to/binary"
/usr/bin/otool -L "/path/to/binary"
/usr/bin/codesign -dvvv "/path/to/binary" 2>&1
```

For Xcode's embedded runtime and the launcher:

```sh
/usr/bin/lipo -archs "$XCODE/Contents/MacOS/HaoRuntime/libhao.dylib"
/usr/bin/codesign -d --entitlements :- "$XCODE/Contents/MacOS/Xcode" 2>/dev/null
```

Architecture presence does not prove that all transitive libraries, imports,
entitlements, ABI bridges, or XPC services are compatible. Avoid publishing
full code-signing output if it contains machine-specific paths or identities.

### Hao `no skeleton <sha256>` during embedding

This means the target Mach-O image's exact source bytes do not have a matching
`.skel` and `.json` pair in the release payload. It is an image-inventory
mismatch, not by itself a dyld shared-cache UUID failure. The installer checks
the payload file hashes and the selected Xcode image coverage before it writes
`HaoRuntime` or changes executable slices. On a coverage failure, the log names
the image path and SHA-256; restore a pristine Xcode from the cached Apple XIP
or rebuild the payload from the exact Xcode image set. Do not retry embedding
against a partially translated Xcode bundle.

### Xcode is killed before Hao starts: restricted entitlements on an ad-hoc stub

If the kernel log reports `adhoc signed but contains restricted entitlements`
for `Contents/MacOS/Xcode`, the Intel slice inherited Apple-only entitlements
from the ARM executable. AMFI rejects the process before Hao can initialize.
The Beta 3 source and current PackageKit logs identify a narrower cause: the
primary Xcode stub must preserve Xcode's source
`com.apple.private.system_installd.connection` entitlement. The current
embed path had dropped it with `--public-entitlements-only`, which matches
PackageKit's `Client not entitled for connection` denial. The installer now
preserves that one source entitlement only on the primary Xcode stub, while
keeping Library Validation enabled and rejecting DisableLV. The rest of the
Xcode-private entitlements, application identity, and temporary exceptions
remain stripped. `xcodebuild`, `actool`, `ibtool`, `ibtoold`, Swift plug-in
servers, and other child stubs do not receive the system-installer exception.
The installer app bundles this repository's current `hao-embed` and its four
Python support modules, so an older embedder inside a cached/runtime archive
cannot silently restore the unsafe entitlement-copy behavior.
The installer-app build runs the entitlement-filter fixture against that exact
bundled copy, including Apple-private, application identity, and temporary
exception keys, before it packages the app.

The generated-stub validator requires this entitlement on the primary Xcode
stub and rejects it on child tools. This matches the earlier Beta 3 embed
policy without restoring Xcode's unrelated private entitlements.

The installer checks the main Xcode stub and each image-set stub for this
scoped entitlement policy and for DisableLV. A failure is reported before
claiming the image is ready. This source-level fix still needs a rebuilt
installer and a fresh Xcode Components UI acceptance run; it is not evidence
that the service now succeeds on every host.

### `Swift plug-in server embedding failed` during install

The iOS Swift macro server is embedded as a self-contained Hao executable so
the macOS sandbox does not have to reopen its signed ARM image after launch.
That specialized relink needs a working native Intel Apple linker. The
privileged embed phase smoke-tests candidate toolchains before modifying
Xcode, preferring the installed Command Line Tools and their SDK, then trying
the selected Xcode 27 toolchain. It does not silently select Xcode 26.

If the log says `No native Intel Apple linker passed the smoke test`, install
Apple Command Line Tools and resume the installer. If the embed still fails,
the log now includes Hao's complete linker diagnostic and command; capture
those lines with the diagnostic report. Do not replace the original Swift
plug-in server by hand. Xcode installations without the iOS platform/server
skip this optional embedding step instead of failing the entire installation.

The linker preflight is deliberately before the first Xcode mutation. It
checks that clang and `ld` contain an x86_64 slice, that the selected SDK
exists, and that a tiny x86_64 executable can be linked. The current
preference order is Apple Command Line Tools, then the selected Xcode 27
toolchain. This passed in an isolated fixture using the maintainer host's
Command Line Tools; it is not yet a clean install result from the second Mac.
If the preflight fails, preserve the diagnostic and resume only after the
native linker prerequisite is corrected.

Collect the bundle-wide ARM-only and universal launchable executable lists before the first embed. The universal
inventory covers `Contents` and includes only regular executable Mach-O images
with both x86_64 and ARM slices, `MH_EXECUTE`, and `LC_MAIN`; frameworks and
other libraries are not process images. Hard-linked aliases stay in the list
so the embedding phase can split aliases before changing any executable.
Create ML in the original Xcode 27.2 bundle is ARM-only. After the first
embed it has an Intel slice, so a fresh universal scan would select it again
and ask for a skeleton keyed to the modified executable.

The embedder's `--in-place` mode preserves the Mach-O inode, so one write also
updates every hard-link alias. The installer must embed each inode only once
when its aliases resolve HaoRuntime through the same relative path. If aliases
need different runtime paths, the installer first gives those paths separate
files and then embeds each original image once. Repeating an in-place embed on
the second name of an already changed inode changes the source hash and used to
produce a late `no skeleton <sha256>` error even when the release payload had
the correct skeleton. The `embed-xcode-image-set.py` helper handles this for
both ARM-only images and universal developer tools.

### Host dyld cache UUID mismatch

The current `releases/prebuilt-tahoe.json` pins the native `x86_64h` cache
UUID `196F330150DA380B8364BE52D4538D1B`. Cache discovery and the embedder
accept either `x86_64` or `x86_64h`. The same two-name discovery is used by
interface-unit validation, payload creation, live identity checks, and the
release catalog gate. The embed phase can locally relink Hao skeletons against
the selected host cache before changing Xcode. No Apple cache file is copied
into the installer. This does **not** make the current
runtime compatible with every cache: Hao also has compiled-in ABI tables tied
to particular macOS/cache inputs. The release builder checks those tables
before compiling or generating skeletons and exits if they do not match.
Relinking skeletons alone cannot correct stale ABI data.

Issue #1 reports this condition on a MacPro6,1 / Xeon E5-2697 v2, macOS
26.7.4 (25G424), with only an `x86_64` shared cache. Hao's documented CPU
floor is AVX (Sandy Bridge or later), so lack of AVX2 alone does not disqualify
this Ivy Bridge CPU. However, the currently vendored ABI tables are generated
for macOS 27.2.1 / 26B131, while this installer targets Tahoe 25G424.
End-to-end support for the reporter's x86_64-only cache remains blocked until
matching tables are generated and validated. The builder reports the selected
cache subtype and UUID, then fails fast with this distinction. A cache UUID
mismatch alone does not implicate OCLP; no patch-revert experiment is currently
needed.

### Xcodebuild stalls during CoreSimulator profile discovery

On the Tahoe host, fresh `xcodebuild` attempts for both an actual iOS app and
an actual macOS app spent their bounded run enumerating simulator device types
and reported that `profile.plist` lacked legacy screen keys. The initial
profile pass repaired 124 profiles whose screen dimensions were present in the
newer `ScreenDimensionsCapability` form. A subsequent live `simctl` scan still
found eight older profiles whose display data is stored in
`capabilities.displays`. The repair helper now reads both forms; its second
system apply is pending. The failure happened before Swift compilation or
asset-catalog completion, so it does not establish an app-source error.

The installer now runs that reversible compatibility step in its privileged
phase before launching Xcode. It backs up original profile files and copies
only existing screen dimensions from each profile's own capabilities file;
it does not import Xcode 26 profiles or simulator binaries. The first
post-repair real-app build is still required to establish whether this clears
the observed stall. Use the script's `--restore` mode to restore the saved
profile files.

## 4. Capture process and GUI launch context

```sh
/bin/ps -axo pid,ppid,arch,stat,etime,command | /usr/bin/grep -E 'Xcode|hao|CoreSimulator|simdiskimaged|SWBBuildService'
/bin/launchctl print "gui/$(/usr/bin/id -u)" | /usr/bin/grep -E 'intelhaoxcode|xcode27' -C 3
```

An Xcode process that remains in the Dock is not necessarily displaying a
window. Distinguish launchd/Finder GUI startup from a headless child process;
the latter previously failed in AppKit/HIServices registration.

## 5. Inspect current crash reports

Find candidate reports without copying the entire report into a public issue:

```sh
/usr/bin/find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 1 -type f \
  \( -name 'Xcode*.ips' -o -name 'Xcode*.crash' \) -print | /usr/bin/sort
```

Use Console or a local editor to inspect the newest report. Extract only the
diagnostic fields listed above and a short relevant stack. Redact account
names, Apple IDs, device/serial identifiers, project names, paths, and
environment values. Do not commit raw `.ips` reports.

## 6. Inspect logs

Hao launcher and installer logs are under:

```text
~/Library/Logs/Intel-Hao-Xcode27/
```

Inspect names/timestamps and only the relevant tail. Xcode and CoreSimulator
unified logs can be queried locally, for example:

```sh
/usr/bin/log show --last 10m --style compact \
  --predicate 'process == "Xcode" OR process == "CoreSimulatorService" OR process == "simdiskimaged"'
```

Do not use a broad live log stream in a shared transcript unless you can
control/redact its output. Logs can contain usernames, paths, project names,
device identifiers, download URLs, and tokens.

## 7. Separate Xcode acceptance actions

Record each as a separate pass/fail with timestamp:

1. Launcher opens and Xcode process is running.
2. License/first-launch prompts advance.
3. Project chooser appears.
4. Project opens and main editor is usable.
5. Settings opens and remains usable.
6. Components page opens; Info/details view opens.
7. Xcode-owned System Components UI completes, if requested.
8. A minimal project builds through the exact command and tool path.
9. Runtime downloads and registers.
10. A simulator device boots.

Do not infer steps 5–10 from the success of steps 1–4. Stop a test at the
first failure and capture its report before restarting or changing files.

## 8. Simulator-specific read-only checks

Run the host-native and Hao-mediated tool paths separately; label which one
was used. Commands that invoke `simctl` can cause service startup and are not
strictly read-only at the OS level.

```sh
DEVELOPER_DIR="$DEVELOPER" /usr/bin/xcrun simctl list runtimes
"$DEVELOPER/usr/bin/simctl" list runtimes
/usr/bin/lipo -archs /Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/CoreSimulator
/usr/bin/file /Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/bin/simctl
/usr/bin/lipo -archs /Library/Developer/PrivateFrameworks/ROCKit.framework/Versions/A/ROCKit
```

Inspect service logs around the exact click/download time. Note whether failure
happens at asset selection, download, verification, preparation, mount,
registration, service connection, or device boot. “Preparing” is a UI state,
not a diagnosis. Do not kill `simdiskimaged` or replace system frameworks as a
routine diagnostic step.

## 9. CLI acceptance

Basic discovery is not a build test. Capture exact command, stdout, stderr,
exit status, environment, tool architecture, and whether the process ran under
Hao or natively. Avoid `xcrun` command-discovery loops when the wrapper itself
is the failing component. For project builds, preserve the first failing
tool invocation (`actool`, `ibtoold`, Swift compiler, linker, or plugin) and
its immediate error; later cascading errors are often less useful.

## 10. Repository and package checks

The package scripts provide build-time checks and checksums. For a USB handoff,
verify the supplied `SHA256SUMS` before installation. Package extraction or
signature inspection alone is not a successful installation test. The complete
test sequence and the no-install decision for the current preview are in
[`USB-ALPHA-HANDOFF.md`](USB-ALPHA-HANDOFF.md).

Before opening a GitHub issue or pull request, include:

- host OS build and architecture;
- Xcode version/build and bundle path alias (`Xcode.app` vs versioned app);
- Hao commit, patch hash, embedded runtime UUID/hash, guest cache UUID;
- exact reproduction actions and separate pass/fail milestones;
- sanitized relevant logs and stack frames;
- what changed since the previous attempt.

Never include Apple account credentials, certificate/private-key material,
unredacted crash dumps, Apple proprietary binaries, SDKs, system packages,
restore images, dyld caches, or simulator runtimes.
## Support report submission

The installer's orange **Send log + system information** button generates a
local Markdown report containing installer logs and selected macOS, hardware,
firmware, graphics, PCI, USB, Thunderbolt, Wi-Fi, Xcode, SIP, and loaded-kext
data. Common private identifiers are redacted before review. Redaction is
best-effort; the report is public after submission, so review it before sending.
The app does not create or attach a ZIP.

After review, the app uses the GitHub CLI (`gh`) to create a public issue with
the report in its description. `gh` must be installed and authenticated with
`gh auth login`. Reports that exceed a safe issue-body size are split into
numbered issue comments; the workflow reassembles them and stores one complete
Markdown report per issue under `reports/incoming/`. The `Process Xcode support
reports` GitHub Action runs for report issues and report comments, commits the
stored report as `github-actions[bot]`, and refreshes
`reports/ERROR-MATRIX.md` and `reports/INFO-MATRIX.md`. It treats issue content
as untrusted text and never executes or interpolates report contents into
shell commands.

GitHub issues and committed reports in this public repository are public.
Never submit passwords, authentication tokens, private keys, or unrelated
personal data.

## Xcode 27.2 developer tool smoke tests

Run `./scripts/smoke-xcode27-tools.py` from the source checkout. It picks
the target from the installed **Xcode 27 via Hao** launcher's resources,
uses temporary files, and runs no App Store operation. Each probe writes
separate stdout and stderr logs. Use `--without-providers` for the
comparison with Hao's regular guest loader in the configured probes.

On Intel Tahoe 26.7.4 (25G424), the tested installer target and cached
release payload had byte-identical `libhao.dylib` files. The original Apple
`actool`, `ibtoold`, `altool`, and `xcodebuild` were thin ARM64 in this
27B52 source. Embedding preserved each ARM slice byte for byte and added
a Hao x86_64 entry point.

- Direct `altool --version` and `--help` worked. Using `xcrun --sdk macosx`
  also worked, but took about 88 seconds in the recorded run. Test lookup
  and startup independently of upload and authentication.
- Direct C and Swift compiler probes built and ran. The iOS and macOS
  project builds reached asset catalog processing. The macOS build failed
  with empty `actool` XML output. In the iOS build log the asset-tag probe
  ended with signal 6. Both logs showed `ibtoold` reaching a rejected
  guest-to-host indirect call.
- Build subprocesses may have a clean environment. Compare that path with
  the configured launch environment before changing the embedder or AOT
  provider selection. A passing `actool` probe must return parseable XML.
  Then rerun the project build and archive before validating a distribution
  workflow.

### ibtoold compatibility build

The rejected address was identified as JavaScriptCore's optional
`JITOperationList::populateDisassemblyLabelsInEmbedder` callback. The pinned
ARM cache exports it, while the paired Intel cache lacks that export. The
Earlier project notes described an empty fallback implementation for this
debug-label callback. A source audit after the upstream refresh found that no
such fallback exists in the current resolver. Do not treat the callback as
implemented or claim it is covered by the current runtime. The three signature
bridges below are present. A later source addition now recognizes the exact
pinned JSC callback and routes it to a no-op; smoke testing confirms that
route is reached, but a separate direct Objective-C `+initialize` call still
reaches the original ARM address.

`scripts/build-hao-release.sh` enables this compatibility code by default.
Set `HAO_ENABLE_XCODE27_IBTOOL_COMPAT=NO` only to produce a comparison build.
The generated release manifest records this as
`features.xcode27_ibtoold_compat`.
The compiled code remains gated at runtime to `ibtoold`, the pinned ARM cache
UUID, and the exact missing callback. The signature bridges are likewise
limited to three JavaScriptCore imports in `ibtoold`; this does not relax
general Swift representation checks or change behavior in Xcode's other
processes.

#### Interface Builder and full app build status (2026-12-08)

A direct `ibtool --compile` of the PyManager macOS `MainMenu.storyboard` now
passes against an isolated Xcode 27.2 copy and a locally rebuilt candidate
runtime. The first attempt exposed a JavaScriptCore
`StringImpl::createWithoutCopyingNonEmpty` assertion. Bridging just that
symbol advanced execution but crashed at `createNSString` because its
non-trivial C++ return value uses a different ABI on x86_64 and arm64e.

The compatibility fix adds exact signature-bridge entries for
`createWithoutCopyingNonEmpty`, `createNSString`, and `createCFString`, gated
by `HAO_XCODE27_IBTOOL_COMPAT` and the `ibtoold` process name. The successful
compile produced `MainMenu.nib` and `Info.plist`. This validates that direct
storyboard compilation can complete with this exact candidate. The later
full-app smoke result below validates the fixture build path as well.

The repository now includes a minimal macOS storyboard fixture, and
`scripts/smoke-xcode27-tools.py` compiles it with `ibtool --compile` and checks
for the generated storyboard directory. The isolated test can be repeated
with `scripts/smoke-xcode27-tools.py --only ibtoold-storyboard-compile`.
Pass `--storyboard /path/to/MainMenu.storyboard` to exercise a real input.
Both the bundled fixture and PyManager's macOS `MainMenu.storyboard` passed
against the rebuilt candidate runtime and emitted the expected `.nib` files
and `Info.plist`.

#### Follow-up diagnosis (2026-12-11)

After updating vendored Hao to upstream, source inspection found that the
`HAO_XCODE27_IBTOOL_COMPAT` build flag remained enabled while its three
JavaScriptCore signature-table entries had been removed. Restoring those
entries makes the candidate build compile and logs confirm that `ibtoold`
selects the `createNSString` and `createWithoutCopyingNonEmpty` bridges.
The exact cache export is
`JSC::JITOperationList::populateDisassemblyLabelsInEmbedder`. A broad earlier
fallback was rejected after it only moved one storyboard failure to SIGBUS in
native `libobjc` during `+initialize`. A later bounded probe exposed a test
configuration error: the runtime had not been built with all installer release
flags, so Library Validation ignored the guest root and the tool stopped at
`CoreThemeDefinition` before reaching this export. The current patch uses a
narrow process/image/exact-symbol no-op for this void diagnostic callback. With
the exact installer flags, the isolated minimal storyboard compile passes.
This does not prove that other JSC calls or general Interface Builder ABI
paths are safe.

A prior log, `.work/ios-build-simulator-sdk.log`, records a complete
`HaoStress` iOS Simulator SDK build ending in `BUILD SUCCEEDED`; it used the
isolated Xcode copy and earlier fixed runtime artifacts. Retesting that
archived runtime on 2026-12-11 did not reproduce the result: the storyboard
probe timed out and the repeated iOS Simulator build stalled at
`actool --print-asset-tag-combinations`. A new iOS device asset compile using
the exact release-flags candidate also failed: CoreSimulator reported
unusable device profiles and lost its `simdiskimaged` connection; afterward,
`ibtoold` crashed while CoreFoundation formatted an Objective-C argument. The
simulator service failures and the crash are observed together, but a causal
link is not established. No complete current-source build is verified; do not
publish this runtime as a replacement.

An additional 2026-12-11 reproduction temporarily placed archived runtime
`F6D33E18-49A6-395C-8321-7852D98608F6` in the isolated Xcode copy and reran
the same `HaoStress` Simulator SDK build. It again stopped at
`actool --print-asset-tag-combinations` and was interrupted at the 90-second
bound. The candidate bundle's original runtime was restored afterward; the
installed Xcode was not modified.

The user subsequently applied the reversible repair using Xcode 26.5 build
24943. Live `lipo` checks now show `x86_64 arm64e` for CoreSimulator,
CoreDevice, CoreDeviceUtilities, ROCKit and the CoreSimulatorService, and
`x86_64 arm64 arm64e` for DVTDownloads. The user removed the stale user
launchd registration with `sudo launchctl bootout
user/501/com.apple.CoreSimulator.CoreSimulatorService`. After that, the user
service re-registered as 1051.54, matching the repaired host `simctl`, but
`simctl list runtimes` still fails with an invalid CoreSimulatorService XPC
connection, missing device-type main-screen keys, and an unavailable
`simdiskimaged` connection. The system `simdiskimaged` job remains running
after the framework replacement. The Intel slices and user-service version
are verified; simulator-service startup is not yet healthy, so no post-repair
iOS build result is claimed.

Further inspection of Xcode 26.5's local System Resources payload found 124
eligible device profiles containing the legacy `mainScreenWidth/Height`,
scale and DPI fields required by the 1051.54 host framework. All 124 names
exist in the live profile directory, but none of those current files contain
the required fields, indicating that the earlier profile overlay is no
longer active. The Xcode 27 `simctl` wrapper also currently expects 1174.21
while the active host framework is 1051.54; invoking it can trigger
`xcodebuild -runFirstLaunch`, which risks replacing the local host overlay.
The pending local repair reruns profile installation and aligns the wrapper
version before another simulator test.

After the user installed the Xcode 26.5 host frameworks on 2026-12-11, the
combined profile and wrapper repair had not yet run. A read-only check still
found zero live device profiles with the five legacy screen keys, and the
Xcode 27 `simctl` wrapper still expected 1174.21. The user had booted out the
per-user CoreSimulatorService, but launchd started it again at 1051.54; the
system `simdiskimaged` job also remained active. Do not copy profiles or edit
wrappers while those consumers are running. The next local repair must first
quiesce both services, then install the 124 donor profiles and align wrappers;
verify the actual files and service versions before an SDK build retry.

The current source-built runtime is `DDF1CA04-6B81-3C8F-9992-FA91CE9BE4D5`
(x86_64), SHA-256
`3df915ac81307acf18f8d1f1191779c486d1a13ae33d43ddcf7ecb166e0e2570`. The
source build is up to date, but this runtime is not release-ready: with it in
the isolated Xcode candidate, `ibtoold --compile` timed out at 20 seconds and
a minimal macOS storyboard project build timed out at 45 seconds. The latter
log emitted CoreSimulator profile errors because the live profiles lack the
required screen keys, then stalled at `ibtool --version`. The storyboard
timeout has no demonstrated connection to those profile errors, so both
runtime/tool compatibility and the simulator host repair remain open. No
runtime archive was promoted or published from this run.

A first full-project attempt used the repository's iOS-only fixture with
`ARCHS=x86_64`, which Xcode 27 rejects for iOS. The follow-up PyManager macOS
scheme reached `CompileStoryboard` but stalled during build orchestration.
After that, a reproducible macOS project fixture was added at
`source/hao-runtime/tests/xcode-fixtures/InterfaceBuilderProbe/`. Its
`xcodebuild` run passed through `CompileStoryboard`, `LinkStoryboards`, app
linking, and validation, producing an x86_64 app executable. The same probe
passed with NullMoth providers enabled through the smoke script's default
environment. CoreSimulator XPC was unavailable during the run, but was not
needed for this generic macOS destination.

The real PyManager macOS scheme built successfully twice with the isolated
candidate runtime, first with NullMoth providers disabled and then enabled.
The provider-on run compiled and linked `MainMenu.storyboard`, produced
`MainMenu.storyboardc/MainMenu.nib`, and emitted an x86_64 app executable.

The minimal macOS fixture now also contains an `AccentColor` asset catalog.
Its Debug and Release smoke builds both completed and the smoke harness
verified the x86_64 executable, compiled storyboard NIB, and `Assets.car`.
This verifies macOS asset-catalog processing in both configurations.

An iOS 27.2 generic-device build was also attempted with `ARCHS=arm64` and
code signing disabled. The first run reached `CompileAssetCatalogVariant`
after asset-tag discovery; a repeated run remained at
`actool --print-asset-tag-combinations`. The logs also record that
CoreSimulatorService and `simdiskimaged` are unavailable on this host. Both
build attempts were stopped after several minutes without a build result. An
isolated iOS `actool` compile invocation returned exit 0 and generated
asset-symbol files, but did not produce `Assets.car`, so this is not counted
as a passing iOS asset build. Generic iOS build and simulator behavior remain
unresolved.

#### Fresh iOS tool retest with rebuilt Hao runtime (2026-12-08)

The runtime was rebuilt from the current source with
`XCODE27_IBTOOL_COMPAT=1` (x86_64 UUID
`F6D33E18-49A6-395C-8321-7852D98608F6`) and copied only into the isolated
`.work` Xcode candidate. `actool --print-asset-tag-combinations` completed
with exit 0 and valid XML using this runtime. A direct asset-symbol generation
phase also returned exit 0 and emitted valid symbol files, but that phase does
not create `Assets.car` by itself.

The full iOS `xcodebuild` attempt with this runtime was stopped before
compilation because Xcode spent several minutes launching version probes for
separate helper processes. The subsequent direct `actool` `Assets.car` phase
was interrupted before a result. Thus the fresh-runtime check removes the
asset-tag discovery failure, but a full iOS asset build and archive are still
unverified. Reuse an AOT-prewarmed candidate or a warm build service before
repeating the end-to-end build; do not infer iOS build success from the XML or
generated symbol outputs.

For a local signing check, the generated macOS fixture app was ad-hoc signed
with `codesign --sign -` and passed `codesign --verify --deep --strict`; its
executable is x86_64 and its Info.plist passes `plutil -lint`. This does not
validate Developer ID or Apple Distribution signing. No App Store upload was
performed; the tested fixture is not a release candidate and upload requires
a separately selected product and submission target.

Reproduce the full fixture build with:

```sh
./scripts/smoke-xcode27-tools.py --only xcodebuild-storyboard-app-build \
  --include-project-build --project-build-timeout 90
```

Use `--without-providers` for the provider-off comparison. Candidate
artifacts and traces remain under `.work/ibtool-candidate.*`. The installed
Xcode bundle and published release payload were not changed.

#### iOS asset compiler and AOT follow-up (2026-12-08)

The current isolated runtime candidate was used to generate five host-baseline
AOT files for `actool`, `ibtoold`, iOS `AssetCatalogFoundation`, iOS
`AssetCatalogCocoaTouchFoundation`, and `SwiftBuild`. Hao's `--aot --check`
accepted all five against that candidate. They were written only under the
repository's ignored `.work/aot-candidate-cache/` directory.

These user-owned candidate caches are deliberately not consumed by
library-validated Xcode processes: the log reports `HAO_CACHE ignored: the
program requires library validation` (or `guarded process`). Hao requires
trusted root-owned cache storage for those processes. A later local test
installed five root-owned cache files under `/private/var/db/hao`; they match
the previous candidate runtime, not the current runtime described below. Keep
them intact for rollback, but do not count them as a valid prewarm for this
runtime.

With this rebuilt runtime, the direct iOS `actool --compile` probe succeeded
and emitted a valid 18,152-byte `Assets.car`; `/usr/bin/assetutil --info`
parsed it into two records. `scripts/smoke-xcode27-tools.py` now has an
optional `--include-ios-asset-compile` probe and supports `--xcode-bundle` and
`--guest-root` for isolated candidate testing. The candidate smoke probe
passed with `--only actool-ios-asset-compile`.

An end-to-end generic iOS `xcodebuild` using the same candidate was retried
with a 120-second limit. It again stopped at
`actool --print-asset-tag-combinations`; no compile failure was emitted before
timeout. CoreSimulator XPC was unavailable in the same run. Therefore iOS
asset compilation itself is now verified, but a full iOS project build and
archive are still not verified.

#### Bounded iOS rebuild and import regression (2026-12-09)

The import resolver had stopped calling the existing shared-cache data-symbol
resolver for `_objc_debug_tag60_permutations`. Restored the narrow mapping for
that exact `/usr/lib/libobjc.A.dylib` data export and declared the resolver in
`runtime.h`. It points to the verified ARM shared-cache data; it does not
fabricate tagged-pointer values or load a second Objective-C runtime. A
candidate build with the same release flags (`MACOS_MIN=26.0`,
`ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1`, `QUARANTINE_UNCERTIFIED_SWIFT_STORAGE=1`,
`XCODE27_SETTINGS_NIL_RING=1`, `XCODE27_IBTOOL_COMPAT=1`) completed.

The direct iOS asset compile was rerun with a 40-second cap. It no longer
reported the missing `CoreThemeDefinition` guest path or the unresolved
tag-60 table, but did not finish before the cap. `dyld_stub_binder` remains an
unresolved import from `MZXMLMarshalling`; Hao eagerly resolves lazy binds,
but its use in this image has not yet been proved unreachable, so no fake
resolver was added.

The first generic iOS fixture build was retried with a 45-second hard cap,
`-skipPackageUpdates`, `-disableAutomaticPackageResolution`, and reused
DerivedData. It reached `ComputeTargetDependencyGraph`,
`CreateBuildDescription`, and external `clang -v` probes, then timed out before
compilation. CoreSimulator XPC again refused the connection and simulator
support was disabled. The attempt was stopped; no full iOS build or archive
pass is claimed. The smoke harness now defaults individual probes to 45
seconds and full fixture builds to 90 seconds, and disables package updates
and automatic package resolution for its local fixture build.

To separate the compiler from the Xcode build orchestration, invoked that
same iPhoneOS SDK `clang -v -E -dM` probe through the candidate Hao CLI. It
returned the expected Apple Clang 21 / arm64 macros within the 20-second cap.
Thus clang starts and runs; the remaining stall is in the Xcode build flow
around simulator/package/build-service orchestration, not a basic clang
startup failure.

The AOT worker previously queried only log events whose process name was
`Xcode`, which omitted JIT use by `actool`, `ibtoold`, `xcodebuild`, and
`SWBBuildService`. It now reads all Hao use events and leaves path/root
filtering to the collector. It also checks that the AOT CLI payload's
`libhao.dylib` exactly matches the Hao runtime embedded in the selected Xcode;
on a mismatch it stops before writing incompatible caches. This mismatch
guard was exercised with a copied older payload and the isolated candidate;
it returned the expected status before creating a worker lock or cache file.

#### Full iOS SDK build through Hao (2026-12-09)

The earlier iOS build failures had two distinct causes that must not be
conflated:

1. Both the launcher and `scripts/xcodebuild-hao.sh` had paths that could put
   `com.apple.dt.IDEiOSPlatformSupportCore` on the process-wide ignore list,
   which removes an iOS platform plugin needed by iOS builds. The launcher now
   removes that identifier while retaining the Vision fallback. The wrapper
   detects iOS device and Simulator SDK/platform arguments, removes the iOS
   identifier from any inherited ignore list for those invocations, and keeps
   the Vision fallback. For non-iOS CLI builds the wrapper still ignores the
   iOS plugin.
2. A build launched inside Codex's restricted command sandbox cannot create
   Xcode's nested Swift macro sandbox (`sandbox_apply: Operation not
   permitted`). Run Xcode builds in a normal host context. The restricted
   attempt reported `SwiftUIMacros.StateMacro` missing and a malformed
   `swift-plugin-server` response; those errors did not reproduce in the host
   context. The iOS `swift-plugin-server` in the isolated candidate already
   contained Hao's self-contained main image.

With `XCODE_APP_PATH` and `DEVELOPER_DIR` both explicitly set to the isolated
Xcode 27.2 candidate, the repository's full `HaoStress` SwiftUI fixture built
successfully twice through `scripts/xcodebuild-hao.sh`:

- `iphoneos`, Debug, `ARCHS=arm64`, no code signing: `BUILD SUCCEEDED`;
  generated `HaoStress.app/Assets.car` and a Mach-O arm64 app executable.
- `iphonesimulator`, Debug, `ARCHS=arm64`, no code signing: `BUILD SUCCEEDED`;
  generated `HaoStress.app/Assets.car` and an arm64 simulator app executable.

Both builds compiled `@State` through `SwiftUIMacros`, the eight Swift worker
files, an Objective-C++ source, generated asset symbols, and the asset catalog,
then linked and validated the app. No simulator runtime was launched. This is
an SDK compilation result, not evidence that a simulator runtime can install
or boot. These builds used the Hao cache matching macOS 26.7.4 build 25G424
and the x86_64h host cache UUID `196F330150DA380B8364BE52D4538D1B`.

The launcher and wrapper changes were also checked with an isolated fake Xcode
bundle: a simulated launcher start removed the iOS plugin from an inherited
ignore list, the iOS wrapper removed it while retaining other entries, and a
macOS wrapper invocation continued to ignore it. `launcher.c` passes the
configured x86_64 `clang -fsyntax-only` check, the wrapper passes `bash -n`,
and `git diff --check` is clean.

Reproduce on the same host by setting the variables to the selected Xcode app,
Hao CLI, and guest-cache root, then running:

```sh
export XCODE_APP_PATH="/path/to/Xcode.app"
export DEVELOPER_DIR="$XCODE_APP_PATH/Contents/Developer"
export HAO_BIN="/path/to/hao"
export HAO_GUEST_ROOT="/path/to/matching/guest-cache"

./scripts/xcodebuild-hao.sh \
  -project ./source/hao-runtime/tests/xcode-fixtures/Demo/HaoStress.xcodeproj \
  -scheme HaoStress -sdk iphoneos -configuration Debug -jobs 8 \
  -derivedDataPath "$PWD/.work/ios-device-derived" \
  SWIFT_COMPILATION_MODE=incremental SWIFT_ENABLE_EXPLICIT_MODULES=NO \
  ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build

# Repeat with -sdk iphonesimulator and a separate DerivedData path.
```

Do not omit `XCODE_APP_PATH` when testing a candidate bundle: otherwise the
wrapper selects its default Xcode path. The installed Xcode bundle was not
modified by these tests. The iOS Debug fixture passes; Release/archive signing,
PyManager's actual iOS scheme, simulator runtime installation, and simulator
boot are not yet verified.

### Real-project retest with the verified GitHub runtime (2026-12-09)

The current compatible GitHub prerelease was checked through its published
asset digest before testing:

- Asset: `Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5-beta1.tar.gz`
- Archive SHA-256: `3c365de27ba62a1b953103fdba9479bce46f5679220eb1b20cf3cecd3f1e45ac`
- Embedded `libhao.dylib` SHA-256: `20aa759da805832133647b05449f2221713d6243cd93666eba12d0cd12dc3022`
- Manifest target: Intel x86_64, macOS 26.7.4 build 25G424, Xcode 27.2 build
  25400.63.5, with `xcode27_ibtoold_compat=true`.

The runtime was copied only into the existing ignored `.work/ibtool-candidate`
Xcode test bundle; `/Applications/Xcode-27.2.0.app` and system frameworks
were not modified. The exact runtime was exercised through the test bundle's
embedded `@loader_path` dependency. Supplying only `DYLD_INSERT_LIBRARIES`
does not replace this dependency and is not a valid runtime-update test.

Bounded results:

- A real unsigned generic-iOS ChemSplash build via `scripts/xcodebuild-hao.sh`
  reached `actool --print-asset-tag-combinations` and timed out at 90 seconds.
- Direct `actool` version, ChemSplash and PyManager asset-tag queries, a real
  ChemSplash LaunchScreen storyboard compile through `ibtool`, and a direct
  ChemSplash iOS `Assets.car` compile each timed out at 15–45 seconds.
- The logs contain CoreSimulatorService connection failures, an unavailable
  `simdiskimaged`, and report-only Hao Swift representation audits. No
  successful real-project iOS build or Assets.car result is claimed.
- On this Intel host the system
  `/Library/Developer/PrivateFrameworks/CoreSimulator.framework/.../com.apple.CoreSimulator.CoreSimulatorService`
  executable is arm64e-only, and launchd reports the CoreSimulator and
  simdiskimaged services as unavailable. This is a strong host-side lead for
  the hang, but the evidence does not prove it is the only cause.

Source comparison also found that the latest vendored upstream refresh left
`hao_dsc_data_symbol` in `dsc.c` but removed its declaration and its narrow
`_objc_debug_tag60_permutations` import-resolution call site. The published
Beta 1 binary still contains that resolver. The Xcode/Tahoe source now restores
the exact `/usr/lib/libobjc.A.dylib` shared-cache lookup so a future rebuilt
runtime retains the behavior. A local candidate runtime compiled with the
release build flags; its `libhao.dylib` SHA-256 is
`b249e39009a31f590c844e96e7a04dab45c6cf6519d806d35407ca6cb8210213`.
That source fix does not clear the CoreSimulator-related tool timeouts.

The smoke harness now accepts `--asset-catalog` for real project catalogs and
runs probes serially to avoid sharing the `ibtoold` daemon concurrently. For
example, use `--asset-catalog /path/to/Assets.xcassets --include-ios-asset-compile`
with an isolated Xcode bundle whose embedded Hao runtime is the candidate
being tested.

### Current-source runtime package candidate (2026-12-09)

A local replacement-runtime candidate was built from the vendored Hao source
after restoring the ARM-only `_objc_debug_tag60_permutations` shared-cache
resolver and fixing exact-file dyld-cache selection in `hao-embed`. The release
builder also no longer passes `--x86-cache` to `hao-embed --scan`, which is a
separate listing mode. The local archive is:

- `dist/Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5-beta1-fixed-local.tar.gz`
- Archive SHA-256: `bdaa1c99a9acd7e941639ba2cc5fb0c53c35a61ae1423b0a38bacf6025d27eeb`
- `libhao.dylib` SHA-256: `8be4f55de322175323863d2080d6946e09ad470f78d4ca51ee26d54b47f37678`
- Target profile: macOS 26.7.4 / 25G424, Xcode 27.2 / 25400.63.5,
  x86_64h cache UUID `196F330150DA380B8364BE52D4538D1B`.

Its 16 skeleton pairs cover the exact 16 paths reported by this Xcode's
pre-embed coverage pass. `scripts/embed-xcode.sh` completed against an isolated
Xcode copy using the staged payload, embedding Xcode, 15 universal developer
tool executables, and confirming the Swift plug-in server was already
self-contained. A test-only local manifest and the normal
`fetch-prebuilt-hao.sh` extraction/manifest validation path also passed. The
incremental source patch was applied to clean tracked-source copies and
reproduced the vendored files byte-for-byte.

This verifies the local installer embedding and runtime-payload replacement
mechanics, not the iOS build outcome. With the new runtime in the isolated
candidate, `xcodebuild -version` passed, but real-project `actool --version`,
ChemSplash asset-tag discovery, and the ChemSplash LaunchScreen storyboard
compile each timed out at 20 seconds. CoreSimulatorService/simdiskimaged
remained unavailable. No real-project iOS build pass is established, so this
archive remains `staged`, is not yet a publishable GitHub runtime asset, and
has not replaced the published Beta 1 asset.

#### Follow-up bounded probes (2026-12-09)

The candidate was retested with the serial smoke harness and the same isolated
Xcode bundle:

- `actool --version --output-format xml1` timed out at 20 seconds with normal
  Hao providers enabled and also with `HAO_NULLMOTH_ENABLE_PROVIDERS=0`.
- `actool --print-asset-tag-combinations` against the small fixture catalog
  also timed out at 20 seconds. Without Hao injection, `actool` exited with
  status `-6` because dyld could not load Xcode's ARM-only
  `CoreThemeDefinition.framework` on Intel.
- The stderr captured during the bounded Hao probes contains some report-only
  WebKit selector and VFX Swift-metadata diagnostics, but no success output;
  these warnings alone do not identify the blocking call.
- A separate direct `clang -v -E -dM` probe using the same Hao runtime and
  Xcode 27.2 SDK returned exit 0 in about 2.3 seconds. The minimal macOS
  `xcodebuild` fixture nevertheless timed out at 35 seconds after its
  `ExecuteExternalTool ... clang` discovery stage. Its logs report that
  CoreSimulatorService connections were refused and simulator discovery was
  disabled. The system `CoreSimulator` and `simctl` binaries inspected on this
  host are arm64e-only.
- With the staged archive copied into a temporary local cache,
  `install-runtime-update.sh` completed successfully in
  `INTEL_HAO_RUNTIME_PREPARE_ONLY=YES` mode. It wrote a selected manifest with
  the pinned host, Xcode, x86_64h cache and arm64e guest-cache identities and
  53 inventoried payload files. This did not call GitHub, perform a live
  prerelease selection, install the runtime or alter Xcode.
- As a regression comparison, the earlier `iosbuild-alpha17` runtime
  (`libhao.dylib` SHA-256 `20aa759da805832133647b05449f2221713d6243cd93666eba12d0cd12dc3022`)
  was temporarily swapped into the same isolated Xcode candidate, then
  restored. Its fixture asset-tag query also timed out at 20 seconds, with no
  stderr output. This comparison does not reproduce the earlier successful
  run's complete environment or AOT state, so it cannot establish that the
  old runtime is broken or exonerate the new source.

The combined evidence verifies that the installer can parse and prepare this
runtime-only archive locally, but does not yet verify a GitHub asset swap on a
second Mac or a successful Xcode build with the candidate. Keep the candidate
staged and do not describe the iOS build failure as fixed. The direct compiler
probe passing while `xcodebuild` and `actool` hang means the next useful
diagnostic should trace the xcodebuild-to-tool/service handoff, including the
CoreSimulator XPC dependency, rather than changing the translator based only
on report-only Swift audit messages.

### Latest runtime regression and build checks (2026-12-11)

`dscselhoist` exposed a real selector slot-pool regression: `pool_alloc` mapped
the pool at `at(best)` but called `mprotect` on the unslid `pool[k].page`.
That address was not mapped, so pool allocation returned failure and selector
ADRP/LDR webs remained unpatched. The source now calls
`mprotect(at(pool[k].page), ...)`. `tests/host/dscselhoist.sh` passes all
1,377 checks with the rebuilt runtime UUID
`6759A798-541A-32C6-BE88-0CC3AF408E4A`.

Bounded reruns against an isolated copy with that runtime distinguish the
remaining failures:

- Simple Objective-C `SmokeMac` and `SmokeIOS` SDK builds complete with
  `BUILD SUCCEEDED`; this covers compiler/linker SDK paths without assets or
  SwiftUI macros. A direct native Swift value-walk check also passes.
- The real ChemSplash iOS asset compile still exits `-6`. `ibtoold` logs a
  refusal for indirect target `0x1a2c22954` because it is not executable host
  memory. The same run reports CoreSimulatorService XPC invalid and inability
  to use `simdiskimaged`. Restarting `simdiskimaged` alone did not restore the
  service connection; host CoreSimulator is version 1051.54 while Xcode 27.2
  requires 1174.21.
- A direct SwiftUI `@State` compile still fails when the nested
  `swift-plugin-server` cannot open its own executable (`Operation not
  permitted`), resulting in a malformed `SwiftUIMacros.StateMacro` response.
  This CLI smoke does not provide the HaoExec executable descriptor required
  by sandboxed macro launches, so it does not establish the result under the
  installed launcher's privileged execution path.

Logs for the current asset compile are in
`/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-545grhtl/`;
the SDK build logs are in `/private/tmp/hao-basic-builds-20261211/`. Do not
publish this candidate as full-build compatible until the indirect callback,
CoreSimulator service, and Swift macro process handoff are verified in the
actual launcher environment.

### Follow-up on the current source-built runtime (2026-12-12)

The current source-built runtime now completes an unsigned generic `iphoneos`
Debug build of the `HaoStress` SwiftUI fixture. Asset catalog processing,
SwiftUI `@State` macro expansion, the Swift worker sources, Objective-C++,
linking, and app validation all completed. This confirms the iOS device-SDK
build route for this fixture; it does not boot a Simulator or prove a
production app build.

The earlier real macOS SwiftPM failure in `GeoDataConverter` entered
Foundation's `NSDictionary.Iterator.next()`, whose result is
`Optional<(key: Any, value: Any)>` returned indirectly. `swiftcall.c` now
admits only this exact exported method in the system Foundation image, maps
its x8/rax indirect result, reads the native result size from Swift metadata,
and walks the buffer native-to-guest in place. Other indirect-result forms
remain refused. The new
[`foundation-dictiter` regression fixture](../source/hao-runtime/tests/guest/foundation-dictiter.sh)
builds matching ARM64e and x86_64 programs and compares their output; it
passes on the current Intel/Tahoe host, and `HAO_BRIDGE_CHECK` confirms the
exact Foundation call-map row was selected.

A bounded GeoDataConverter `xcodebuild -list` using that runtime did not
produce the previous immediate crash, but it remained active until a 45-second
timeout. Its log reports host CoreSimulator 1051.54 older than Xcode 27.2's
required 1174.21, plus a disconnected `simdiskimaged`/CoreSimulatorService.
This is not a successful full macOS build. The prior stack does not prove that
this was the only failure in the project build path.

The source-built runtime also remains blocked from release by the
cache-derived ABI table identity mismatch documented in
[`STATUS.md`](STATUS.md#latest-bounded-build-diagnosis-2026-12-12). In
particular, changing the `x86_64h` cache selection to plain `x86_64` does not
regenerate the 16 compiled-in ABI tables. Current GitHub preparation should
therefore include the source and accurate evidence, while keeping the runtime
archive and installer release unchanged until both the table gate and macOS
Swift ABI regression pass.

### CoreSimulator service does not start after restoring Xcode 27 host frameworks (2026-12-12)

After the original Xcode 27 system host frameworks were restored from
`/Library/Developer/PrivateFrameworks/.Intel-Hao-Xcode27-originals-20261211164032`,
the framework version on disk was 1174.21. The service executable
`CoreSimulator.framework/Resources/bin/simdiskimaged` is `arm64e`-only on this
Intel host. `launchctl kickstart -k system/com.apple.CoreSimulator.simdiskimaged`
created an `xpcproxy`, but launchd reported `spawn scheduled` and exit 78
(`EX_CONFIG`). Xcode's subsequent iOS device-SDK build and a macOS fixture build
both stopped during CoreSimulator discovery with connection-refused errors;
neither reached a target compile. These logs do not establish that the
application compiler or `actool` itself failed in these attempts.

The NullMoth translation experiment only creates a user-cache executable and
has not registered a launchd-compatible service or reproduced its security
identity/entitlements. It therefore is not a fix for this service path. The
previously used local Xcode 26.5 Intel-capable framework substitution remains
an experimental diagnostic route that depends on a local Apple package and
does not qualify as a self-contained Xcode 27 release fix. Do not copy or
replace system frameworks without a dated backup and an explicit maintenance
window. The current Intel-only host needs a supported service launch strategy
before end-to-end iOS/macOS project builds can be claimed.

### Follow-up: bounded iOS build with assets excluded (2026-12-12)

The isolated iOS `HaoStress` Debug project was rebuilt without an asset catalog
to get past `actool`. With the test CLI and Xcode using the same `libhao.dylib`,
Xcode completed build preparation, emitted the preview dylib, entered
`SwiftGeneratePch`, `SwiftCompile`, and `SwiftEmitModule`, but did not complete
within a 65-second limit. Reusing the same DerivedData stopped again at the
Swift compile stage after 75 seconds. Both logs still report the CoreSimulator
service connection refused and `simdiskimaged` launchd job unavailable.

The first direct compiler probe was invalid: its test `hao` CLI loaded a
runtime whose SHA-256 differed from the one embedded in the isolated Xcode.
Repeating with `DYLD_LIBRARY_PATH` pointing at Xcode's runtime let the CLI's
`--version` command run, but direct `swiftc` and `clang` invocations still
aborted in that test context. The matched-runtime Xcode build wrapper now
fails fast when the paired CLI runtime does not have the same digest as the
embedded Xcode runtime. This prevents a mismatched developer probe; it does not
fix the current build stall.

The fixture excludes assets and is not a real-app pass. The build made more
progress than the earlier `actool`-blocked run, but no Swift compilation or
linking completion was observed. The installed GUI launch path, which uses
HaoExec's executable descriptor for sandboxed child launches, was not exercised
by this CLI probe. Keep the distinction between that unsupported test context
and actual installed-launcher acceptance.

### Hao and NullMoth service probes (2026-12-12)

The cached NullMoth outputs for `simctl` and `CoreSimulatorService` are
universal `x86_64` + `arm64e`; their source hashes match the restored 1174.21
framework executables. The translated `simctl --version` succeeds and reports
`CoreSimulator-1174.21`. Its real `list runtimes` request crashes with SIGSEGV
while unwinding an Objective-C exception from `SimServiceContext`:
`objc_exception_throw` → `__cxa_throw` → `_Unwind_RaiseException`. Treat this
as a NullMoth translated-client failure, not a simulator-service pass.

The original ARM-only `simctl list runtimes` run through the current Hao CLI
does not crash. It exits cleanly with connection-refused because the
launchd-managed service is unavailable. A manual Hao launch of the ARM-only
`simdiskimaged` was blocked by the current process sandbox (`Operation not
permitted`) and then reported DiskArbitration unavailable; it was stopped
without changing system files. A temporary user-domain launchd registration
for the translated service was rejected by launchd with `Bootstrap failed: 5`
and immediately removed. These results confirm that translating the service
binary alone is insufficient: a valid launchd registration and service
security context are still required.

An attempted iOS build with the previous successful isolated-Xcode/DerivedData
route also now initializes the CoreSimulator client and stops before target
compilation. A direct Hao `actool --version` probe began loading its large
framework closure, produced no version output within the bounded observation,
and was stopped. No new build success is claimed. Continue with the supported
Hao launcher context and service registration problem; do not install the
user-cache NullMoth binaries as system services.

### Matching installed Hao payload control (2026-12-12)

The installed Xcode 27.2 bundle and selected local Hao CLI were checked
against the same `libhao.dylib` SHA-256 (`d8f888e5…647f6`). The
`scripts/xcodebuild-hao.sh -version` control succeeded and reported Xcode
27.2 (27B52), so this result is not from the earlier mismatched CLI/runtime
pair. `hao --interp swiftc --version`, Clang preprocessing, and a plain Swift
function compile also completed. A simple Foundation compile and a correctly
named SwiftUI `@State` compile did not finish within their bounded limits.

With that matching pair, an iOS fixture without assets or a bridging header
reached `SwiftCompile App.swift` for a SwiftUI `@State` app but exceeded its
55-second limit. The plain `@main` fixture without SwiftUI or assets was first
interrupted during preparation when Xcode had to choose among automatic
destinations. Re-running it with `-destination generic/platform=iOS` passed
build preparation and entered `SwiftCompile`, but still did not finish within
55 seconds. Thus explicit generic device destinations avoid the unnecessary
automatic simulator destination selection, but do not fix the compiler-stage
failure.

The optional `scripts/xcodebuild-hao.sh` wrapper now appends a generic device
destination for `iphoneos` `build`/`archive` commands when the caller supplied
no destination; it uses a generic simulator destination for the simulator SDK.
An invocation through this default path confirmed Xcode received
`-destination generic/platform=iOS`, but another 55-second run stopped after
linking `__preview.dylib`, before source compilation. This wrapper behavior is
only a destination-selection safeguard, not a build fix.

A direct standalone compiler smoke test with the matching Hao CLI/runtime,
iPhoneOS 27.2 SDK, an explicit `arm64-apple-ios27.0` target, and a workspace
module cache successfully emitted an iOS object file for a small Swift source.
The equivalent small source importing SwiftUI and using `@State` did not
complete during a 40-second bounded run and was stopped. A subsequent matched
generic-device `HaoStress` build initialized Xcode and ran asset-tool version
and asset-tag queries, but did not reach target `SwiftCompile` within its
bounded observation; its logs also contain unresolved Swift ABI audit reports
for `Optional<Task>` and `Optional<Data>`. This separates basic Swift codegen
from the still-unresolved SwiftUI/Xcode build path; it does not establish that
ordinary project builds succeed.

The system launchd state now identifies a concrete host-side blocker:
`system/com.apple.CoreSimulator.simdiskimaged` is `spawn failed` / `spawn
scheduled`, with last exit `78: EX_CONFIG`. Its executable under
`/Library/Developer/PrivateFrameworks/CoreSimulator.framework` is
`arm64e`-only, so this Intel host cannot launch it. Both current generic iOS
and macOS Xcode fixture attempts failed to get past Xcode's simulator
destination discovery during their bounded runs. The same service failure was
observed with the isolated historical Xcode copy, so swapping only Hao runtime
versions does not repair this host service state.

### Runtime unit-suite portability on Intel (2026-12-12)

The Hao `unit` target previously attempted to execute its arm64 Swift fixtures
on this x86_64 Mac, failing with `Bad CPU type in executable`; it also relied
on a `timeout` binary absent from a stock macOS toolchain. The Makefile now
builds both fixture architectures but runs only the host-supported set by
default (`TEST_EXEC_ARCHS` can override the selection). Its timeout commands
use the new Python standard-library helper `tools/timeout.py`, so this test
target does not require Homebrew/coreutils. Swift fixture macro flags are
available through `SWIFT_FRONTEND_FLAGS` and remain empty by default.

On this Intel host, `make -C source/hao-runtime B=build/macos-26.0
MACOS_MIN=26.0 SWIFT_FRONTEND_FLAGS='-Xfrontend -disable-sandbox' -j4 unit`
completed with exit 0. Both arm64 and x86_64 fixture binaries were built; only
x86_64 fixtures were run. This validates Hao's unit suite on the host, not
full Xcode iOS/macOS project builds, which remain blocked by the separately
observed CoreSimulator service startup failure.

The integrated `source/hao-runtime` tree was then built with the installer
release flags (`B=build/xcode27-tahoe`, macOS minimum 26.0,
`ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1`,
`QUARANTINE_UNCERTIFIED_SWIFT_STORAGE=1`,
`XCODE27_SETTINGS_NIL_RING=1`, `XCODE27_IBTOOL_COMPAT=1`). `make all`
completed on the Intel host. The resulting `hao`, `libhao.dylib`, and
`hao-stub` are x86_64; `hao` and `libhao.dylib` pass strict ad-hoc signature
verification, and the CLI's `--defs-formats` command starts natively. The
stub is intentionally unsigned until the per-program embedder signs it.
This verifies the runtime compilation/link stage only: the source's
`generated.lock` still targets different cache UUIDs than this host's current
x86_64h dyld cache, and the release gate remains closed.

The standalone SwiftUI compiler probe fails at the external macro-server
launch with `sandbox-exec: Operation not permitted` and a malformed
`SwiftUIMacros.StateMacro` response. This CLI probe lacks HaoExec's executable
descriptor path; treat it as a sandboxed-probe limitation, not proof that the
installed GUI launcher fails the same way. The build wrapper now prints a
read-only preflight warning when it detects an arm64e-only simulator service
and launchd's failed-spawn state. It does not change or launch system services.

A follow-up direct `swiftc` probe without macros successfully compiled an
iOS SwiftUI `View` importing SwiftUI to an arm64 object file. Adding Xcode's
`libSwiftInProcPluginServer.dylib` did not bypass the external plugin launch:
the `@State` macro still tried `swift-plugin-server`, which was blocked by the
same sandbox restriction. `swift-plugin-server` itself contains an x86_64
slice, while both iPhoneOS and macOS `libSwiftUIMacros.dylib` are arm64-only.
Therefore the CLI result isolates the missing child-process translation or
HaoExec launch path needed for SwiftUI macros; a SwiftUI source compile without
macros works. No macro provider is accepted or installed by this experiment.

### NullMoth SwiftUI macro dylib provider experiment (2026-12-12)

`prepare-nullmoth-provider.sh` was run against Xcode 27.2's iPhoneOS
`libSwiftUIMacros.dylib`, with its cache redirected into the repository's
`.work` tree. NullMoth translated the library in about 17 seconds, reported
1,802 total functions, 412 `swiftcc` wrappers and no async wrappers, and the
export-trie smoke resolved all 380 callable source exports. It produced a
hash-bound provider under `.work/nullmoth-swiftui-provider-cache`; Apple files
and the active runtime were not changed.

This output is not eligible for Hao's current provider loader: `runtime.c`
deliberately rejects a provider when either translated Swift calling
convention count is nonzero. That guard remains necessary because the provider
ABI has not been validated for arbitrary Swift functions, and prior translated
Swift initializers crashed in `ictool`. Do not bypass the guard or copy this
provider to the runtime cache. This demonstrates that NullMoth can translate
the macro image, but not that SwiftUI macros can safely run through that
translation.

A contained experiment copied Hao's source into `.work/hao-swiftcc-probe`,
changed only that disposable copy to allow the two exact SwiftUI macro source
hashes above when explicitly selected by environment variable, and built a
separate x86_64 Hao CLI/runtime. A direct iOS `swiftc` macro compile through
this experimental runtime did not emit an object within 45 seconds and
produced no compiler diagnostics. The temporary source-hash exception was not
applied to the production runtime. This failed probe is additional evidence
that simply admitting the translated `swiftcc` providers does not make the
SwiftUI compile usable; the existing production ABI gate must remain in place.

The macOS-platform `libSwiftUIMacros.dylib` has a distinct source hash and was
also translated into `.work/nullmoth-swiftui-provider-cache` in about 36
seconds. It reported the same 412 Swift-convention wrappers and passed the
same 380-export smoke. Hao's current runtime rejects both iOS and macOS
providers because their translated Swift ABI is not enabled; neither output
was installed into the runtime cache.

A separate direct compiler smoke test with the matching Hao CLI/runtime,
MacOSX 27.2 SDK, an explicit `x86_64-apple-macosx27.0` target, and a workspace
module cache emitted an x86_64 Mach-O object successfully. This confirms basic
macOS Swift code generation, not a full app build or SwiftUI macro support.

Passing `-Xfrontend -disable-sandbox` to the matched Hao/iOS 27.2 `swiftc`
invocation allowed the SwiftUI `@State` macro smoke to complete and emit an
arm64 object; without that flag the compiler's `sandbox-exec` launch failed.
The first bounded macOS 27.2 attempt did not complete within 40 seconds, but a
subsequent run with a warm module cache emitted an x86_64 object successfully.
`scripts/xcodebuild-hao.sh` now exposes this as the explicit
`INTEL_HAO_DISABLE_SWIFT_PLUGIN_SANDBOX=YES` opt-in for `build`/`archive`,
passing `OTHER_SWIFT_FLAGS=$(inherited) -Xfrontend -disable-sandbox`. A mock
launcher verified the wrapper adds the flag and generic iOS destination
correctly. This option removes the compiler plugin subprocess sandbox and is
only appropriate for trusted projects/plugins; it is not enabled by default.

An additional macOS fixture retry with `IDEDeviceInteraction` and
`IDESimulatorFoundation` in `DVT_PLUG_INS_TO_IGNORE` still initialized
CoreSimulator and stalled before the build phases. Ignoring those bundles does
not bypass the broken system service.

A native x86_64 `xcodebuild` control and a native x86_64 `swiftc -version`
control both aborted. Their crash reports show the same allocator path:
`malloc_zone_error` / `tiny_malloc_from_free_list` reached from C++ aligned
`operator new`, with `hao_native_call` and `native_bundle_open2` / guest image
initialization immediately below it. The reports identify the loaded
Xcode-embedded `libhao.dylib` UUID as `7dfec16b-a9bb-3b3c-9c69-10531206c1bb`.
This is concrete evidence of allocator state corruption during Hao's translated
image-loading/call path; it is not an ordinary Swift source diagnostic. Both
the SwiftUI and plain source build logs also contain report-only unresolved
Swift representation audits for `Foundation.Data` and `Optional<Foundation.Data>`,
as well as CoreSimulator connection errors. Those reports are leads, not proof
that either issue causes the allocator abort.

These bounded controls do not constitute passing iOS or macOS project builds.
Do not mask the unresolved ABI reports or extend timeouts to call a build
successful. The next runtime investigation should reproduce the allocator
abort with bridge tracing around the native aligned-allocation call and image
initializers, and determine whether the corruption occurs before or during
that boundary. Release remains blocked by the cache-bound ABI-table gate and
the lack of repeatable full project-build evidence.

### Cache gate portability and current host result (2026-12-12)

The `catalog-gate` Makefile target previously called `python3.14` literally,
which is not installed on this host. It now uses the configurable `PYTHON`
variable (default `python3`). Re-running the target against the local cache
reads the cache and reports the current facts: UUID
`196F330150DA380B8364BE52D4538D1B`, 2,868 prespecialized metadata entries,
no Optional witness mismatches, and all 16 cache-derived generated inputs
bound to older cache UUIDs. The 534 value types whose witnesses are outside
libswiftCore use the documented general path; that count is not a gate
failure. No table was edited or re-stamped. Table regeneration and a new
release build remain required.

### JavaScriptCore runtime-generated code in actool (2026-12-12)

Some `actool`/`ibtoold` paths load WebKit and JavaScriptCore. Hao can translate
Mach-O images but does not recognize anonymous ARM JIT code as a loaded image;
one observed `ibtoold` failure refused a call target outside host executable
memory. WebKit documents `JavaScriptCoreUseJIT=0` to disable JavaScriptCore's
JIT. In a bounded test against the isolated Xcode 27.2 bundle, this setting
made both `actool --version --output-format xml1` and
`actool --print-asset-tag-combinations` complete against a real app catalog.
The actual iOS asset compile still timed out and CoreSimulatorService still
disconnected, so those probe passes do not establish a successful asset or
project build. The launch agent passes `INTEL_HAO_JSC_USE_JIT=0` as a policy
input; Hao applies `JavaScriptCoreUseJIT` only at startup of translated
`actool` and `ibtoold` processes. Xcode and unrelated child tools retain their
normal JIT behavior. Set `INTEL_HAO_JSC_USE_JIT=1` before regenerating the
launch agent for an A/B comparison.

### Scoped JSC policy runtime build and rerun (2026-12-12)

The blanket `JavaScriptCoreUseJIT=0` setting was removed from the launcher and
`xcodebuild` wrapper. Hao now sets it from `INTEL_HAO_JSC_USE_JIT` only when
the translated executable name is `actool` or `ibtoold`, before guest images
are initialized. The default is `0`; setting `INTEL_HAO_JSC_USE_JIT=1`
restores JSC JIT for those two tools. A verbose isolated run confirmed that
both `actool` and its `ibtoold` worker received the scoped policy.

The Hao runtime rebuilt successfully in the separate directory
`source/hao-runtime/build/xcode27-jsc-targeted`; the dylib passes strict
signature verification. Re-running `actool --version` and the real
BigTIFFViewer iOS asset-tag query against the isolated Xcode bundle timed out
at 40 seconds. A separate 15-second verbose `actool --version` probe also
timed out after logging that both processes had JSC JIT disabled. Thus this
runtime change is compiled and its policy is observed, but it did not clear
the current tool stall. Logs are under
`/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-ifuonlro/`
and `.../xcode27-tools-2iusjzk2/`.

At the time of this rerun, launchd reported `simdiskimaged` running from the
installed x86_64-capable host framework, while the registered
`SimLaunchHost-x86` job was still version 1174.21 and the on-disk framework
was 1051.54. The host service version mismatch remains an independent
diagnostic lead. No system files, running Xcode installation, or release
payload were changed. The 16 stale cache-bound ABI inputs also continue to
block a releasable runtime build.

### Longer cold-load retry and macOS build boundary (2026-12-12)

A follow-up on the same isolated Xcode candidate allowed 120 seconds for
`actool --print-asset-tag-combinations`; it passed. A generic iOS device-SDK
asset compile also passed within 120 seconds and produced `Assets.car`. These
results correct the earlier 40-second timeout reports: on this candidate,
standalone actool work can finish after a long cold Hao load. They do not prove
that the load time is acceptable for an interactive workflow or that a full
project build succeeds.

The bounded minimal macOS `MinimalIBProbe` build was retried with a 180-second
limit. The smoke harness was adjusted to pass the same non-iOS plugin ignore
list as `scripts/xcodebuild-hao.sh`; this did not move the build into compile
or link phases. Logs still report host CoreSimulator 1051.54 vs Xcode 27.2's
1174.21 requirement, CoreSimulator XPC disconnection, and unresolved newer
Swift imports from `DVTCoreDeviceCore`. No simulator was booted. The diagnostic
candidate and system frameworks were left unchanged. This points to Xcode
build-service/host-framework initialization as a remaining blocker even for a
generic macOS build; it is not evidence that the simulator runtime itself must
be installed.

Log directories from this retry were under
`/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-wemkl6ut/`
(macOS fixture) and `.../xcode27-tools-daeydqt0/` (iOS asset compile).

### Xcode 27 framework preload check (2026-12-12)

An isolated experiment extracted the Xcode 27.2 `XcodeSystemResources.pkg`
and exposed its `CoreDevice`, `CoreDeviceUtilities`, `CoreSimulator`, and
`ROCKit` images under a temporary Hao guest root. The temporary runtime
attempted an opt-in preload, but its test log did not contain the expected
preload marker, so the run does not prove that the overlay images were selected.
It did continue to report eight unresolved `CoreDevice` Swift imports from
`DVTCoreDeviceCore`, including `DetailedOperation.metrics` and
`InstalledAppsRequestParams` accessors/initializers. Static export inspection
found the needed `InstalledAppsRequestParams` names represented by linker hide
directives in the package's `CoreDeviceUtilities`, rather than as exports from
the `CoreDevice` install name listed in `DVTCoreDeviceCore`'s load commands.
That makes a simple preload an insufficient fix; a runtime trace is still
needed to determine whether the candidate loader used the overlay at all.

The same bounded generic macOS `MinimalIBProbe` build continued to initialize
the host CoreSimulator service, reported host version 1051.54 versus Xcode's
1174.21 requirement, and could not reach a verified compile/link result before
the probe was stopped. No `BUILD SUCCEEDED` result was produced. The
unverified preload experiment was removed from the runtime source; it is not enabled
by the launcher or installer. The package extraction and guest overlay were
temporary diagnostics only. No installed Xcode, system framework, or
launchd service was modified.

A separate 90-second unsigned `HaoStress` generic `iphoneos` build was run
with the current isolated source-built runtime and no simulator destination.
It also timed out before app compile phases. The log shows
`IDESimulatorFoundation` initializing and CoreSimulator XPC failing because
`CoreSimulatorService`/`simdiskimaged` is unavailable; no Simulator was booted.
The log is `/private/tmp/intel-hao-ios-recheck-20261212/build.log`. This
confirms that merely selecting the device SDK does not avoid Xcode's simulator
availability initialization on this host. It is not a successful iOS app
build. A future fix must bypass or satisfy that Xcode build-initialization
dependency; changing the simulator runtime itself is not the build target.

The recorded `iosbuild-alpha17` runtime archive was then extracted and tested
through its paired Hao CLI (`hao --interp`) against the same candidate and
generic device destination. It reproduced the eight unresolved CoreDevice
imports, CoreSimulator 1051.54 versus 1174.21, and XPC loss, and timed out
before app compile. Its runtime SHA-256 matches the historical archive
(`20aa759d…12dc3022`). Thus the earlier fixture pass is not reproducible with
the current host service/framework state; this is not explained by using only
the newer local runtime. The log is
`/private/tmp/intel-hao-ios-alpha17-runtime-retest-20261212/build.log`.

Follow-up isolated probes narrowed this further: with the current source-built
runtime in the candidate bundle, both `actool --version` and
`actool --print-asset-tag-combinations` exceeded 25 seconds. Running
`actool --version` through the paired Hao CLI with verbose logging also reached
its 60-second timeout while loading and binding guest dyld-cache frameworks;
Hao reported that the executable's library-validation policy prevents reading
the user AOT cache. No standalone actool result or `Assets.car` was produced.
The probe log is `/private/tmp/hao-actool-version-alpha17-20261212.log`.
This means the immediate obstacle is not only Xcode's build orchestration:
the translated asset tool itself has an initialization/cache-path performance
problem on this host. The evidence does not justify disabling library
validation or weakening signing; the next runtime experiment should measure
which guest-cache image load/bind stage dominates and test the cache mechanism
in a validation-compatible location.

A short A/B of the same standalone `actool --version` through the paired Hao
CLI with `INTEL_HAO_JSC_USE_JIT=1` also reached its 20-second timeout without
an output or crash. Enabling JavaScriptCore JIT therefore did not provide a
quick startup workaround in this probe; the safer default remains disabled.
The bounded log is `/private/tmp/hao-actool-jit-ab-20261212.log`.

One specific AOT integration defect is now fixed in `scripts/launch-xcode.sh`:
the resumable cache worker searches Hao's `com.hao/use` unified-log records,
but the generated Xcode LaunchAgent did not set `HAO_AOT_USE=1`. Thus the
worker could start successfully and still have no image/JIT-use records to
prewarm. The launcher now enables this reporting-only switch by default;
`INTEL_HAO_AOT_USE=0` opts out. This does not bypass library validation or
improve the cold first launch. For signed Xcode tools, user-owned AOT caches
are intentionally ignored, so the existing worker still needs its trusted
system-cache authorization before the next build can benefit. No end-to-end
build pass is claimed from this wiring change.
### Asset-tool JSC policy follow-up (2026-12-13)

The scoped JavaScriptCore policy now recognizes `ibtool` as well as
`ibtoold` and `actool`: Xcode enters through the `ibtool` executable, even
though Hao's refusal diagnostics later label the process `ibtoold`. The
policy sets both `JavaScriptCoreUseJIT=0` and `JSC_useJIT=0` before loading
the translated tool graph. WebKit documents the latter `JSC_<option>` form
for overriding JavaScriptCore runtime options.

The current source builds successfully into a local diagnostic payload and
fresh Xcode 27.2 linker skeletons. A direct `ibtoold --version` probe passed
and logged both JSC settings. However, the actual `ibtool --compile` and
`actool --print-asset-tag-combinations` probes still failed with the same
refusal at `0x1a2c22954` (`ibtoold`, target not executable host memory).
The call therefore remains unresolved; setting the options is not evidence
that this Xcode JSC path honors them. The host simulator disk-image service
was also unavailable during these probes. No full iOS or macOS app build
passed with this candidate, and this diagnostic payload is not releaseable
because its generated ABI tables remain bound to other cache UUIDs.

The `_objc_debug_tag60_permutations` fallback was also moved ahead of all
weak/refused dependency early exits, since those branches can otherwise skip
an exact guest-cache data export. The current bounded `actool --version`
probe still reports this import unresolved, so that resolver change is not
validated as a fix and must not be used to claim asset-tool compatibility.

### Direct Interface Builder compile and stale XPC runtime (2026-12-13)

A later isolated probe used the newly built diagnostic runtime directly with
Xcode 27.2's `ibtoold --compile` and the repository's `InterfaceBuilderProbe.storyboard`.
It exited successfully and produced the controller and view `.nib` files plus
`Info.plist`. The trace also confirmed that the guest-cache lookup found
`_objc_debug_tag60_permutations`; the targeted JavaScriptCore JIT policy was
active. This is a real storyboard compilation pass with that candidate
runtime, but it does not establish a successful `actool` asset-catalog run or
a complete iOS/macOS project build.

The paired `actool --print-asset-tag-combinations` test exposed a test/setup
split: the top-level command used the newly staged Hao CLI, while its XPC
`ibtoold` child loaded the older runtime already embedded in
`/Applications/Xcode-27.2.0.app/Contents/MacOS/HaoRuntime`. The unresolved
imports and refusal from that run therefore describe the old embedded runtime,
not the candidate tested by the direct compile. The Xcode installation was
left unchanged during this diagnostic.

The current installed `actool` x86_64 slice also carries
`com.apple.security.cs.disable-library-validation`, confirming that this
bundle contains an older embedding result. The current image-set embedder asks
`hao-embed` to retain library validation; its output has `allow-jit` and no
DisableLV. The image-set verification now rejects a generated tool stub if
DisableLV remains or `allow-jit` is missing. This makes the installer fail
before deployment instead of shipping that known-bad signature state.

A local re-embed of copied `actool` and `ibtoold` files succeeded and produced
stubs without DisableLV. Launching those copies from a user-writable workspace
still failed Hao's `CS_REQUIRE_LV` startup transition with `EINVAL`; this
location does not reproduce the protected `/Applications` installation path,
so it neither proves nor disproves the corrected installer result. The
production-path test remains outstanding and no system Xcode was changed.

Installer resume now compares both `libhao.dylib` and
`libhao_identity.dylib` against the selected runtime payload. A mismatch
triggers pristine-Xcode restoration from the cached Apple XIP before embedding;
the privileged phase independently refuses a stale or incomplete runtime and
verifies both files immediately after embedding. This prevents a mixed or
outdated embedded runtime from being treated as current merely because an
Xcode marker exists. The install path has not yet been rerun on another Mac.

The candidate remains diagnostic-only: its compiled ABI tables do not match
the maintainer host's selected native dyld cache UUID. Do not publish this
payload or claim full build support until matching tables are generated and
validated and the complete project builds pass.

### Intel ibtoold startup sample and Swift call regression check (2026-12-14)

The non-root `scripts/diagnose-ibtoold-sample.py` run produced a 5-second
sample of Xcode 27.2 `ibtoold` on macOS 26.7.4 / 25G424. The sample captured
only the startup window; the diagnostic intentionally terminates the child,
so `ibtool exit: -15` is expected and is not a crash result. Its main thread
was recursively binding guest-image dependencies through
`hao_resume_image_binding` / `dep_handle` / `load_guest_canonical`. The sample
showed repeated dyld closest-symbol work; it did not show an XPC wait as the
main-thread blocker. An immutable image-identity interval index and direct
dyld image header/path queries were added to reduce linear identity scans and
`dladdr` closest-symbol work. Loader tests pass, but the measured storyboard
compile still timed out at both 30 and 60 seconds with the candidate runtime.
Thus the performance change has not fixed ibtoold startup yet.

The smoke harness itself had an interruption flaw: it wrapped sequential
probes in a one-worker `ThreadPoolExecutor`, so Ctrl-C could wait indefinitely
for executor shutdown and leave the currently launched tool running. It now
runs the probes directly in sequence, terminates the owned process group on
timeout or Ctrl-C, escalates to SIGKILL only if SIGTERM does not stop it, and
returns status 130 cleanly after an intentional interrupt. `py_compile`
passes. A fresh bounded rerun passed the direct C object, Swift/Foundation,
macOS SwiftUI, and iOS 27 SwiftUI library compiler/linker probes. The minimal
generic macOS `xcodebuild` project still timed out before producing build
output. Its short log includes Hao's WebKit selector-patching warnings,
`DVTFilePathFSEvents: Failed to start fs event stream`, and
`DARWIN_USER_CACHE_DIR` `confstr(3)` returning `EIO`; it contains no
`BUILD SUCCEEDED` marker and no target compile/link. Native `getconf` on this
host reproduces the same `DARWIN_USER_CACHE_DIR` error, so this diagnostic is
not enough to attribute that particular error to Hao.

The same probe found that `swiftcallres.sh` could not run on the Intel
maintainer host: it attempted to execute its ARM64 fixture as the native
baseline and compared against the resulting empty output. The test now builds
and uses an x86_64 native oracle. On this host, both `vtable` and `resilient`
fixtures pass JIT, interpreter and AOT output comparisons; argument/result
permutation, fail-closed refusal and audit assertions pass as well. This is a
runtime regression-test correction, not proof that the full Xcode SwiftUI or
asset build works. `ibtoold` remains unresolved, and the cache-bound ABI-table
mismatch documented above remains a release blocker.

#### Bounded tool and app-build follow-up (2026-12-14)

Using the local diagnostic runtime and staged Xcode 27.2 bundle, `xcodebuild
-version` passed. `altool --version` timed out at 20 seconds. `actool --version`,
asset-tag discovery, a minimal generic iOS `Assets.car` compile, and the
minimal macOS storyboard app build did not finish within their respective
45/60-second limits. `ibtoold --compile` had already timed out at 60 seconds.
The actool and ibtoold logs contain bounded image-patching warnings but no
new fatal symbol error. The macOS build log additionally records unresolved
Xcode 27 `CoreDevice` imports in `DVTCoreDeviceCore`, an invalid
CoreSimulatorService connection, and the host CoreSimulator 1051.54.0 being
older than Xcode 27's expected 1174.21.0. These are concrete build-startup
blockers; they do not justify importing Xcode 26 binaries into the shipped
runtime. The installer/runtime source was not installed or published during
these probes. Full macOS and iOS app builds remain unverified.

To separate compiler support from the blocked Xcode build service, the smoke
harness now has `--include-direct-compiler-smokes`. On the same staged Xcode
and candidate runtime, its x86_64 C object build, Foundation Swift executable
build, minimal macOS SwiftUI executable build, and an arm64 iOS 27 SwiftUI
library build all passed. This proves direct Xcode 27 compiler and linker
operation for these small fixtures through Hao;
it does not prove app packaging, `ibtoold`/`actool`, `xcodebuild`, or runtime
GUI execution. Reproduce with:

```sh
python3 scripts/smoke-xcode27-tools.py \
  --xcode-bundle .work/hao-lv-staging/Xcode.app \
  --hao-runtime source/hao-runtime/build/macos-26.0/libhao.dylib \
  --guest-root "$HOME/Library/Application Support/Intel-Hao-Xcode27/guest-cache/25G83__Mac14,8" \
  --without-providers --include-direct-compiler-smokes \
  --only direct-clang-object-build \
  --only direct-swift-foundation-build \
  --only direct-swiftui-build \
  --only direct-ios-swiftui-library-build
```

Xcode 27's bundled `XcodeSystemResources.pkg` was also inspected read-only.
It contains `CoreDevice` 651.32, `CoreSimulator` 1174.21, and `ROCKit` 48;
each binary is arm64e-only. A separate framework-selection probe confirmed
that `HAO_GUEST_FRAMEWORK_ROOT` can select these guest files. The subsequent
full build replay still reported unresolved CoreDevice 651.32 exports from
`DVTCoreDeviceCore`, and the service refused to launch from the user-owned
temporary path because the XPC bundle must be root-owned and registered in
the system bootstrap. This validates framework selection only, not the XPC
service or app build; nothing was copied to `/Library/Developer` and no
system frameworks were replaced.

### Historical macOS build replay (2026-12-14)

Replayed the previously successful `MinimalIBProbe` build against the isolated
Xcode 27.2 candidate without the process sandbox. With the old generic macOS
destination command, Xcode printed the selected project and build settings,
then produced no target-build phase within five minutes; the bounded process
group was stopped. Stderr reports that host CoreSimulator 1051.54.0 is older
than Xcode's required 1174.21.0 and disables simulator support. This run did
not reach `CompileC`, `ibtool`, or linking.

A direct-target probe without a scheme exited with SIGABRT and reported an
unresolved `_objc_debug_tag60_permutations` import from
`SymbolicationDT.framework`. Repeating with the matching `HAO_GUEST_ROOT`
removed that import diagnostic, confirming that the guest-cache path is
required in this direct launch context. The first retry then exited 64 because
`xcodebuild` requires a scheme when `-derivedDataPath` is supplied with a
direct target.

The exact historical scheme build was then retried with `HAO_GUEST_ROOT` and
the existing read-only mixed CoreDevice/ROCKit guest-framework overlay. It
still timed out after 120 seconds before target phases. Hao reported missing
CoreDevice 651.32 Swift exports from `DVTCoreDeviceCore`; Xcode also rejected
the host CoreSimulator 1051.54.0 as older than required 1174.21.0. The earlier
successful log has the same project, SDK and embedded runtime hash, but the
present replay did not pass. This leaves the success as historical evidence,
not a reproducible current build pass.

No Xcode bundle, system framework, or launchd service was changed. The host
framework version mismatch and exact guest-cache import resolution must be
resolved or explained before claiming the previous build route is restored.

### Swift binding lock-order and tool startup follow-up (2026-12-14)

The sampled `xcodebuild` hang showed two queues blocking through Hao's Swift
call-map path. The sampled main path entered `hao_swiftcall_bind` while loading
an Xcode plug-in; another queue re-entered `bundle_open`/`bundle_sym` during
Swift symbol resolution. `swiftcall.c` previously held its global table mutex
while calling `dlopen`/`dlsym`, which can re-enter Hao's loader and invert the
loader/table lock order. Swift row resolution now runs outside that mutex,
candidate row pointers are snapshotted while locked, each row has an atomic
single-resolver guard, and fork-child recovery clears unpublished resolver
claims. The diagnostic runtime rebuilt successfully with the Xcode-specific
compile flags.

The private framework overlay was retested with its correct root
(`/private/tmp/hao-mixed-framework-overlay`). Hao selected the Xcode 27
CoreDevice 651.32 and CoreDeviceUtilities overlay images before dependency
resolution; the former unresolved CoreDevice import diagnostics disappeared.
That confirms overlay precedence and symbol selection, not that those host
services are runnable or compatible with the host's older CoreSimulator.

After the lock-order change, the minimal macOS project replay advanced through
plug-in/framework loading and external tool discovery, but did not reach a
compile phase within 90 seconds. A direct `ibtool --version` also stayed in
first-use initialization for 45 seconds and was stopped. Its log shows many
ARM system frameworks being lazily mapped; the previous repeated wait on the
Swift table mutex was not reproduced in the available sample. The focused
`guest/foundation-dictiter` regression later passed with the rebuilt runtime:
native x86_64 and arm64e-under-Hao output matched byte-for-byte for the
indirect optional tuple returned by `NSDictionary.Iterator.next()`. This
validates that targeted ABI conversion path, not full SwiftUI behavior. An
end-to-end storyboard app build is still incomplete.

The same logs continue to report Xcode 27's CoreSimulator 1174.21 expectation
against host 1051.54, an unloaded `simdiskimaged` launchd job, and stale
format-version-8 AOT entries where the rebuilt runtime expects version 10.
Separately, all cache-derived ABI tables remain pinned to 26B131 while the
current host is 25G424. The runtime package remains release-ineligible until
the required table/cache inputs are regenerated and validated. No installed
Xcode, system framework, launchd job, GitHub asset, or release was changed.

Follow-up probes narrowed the active Xcode-build path:

- A copied generic macOS Objective-C app with no storyboard completed through
  `CompileC`, link, app validation, and `BUILD SUCCEEDED` using the rebuilt
  diagnostic runtime. CoreSimulator warnings remained but did not stop this
  build.
- The matching storyboard project passed `ibtool --version` and entered
  `CompileStoryboard`. `ibtoold` loaded the Xcode 27 CoreDevice overlay without
  the earlier unresolved CoreDevice import message, then continued lazy
  arm64e system-framework translation through VFX. A 180-second run generated
  both expected `.nib` files and `Info.plist`, reached `LinkStoryboards`, and
  was stopped while the separate `ibtoold` process continued framework work.
  The incremental replay rebuilt `ibtoold` and loaded Xcode's `libclang.dylib`
  (166,075 function-pointer slots), but did not finish in its 120-second bound.
  No new unresolved CoreDevice import was logged. Storyboard compilation shows
  forward progress, but the complete app build is still unverified.
- After copying the exact latest diagnostic runtime into the isolated
  candidate, another 120-second incremental run compiled the Objective-C source
  and passed `ibtool --version`, but expired before scheduling
  `CompileStoryboard`.

The no-storyboard and storyboard logs are `/private/tmp/hao-minimal-noib-build.log`
and `/private/tmp/hao-minimal-storyboard-lockfix-180.log`; retry logs are
`/private/tmp/hao-minimal-storyboard-link-retry.log` and
`/private/tmp/hao-minimal-storyboard-incremental-retry.log`; the latest-runtime
replay is `/private/tmp/hao-minimal-storyboard-final-diagnostic-runtime.log`.
Both projects were temporary `.work` copies; no installed or published
runtime was changed.

### Isolated Xcode 27.2 storyboard operations (2026-12-14)

To rule out a stale/mixed staged toolchain, a disposable APFS clone of
`/Applications/Xcode-27.2.0.app` was used. The clone's Swift compiler is the
matching 6.4.2 toolchain required by the Xcode 27.2 SDK; an earlier `.work`
candidate was rejected because it mixed Swift 6.3.3 with that SDK. Only the
clone's `Contents/MacOS/HaoRuntime/libhao.dylib` was replaced with the current
`source/hao-runtime/build/overlay26/libhao.dylib` diagnostic runtime.

Results on that clone:

- `ibtool --version --output-format xml1` exited 0 and reported Xcode 27.2.
- Direct `ibtool --compile` for `InterfaceBuilderProbe.storyboard` exited 0
  and produced `partial.plist`, `Info.plist`, and the two expected `.nib`
  files.
- Direct `ibtool --link` exited 0 and emitted a
  `InterfaceBuilderProbe.storyboardc` containing `Info.plist` and both `.nib`
  files.
- The corresponding full minimal `xcodebuild` eventually completed with
  `** BUILD SUCCEEDED **`. The resulting `.app` has its executable and linked
  `InterfaceBuilderProbe.storyboardc` containing `Info.plist` and both `.nib`
  files. Startup was slow while the `ibtoold` child lazily mapped arm64e
  frameworks, but CoreSimulator warnings did not prevent this generic macOS
  storyboard build. This is a valid focused build pass, not an iOS, SwiftUI,
  asset-catalog, or production-project pass.

The full-build log also reports CoreSimulator 1051.54.0 where Xcode expects
1174.21.0, no discoverable simulator runtimes, and an unloaded
`simdiskimaged` launchd job. Despite those warnings, the generic macOS
storyboard build completed, so they are not blockers for this tested target.
The long first-use `ibtoold` initialization remains a performance issue; this
test does not establish its root cause or prove simulator functionality. Logs:
`/private/tmp/hao-xcode27-storyboard-final-retry.log`,
`/private/tmp/hao-direct-storyboard-compile.log`, and
`/private/tmp/hao-direct-storyboard-link.log`. The Xcode clone lives under the
ignored `.work/xcode27-ibtoold-isolated/` path. The installed Xcode and
published runtime were not changed.

With the same isolated Xcode 27.2 bundle, `overlay26` diagnostic runtime, and
25G83 arm64e guest cache, the direct compiler probes then passed:

- A minimal macOS SwiftUI `App` compiled and linked to an x86_64 executable
  (`direct-swiftui-build: OK`).
- A minimal SwiftUI `View` compiled against `iPhoneOS.sdk` 27.0 as an arm64
  iOS library (`direct-ios-swiftui-library-build: OK`).

Both probes completed without stderr. They establish that these small source
fixtures compile for the two SDK targets; they do not establish full project
build, asset processing, app packaging, simulator, signing, or runtime launch
success. Outputs are under
`/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-nqpkjzd6/`.

### Swift call-map regression suite (2026-12-14)

The focused `tests/guest/swiftcallres.sh` suite passed with a separate
`TEST_SWITCHES=1` build at `source/hao-runtime/build/overlay26-ts`. The run
used the installed Xcode 27.2 Swift 6.4.2 toolchain, the 25G83 arm64e guest
cache, and the isolated CoreDevice overlay. Both vtable and resilient
library-evolution cases matched the native x86_64 oracle in JIT, interpreter,
and AOT modes. The register permutation returned `perm 27 -5`; REFUSE behavior
and exactly one audit record also passed. Log:
`/private/tmp/hao-swiftcallres-20261214-testswitches.log`.

An initial run used the release-like runtime without test switches, so the
fixture was correctly ignored and that result was not counted. A later test
attempt with a stale staged toolchain was also invalid: its compiler was Swift
6.3.3 while the Xcode 27.2 SDK required Swift 6.4.2. The final passing run used
Xcode 27.2's matching compiler. This verifies the Swift call-map regression
path only; it does not establish full storyboard, SwiftUI, asset-catalog, iOS,
or production-project build success. No installed Xcode or published runtime
was changed.

### Chem Splash real iOS build / actool symbol-generation follow-up (2026-12-14)

`ChemSplash-iOS.xcodeproj`, scheme `ChemSplash-iOS`, was run against the
generic `iphoneos` destination with `CODE_SIGNING_ALLOWED=NO`, using the
isolated Xcode 27.2 clone and `overlay26` runtime. The first 180-second run
reached the real asset catalog phase but was stopped at the bound before
`SwiftCompile`. A second 180-second attempt set
`ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO`; it stalled in Xcode's
external-tool setup before reaching the asset or Swift compile phases. These
are timeouts, not compiler errors or successful app builds. The host still
reports CoreSimulator 1051.54 versus Xcode's 1174.21 expectation and an
unavailable `simdiskimaged` service.

Focused `actool` runs against the project's `Assets.xcassets` show:

- The real asset-tag query passed.
- A direct iPhoneOS catalog compile with `--app-icon AppIcon` produced
  `Assets.car` and the iPhone/iPad icon images.
- The Xcode-style combined compile plus `--generate-swift-asset-symbols`,
  `--generate-objc-asset-symbols`, and `--generate-asset-symbol-index` exited
  0 and emitted symbol files, but omitted `Assets.car`, the partial Info.plist,
  and dependency output.
- The same command with the symbol-generation flags removed produced
  `Assets.car`, the partial Info.plist, and dependency output. The app source
  does not reference generated asset symbols.

Apple documents `ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO` as the
supported build setting for disabling generated symbols. This is a possible
project-level workaround, not a confirmed full-build fix: the Xcode build with
that override timed out earlier during external-tool discovery. The likely
fault boundary is the translated actool path when catalog compilation and
asset-symbol generation are requested together; this evidence does not yet
identify a particular Hao ABI routine or prove the CoreSimulator failure is
the cause. Logs:
`/private/tmp/hao-real-ios-chemsplash-build.log`,
`/private/tmp/hao-real-ios-chemsplash-build-retry.log`,
`/private/tmp/hao-real-ios-chemsplash-nosymbols.log`,
`/private/tmp/hao-chemsplash-exact-actool.log`,
`/private/tmp/hao-chemsplash-exact-actool-symbols.log`, and
`/private/tmp/hao-chemsplash-actool-no-symbols.log`. No source project or
installed/published Xcode runtime was altered.

### SwiftUI fixture and Xcode-launched actool follow-up (2026-12-14)

A further bounded `ChemSplash-iOS` generic-device build combined
`ASSETCATALOG_COMPILER_GENERATE_ASSET_SYMBOLS=NO` with
`INTEL_HAO_DISABLE_SWIFT_PLUGIN_SANDBOX=YES`. It still stalled at the
build-system-launched `actool --print-asset-tag-combinations` step. A standalone
actool query against the same catalog passed. This difference implicates the
Xcode external-tool launch/setup path, but does not prove a specific runtime
bug or that CoreSimulator is the cause. The fallback did not make the real
project build pass.

Separately, the no-assets `HaoStress` iOS SwiftUI fixture completed a full
`xcodebuild` for generic `iphoneos`, arm64, unsigned when built with the
explicit plugin-sandbox opt-in. It expanded `@State`, compiled async/task
sources and Objective-C++, and linked the app. Without that opt-in,
`swift-plugin-server` returned a malformed response for
`SwiftUIMacros.StateMacro`. Disabling the plugin sandbox should only be used
for trusted projects and trusted plugins. This does not validate asset
catalogs, Simulator launch, signing, or production projects. Logs:
`/private/tmp/hao-demo-hstress-ios-noassets.log`,
`/private/tmp/hao-demo-hstress-ios-noassets-nosandbox.log`, and
`/private/tmp/hao-real-ios-chemsplash-fallbacks.log`.

### Chem Splash macOS bounded build follow-up (2026-12-14)

The real macOS project was built through the isolated Xcode clone with signing
turned off. With assets enabled, Xcode's `actool` successfully produced the
thinned `Assets.car` and icon, then started Swift compilation; it did not link
before the 150-second bound. SWBBuildService reported an uncertified
`Swift.Optional<Swift.UnsafeCurrentTask>` representation. The `host fault` in
that log followed timeout termination and must not be presented as a proven
spontaneous crash. A disposable project copy with its asset-catalog resource
reference removed reached Swift explicit-module generation; a run with
`SWIFT_ENABLE_EXPLICIT_MODULES=NO` reached `SwiftCompile`, but did not complete
within 120 seconds. These are bounded incomplete builds, not compiler errors
or successful macOS app builds. Logs are listed in `docs/STATUS.md` above.

The macOS build test initially selected arm64 because the isolated translated
Xcode defaults to the guest architecture. Passing `-arch x86_64` together with
a generic destination is rejected by Xcode; removing the destination and
forcing x86_64 correctly reached the Intel SwiftCompile phase. An `-Onone`
retry also reached SwiftCompile, but both 90-second probes stopped before the
first Swift source finished. This is not a successful macOS build. Logs:
`/private/tmp/hao-real-macos-chemsplash-noassets-x86_64-20261214.log` and
`/private/tmp/hao-real-macos-chemsplash-noassets-x86_64-onone-20261214.log`.

### Re-running the known HaoStress success (2026-12-14)

Using the already populated `.work/hao-stress-ios-derived-noassets` DerivedData
path, the asset-free generic iOS `HaoStress` build returned `BUILD SUCCEEDED`
again. It reused the full app built earlier on 2026-12-14; the product
executable is an arm64 iOS Mach-O. This is a cache-backed incremental result,
not a fresh compile. Separate cold builds with new DerivedData paths reached
SwiftCompile but exceeded 120 seconds. Repeating the asset-catalog fixture
with the staged Beta 1 runtime still stopped at the Xcode-launched actool
asset-tag query, matching the current-runtime result. Logs:
`/private/tmp/hao-stress-iphoneos-incremental-known-success-20261214.log`,
`/private/tmp/hao-stress-iphoneos-old-success-repro-20261214.log`, and
`/private/tmp/hao-stress-iphoneos-beta1-ab-20261214.log`.

### ChemSplash source-only build checks (2026-12-14)

The real ChemSplash macOS source was built from a disposable copy for x86_64
with signing off and the asset-catalog reference removed. Two bounded runs
left reusable compiler intermediates; a retry then returned `BUILD SUCCEEDED`
and produced a Mach-O x86_64 executable. This is a warm/incremental source
compile-and-link result, not a clean full-resource build. The separate
asset-enabled attempt completed asset compilation/thinning and reached Swift
compilation before its 150-second bound. Logs:
`/private/tmp/hao-real-macos-chemsplash-noassets-x86-jobs8-20261214.log` and
`/private/tmp/hao-real-macos-chemsplash-noassets-x86-jobs8-retry-20261214.log`.

The real ChemSplash iOS source likewise returned `BUILD SUCCEEDED` for
generic `iphoneos`/arm64 from a disposable project copy after removing the
asset catalog and LaunchScreen storyboard, with signing disabled and warm
SDK/module intermediates. Its executable is Mach-O arm64. Retaining the
storyboard exceeded the bounded `CompileStoryboard` phase, while retaining
the asset catalog stalls at Xcode-launched `actool
--print-asset-tag-combinations`. This does not verify the resources, a cold
build, simulator launch, or signing. Log:
`/private/tmp/hao-chemsplash-iphoneos-noassets-nostoryboard-warm-modules-20261214.log`.

### 2026-12-15: full ChemSplash iOS build eventually passes

Re-ran the original ChemSplash iOS project through Xcode 27.2 with the
matching `macos-26.0` Hao CLI/runtime and an existing DerivedData directory:

```sh
XCODE_APP_PATH="$PWD/.work/ibtool-candidate.qlBjeI/Xcode.app" \
HAO_BIN="$PWD/source/hao-runtime/build/macos-26.0/hao" \
HAO_GUEST_ROOT="$HOME/Library/Application Support/Intel-Hao-Xcode27/guest-cache/25G83__Mac14,8" \
scripts/xcodebuild-hao.sh \
  -project ".work/Chem Splash/iOS/ChemSplash-iOS.xcodeproj" \
  -scheme ChemSplash-iOS -sdk iphoneos -configuration Debug -jobs 4 \
  -derivedDataPath ".work/chemsplash-ios-warm-build-derived" \
  CODE_SIGNING_ALLOWED=NO build
```

Result: `BUILD SUCCEEDED`. The real asset catalog, generated asset symbols,
Swift sources, link, and app validation all completed; the resulting app
contains `Assets.car` and an arm64 executable. The build was unsigned, targeted
generic iOS device, and reused DerivedData; it did not test Simulator, signing,
archive/export, or upload.

The first `actool --print-asset-tag-combinations` query took about 90 seconds,
and `actool --version` took tens of seconds, but both completed. A separate
bounded invocation of the same tag query against the real catalog also ended
`OK` near its 90-second limit. CoreSimulator 1051.54 and CoreDevice 518.31 were
older than Xcode 27.2's expected 1174.21 and 651.32; simulator XPC discovery
failed, yet did not block this generic-device build. Treat these as slow
initialization and host-service compatibility warnings, not as evidence that
the asset compiler failed. Matching runtime hash:
`a8dd71f53986b7df0188e28db078e20dc0223f63e6013cc30aa4a3364347dd7f`.

### 2026-12-15: full ChemSplash macOS build and SwiftUI macro fallback

The original ChemSplash macOS project first reached `SwiftEmitModule` and
failed at `SwiftUIMacros.StateMacro` because Apple's `swift-plugin-server`
returned a malformed response while sandboxed. Re-running the same build with
`INTEL_HAO_DISABLE_SWIFT_PLUGIN_SANDBOX=YES` let the trusted local Apple
compiler plugin run and completed `BUILD SUCCEEDED`. The command also used
`ARCHS=x86_64`, signing off, and the same Xcode 27.2 / Hao runtime pairing as
the iOS build above. The final app has the original `Assets.car` and a Mach-O
x86_64 executable. This does not test signing, app launch, or distribution.

Keep the sandbox override explicit and limited to trusted source and trusted
compiler plugins; do not make it the global launcher default. CoreSimulator
and CoreDevice service/version warnings remained during this build but did not
block generic macOS compilation.
# Runtime test gate on Intel

The upstream full gate is intended for Apple silicon with Rosetta: its ARM64
oracle executables must run natively to provide an independent reference. On
an x86_64 host, keep test artifacts isolated and use a Tahoe deployment target:

```sh
cd source/hao-runtime
make B=build/verify-macos26.0 MACOS_MIN=26.0 \
  SWIFT_FRONTEND_FLAGS='-Xfrontend -disable-sandbox' unit
```

The Swift frontend override is for a trusted local test checkout only. It
works around Apple's malformed `swift-plugin-server` response under the
default plugin sandbox. Do not turn it on globally for arbitrary source.

On Intel, an Oracle failure saying `Bad CPU type in executable` means the
native ARM64 reference program could not run; it is not a translator mismatch.
The full randomized oracle and `indexed-mulhigh-test` therefore need an
Apple-silicon/Rosetta test host for their intended comparison.

The Intel `forktest` previously reproduced intermittent child SIGKILLs while
the parent translated concurrently. Hao now pauses and drains its W^X write
aliases in the `pthread_atfork` prepare callback, then resumes them in the
parent. This callback takes no Hao runtime mutex, preserving the existing
fork lock-order constraint. On 2026-12-15, the normal runtime passed 100/100
forks in each of translation-only JIT, executing JIT, and combined worker
modes; the test-switches runtime passed 20/20 in JIT and combined modes. The
test still prints per-child signal/exit and stage diagnostics on failures.
These results resolve the reproduced failure on this host but are not a full
runtime release gate or a claim that every Intel host/workload is covered.

### 2026-12-25: release-flags runtime and CoreSimulator separation

A local x86_64 Hao rebuild with the Xcode 27 release flags resolves the prior
`_objc_debug_tag60_permutations` import and lets `xcodebuild -find simctl`
return the Xcode 27.2 tool path. CoreSimulatorService then still fails its XPC
connection. The host services are CoreSimulator 1051.54 and CoreDevice 518.31;
Xcode 27.2 expects 1174.21 and 651.32. This is a separate host-service
compatibility/startup blocker. Do not interpret tool discovery as simulator
runtime discovery or a successful simulator install.

The native host cache is x86_64h UUID
`196F330150DA380B8364BE52D4538D1B`; the current runtime's 16 cache-derived
ABI tables reference other UUIDs. The strict ABI gate therefore fails. No
matching table generator was located in the local/upstream checkout, so no
compatible table data was produced. The locally built beta4 diagnostic archive
reuses 305 skeleton pairs but remains `release_eligible=false` and
`compatible_with_host_cache=false`. It must not be published or consumed by
the installer updater. Runtime unit tests and compilation passed, but project
builds, simulator install/launch, and release eligibility remain unverified
for this newly built candidate.

### Unified asset and Interface Builder probe

An isolated Xcode 27.2 clone with the rebuilt Xcode compatibility runtime
and optional Dynarmic adapter passed `actool-ios-asset-compile` and
`ibtoold-storyboard-compile` (75 seconds per probe). The expected Assets.car
and storyboard output were present. The logs show the adapter was loaded.
They do not prove Dynarmic executed instructions in those two probes.

A separate serial ARM64 fixture with backend tracing returned the expected
exit code 42 and logged reference-validated execution by the Dynarmic
adapter. The full ChemSplash generic iOS build reached asset compilation and
SwiftCompile before its 180-second deadline. It did not complete within
that bound. CoreSimulator XPC reported connection refused during the build.

Logs: `.work/tools-unified-probe/smoke.log`,
`.work/tools-unified-probe/backend-serial-smoke.log` and
`.work/tools-unified-probe/chemsplash-ios.log`. No installed Xcode or system
framework was replaced. These results do not establish simulator support.

### CoreSimulator XPC boundary

Run `python3 scripts/diagnose-coresimulator.py --xcode /path/to/Xcode.app`
for a read-only host/client inventory. Add `--probe` to query the host
simctl directly. The probe may start services and is bounded to 30 seconds.

For translated Xcode processes, set `INTEL_HAO_TRACE_CORESIMULATOR=1`
when running `scripts/xcodebuild-hao.sh`. Hao logs named CoreSimulator
send, asynchronous reply and synchronous reply calls at the native
boundary, up to 128 per process. It does not record message bodies or
modify responses. Anonymous connections and calls not crossing this
boundary are not covered.

On this host the direct simctl query returned connection refused.
The Xcode destination probe observed requests to
`com.apple.CoreSimulator.CoreSimulatorService` and
`com.apple.CoreSimulator.simdiskimaged`, followed by invalid connections.
The host framework reports 1051.54 and the Xcode wrapper expects 1174.21.
A successful xcodebuild exit for destination listing does not establish
simulator availability.

A client-side framework overlay can translate client code. It does not
replace launchd's independently started services or their XPC protocol.
A service shim would need an implementation of the actual request and
reply semantics, lifecycle, authorization and device-image operations.
No synthetic success replies are installed by this diagnostic.

### CoreSimulator client overlay experiment

The host simctl query outside the agent sandbox returned iOS 26.5 (23F77)
as available. Sandbox runs had launchd lookup error 159 and cannot establish
host service availability. Xcode's host destination query still reported
1051.54 versus its expected 1174.21.

An isolated client overlay from the existing 1174.21 backup loaded the newer
CoreSimulator framework and its nested frameworks. Xcode logged that it
attempted to remove the existing service registration because its version
was 1051.54. The query timed out and CoreDevice imports also remained
unresolved. Avoid running mixed CoreSimulator clients concurrently. The
overlay can affect the shared service registration even when its files live
in a project directory. It is not enabled by the installer.

Logs: .work/coresimulator-host-summary.json,
.work/coresimulator-host-xcode-trace.log and
.work/coresimulator-overlay-xcode-trace.log.

CoreSimulator framework overlays now require
`INTEL_HAO_EXPERIMENTAL_SIM_OVERLAY=1` in addition to
`HAO_GUEST_FRAMEWORK_ROOT`. The default overlay path preserves the host
CoreSimulator registration. Nested CoreSimulator frameworks are covered
by the same path check.
