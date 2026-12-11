# Diagnostic runbook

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

Collect the ARM-only and universal executable lists before the first embed.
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
