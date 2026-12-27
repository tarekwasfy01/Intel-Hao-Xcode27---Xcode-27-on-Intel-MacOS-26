# Local Xcode 26 asset fallback

`scripts/xcodebuild-hao.sh` can use the x86_64 asset tools from a separate
local Xcode 26 installation. The selected Xcode 27 SDK and compiler remain
unchanged. The rebuilt Hao runtime also routes intercepted, verified Xcode
asset tool launches to the local Xcode 26 tools. The launcher discovers the
installation at startup. Existing installations need the rebuilt runtime
embedded before the GUI route is available.

The default `INTEL_HAO_ASSET_BACKEND=auto` discovers an unembedded Xcode 26
under /Applications, including /Applications/Xcode.app. When found, the CLI
wrapper uses its actool for asset discovery and compilation. Interface Builder
version probes use the local native Xcode 26 ibtool; storyboard compilation
defaults to the Xcode 27 translated ibtool so it retains the Xcode 27 platform
context. Hao also handles intercepted launches of actool,
ibtool and ibtoold from Xcode's Developer/usr/bin directory. It also routes
Xcode 27 clang-stat-cache to the matching Xcode 26 toolchain executable. Set
`INTEL_HAO_XCODE26_APP` to an alternate app path. The current runtime reads
HAO_NATIVE_XCODE_DEVELOPER_DIR and accepts the older variable during migration.
Set `INTEL_HAO_ASSET_BACKEND=hao` to keep the Hao route or `xcode26` to
require a local installation. `INTEL_HAO_NATIVE_ASSET_COMPILE=NO` disables
native asset compilation while retaining native tag discovery.

Native Xcode 26 asset tools need their matching private system frameworks.
The wrapper extracts these from that Xcode bundle's XcodeSystemResources.pkg
into a user-local cache and uses DYLD_FRAMEWORK_PATH for the native process.
It does not replace system frameworks. It also clears inherited DYLD overrides
and sets DEVELOPER_DIR for the native invocation. Independent launchd and XPC
requests are not routed.

They also need the Xcode 26 device-type profile database. Xcode 27 can replace
the profiles under `/Library/Developer/CoreSimulator/Profiles/DeviceTypes`
with a newer schema while leaving the old profile bundle names in place. In
that state, Xcode 26 `actool` starts successfully but fails compiling a normal
iPhone asset catalog with `Failed to find device type` / `No built-in simulator
device type found`. The tool binary and SDK are not the missing pieces. The
installer now passes the prepared Xcode 26 Developer directory into its
privileged deployment step and installs the matching Xcode 26 profiles, saving
the prior profile directories in a dated backup. If Xcode or simulator
services are active, the profile installer stops and the overall install can
be resumed after those processes are closed.

This system profile step is distinct from the user-local private-framework
overlay: the frameworks stay in the user's support cache, while CoreSimulator
looks for device profiles in its fixed system profile directory. The profile
change enables the local Xcode 26 `actool` route; it does not make the Xcode 27
Simulator service compatible or enable iOS 27 simulator runtimes.

## Profile fallback diagnosis — 2026-12-27

On the current host, the extracted Xcode 26.5 `CoreSimulator`, `CoreDevice`,
`DVTDownloads`, `ROCKit`, and nested helper frameworks all contain x86_64
slices. Both native Xcode 26 asset-tool version queries succeed when launched
with the user-local framework overlay. A PyManager iOS 27.2 device build then
compiled its storyboard, C/C++ sources, and linked the app, but Xcode 26
`actool` failed while thinning the catalog because it could not find a built-in
iPhone device type. All 124 Xcode 26.5 device-profile bundle names are present
on the host, but their contents differ from the Xcode 26 donor profiles. This
matches the earlier successful build state, which had the Xcode 26 profile set
installed system-wide.

The installer now carries that profile installer and supplies it with the
resolved Xcode 26 Developer directory during the privileged deployment phase.
It backs up the replaced profile bundles and aborts that install phase with a
clear retryable message if Xcode or simulator services are still active. The
updated installer app was built and its bundle contains the profile installer,
private-framework overlay helper, and pinned actool metadata. A post-install
full iOS build with the restored profiles has not yet been run; this is the
specific remaining verification step before calling the asset fix confirmed.

## Existing install and user-local download cache

The lookup order is a configured `INTEL_HAO_XCODE26_APP`, the normal Xcode
locations under `/Applications` and `~/Applications`, then the user-local
cache at `~/Library/Application Support/Intel-Hao-Xcode27/xcode26-installations`.
Only Xcode 26 bundles with x86_64 `actool`, `ibtool`, `ibtoold`, and
`clang-stat-cache` qualify.

When a caller explicitly selects the Xcode 26 backend and no local copy is
found, `scripts/ensure-native-xcode26-tools.sh` downloads Xcode 26.5 from
Apple Developer Downloads through the bundled `xcodes` helper, keeps the XIP
under `~/Library/Application Support/Intel-Hao-Xcode27/xcode-downloads`, and
expands Xcode into the user-local `xcode26-installations` cache. It does not
replace `/Applications/Xcode.app` or require administrator access. The next
run reuses the extracted app and cached XIP only after the required tools have
an x86_64 slice. On Intel, the installer refreshes the xcodes release list and
filters the requested release to its Universal entry before download. This
works around [Xcodes issue #456](https://github.com/XcodesOrg/xcodes/issues/456),
where duplicate Apple Silicon and Universal entries can cause `xcodes install`
to choose the first, ARM-only XIP on an Intel Mac. An earlier ARM-only app and
archive are retained under an `arm64-only-*` cache folder for diagnosis and
are never accepted as the Intel fallback. Set
`INTEL_HAO_XCODE26_DOWNLOAD=NO` to disable the download fallback.
Before extraction it checks for roughly three times the XIP size in free space;
if that reserve is unavailable, it leaves the completed XIP cached for resume.

For CLI builds, explicitly request the backend with:

```sh
INTEL_HAO_ASSET_BACKEND=xcode26 \
  scripts/xcodebuild-hao.sh -project MyApp.xcodeproj -scheme MyApp build
```

For GUI startup through the shell launcher, the same backend can be selected
with `INTEL_HAO_ASSET_BACKEND=xcode26 scripts/launch-xcode.sh`. The default
`auto` mode uses an already installed Xcode 26 and does not unexpectedly
download several gigabytes during ordinary Xcode startup.

This is a full-XIP download and extracted user-local Xcode cache, not a
small random-access XIP shard. We tested a Mach-O-only subset: it expanded to
about 3.8 GiB after adding platform bundles, and staged `ibtool --version`
still exited 134 without a valid version response. The experiment was removed from the active
installer path. A smaller Apple-tool shard is not considered ready until it
passes the same real asset and storyboard build smoke test as the full local
Xcode 26 route. Apple binaries are downloaded only to the user's Mac; they are
not included in the installer or repository.

Xcode 26 tools may reject Xcode 27 flags or assets. The local iOS
color-catalog smoke test produced Assets.car when run outside the Codex
sandbox. Inside the sandbox, CoreSimulator connections failed. Native Xcode 26
clang-stat-cache processed the Xcode 27.2 macOS SDK and wrote a 15 MiB stat
cache in about five seconds. The version queries through the native routing
returned valid plists.
Xcode 26 simctl listed iOS 26.5 and booted the existing iPhone 17 Pro.
The bootstatus wait timed out, although the device reported Booted and
returned a screenshot and accepted a Settings launch. Full Xcode 27 GUI builds, iOS 27 simulation,
App Store Connect validation and upload remain unverified. The wrapper
does not retry a compile after it has written output files.

An XIP is an Apple signed archive. Arbitrary HTTP byte ranges are not a
supported way to extract a working Xcode toolchain. A local subset needs the
tools' matching frameworks, resources, platform metadata and service
dependencies, so the implemented fallback caches the complete extracted Xcode
26 bundle when no existing installation is available.

## NullMoth experiments

The local Xcode 27 actool and ibtool were translated to x86_64 under
`.work/native-asset-check/nullmoth`. Their standalone version queries
failed because the sibling ibtoold was absent. With the local Xcode 26
ibtoold linked into the output directory, ibtool returned version XML;
actool timed out. Translating ibtoold exceeded the 45 second limit.
These outputs are diagnostic and are not installed as validated providers.
The background scanner continues to attempt ARM images independently.

## Local diagnostic installer

The local beta4-assets diagnostic package bundles the updated Hao child routing
and the Xcode 26 discovery scripts. It is unsigned and not notarized. It is
intended for local evaluation only. The runtime manifest marks the host ABI
catalog as unverified, so this package is not eligible for public release.
No installed Xcode is modified by building the package.

The fallback requires a separately installed Xcode 26. The simulator test
used its iOS 26.5 runtime. The booted device accepted a Settings launch, but
bootstatus did not finish within the test timeout. No iOS 27 simulator or
App Store Connect submission has been verified. A minimal macOS project build with assets and a storyboard now succeeds in
the isolated Xcode 27.2 candidate using the new embedded runtime and native
Xcode 26 fallback. This remains a local fixture result, not a full GUI or
production-project validation.


## End-to-end macOS fixture result — 2026-12-26

Using the assets4 Hao candidate embedded in an isolated copy of Xcode 27.2,
`xcodebuild-hao.sh` built `MinimalIBProbe` with the Xcode 27.2 macOS SDK and
compiler. The log confirms successful Xcode 26 native `clang-stat-cache`,
`actool`, and `ibtool` invocations, `Assets.car` output, storyboard linking,
and `BUILD SUCCEEDED`. This route is useful for builds where these compatible
Xcode 26 host tools are installed locally. It cannot satisfy missing Xcode 27
CoreSimulator service compatibility and does not guarantee that all Xcode 27
flags or asset formats work with Xcode 26 tools.

## Follow-up validation — 2026-12-26

The installer GUI and payload were rebuilt locally. The new fallback scripts
were present in the app bundle, and selecting Xcode 26 resolved to the existing
`/Applications/Xcode.app` installation without downloading or changing it.
`xcodebuild-hao.sh -version` returned Xcode 27.2.

A repeated macOS fixture run initially used a tools directory as
`HAO_GUEST_ROOT` instead of the extracted Apple guest volume. It aborted with
`malloc_zone_error` in `hao_native_call` and unresolved libobjc imports.
With the correct guest root, the Xcode 27 build completed successfully using
Xcode 26 `actool` and `ibtool`. The resulting app contained its executable,
`Assets.car` and storyboard nibs. The wrapper now reports a missing arm64e
cache in an explicitly selected guest root before starting Hao.

A temporary Xcode 26 Symbolication framework overlay also removed the
unresolved Objective-C symbol on a version query, but a build then aborted
with duplicate Objective-C classes from mixed Xcode 26/27 framework versions.
That overlay is not in the fallback.

Separately, native Xcode 26 `xcodebuild` using the Xcode 27 macOS SDK path
successfully ran the Xcode 26 `actool` and `ibtool` compile steps: it produced
`Assets.car` and storyboard `.nib` outputs. The overall build then failed in
Xcode 26's Info.plist task because its SDK registry did not know canonical SDK
name `macosx27.2`. This confirms the native asset tools can process the tested
fixture and SDK, but it does not establish a complete Xcode 27 build. A
downloaded Xcode 26 XIP expansion was not run in this validation.

## Real iOS build validation — 2026-12-26

With the correct extracted guest cache and the isolated Hao-embedded Xcode
27.2 candidate, the ChemSplash iOS project completed a generic physical-device
Debug build using the iOS 27.2 SDK. The first clean run exceeded the time limit
during Swift compilation. An incremental retry completed with `BUILD SUCCEEDED`,
including Swift compilation, linking, and asset compilation through local
Xcode 26. The resulting app contained its executable and a 214 KiB
`Assets.car`.

This was an unsigned build outside the Codex sandbox with eight build jobs,
explicit Swift modules disabled, and the Swift compiler plugin sandbox disabled
for this trusted test project. It does not establish a clean-build timing,
device installation, signing, or App Store acceptance. Sandbox disabling
remains opt-in via `INTEL_HAO_DISABLE_SWIFT_PLUGIN_SANDBOX=YES`.
The local logs are in `.work/fallback-ios-live.log` and
`.work/fallback-ios-incremental.log`.

## Finder launcher discovery

The rebuilt launcher also resolves a local Xcode 26 at each launch, including
when opened directly from Applications. It bundles the same read-only
discovery helper used by the CLI and does not download tools implicitly.
The explicit `hao` backend disables native asset routing. The `xcode26`
backend requires an available local toolchain. Rebuild and reinstall the
launcher to pick up this behavior on an existing installation.

## Clean build and project matrix

A fresh ChemSplash iOS build subsequently completed successfully in a new
DerivedData directory using the same unsigned generic-device settings.
The log is `.work/fallback-ios-clean-final.log`. This was a build only,
with the trusted-project Swift plugin sandbox opt-in enabled.

The local smoke matrix completed six of seven additional builds on the first pass.
OceanMapDownloader, MapsDownloader, RAM - Disk, StarMapDownloader,
BigTIFFViewer iOS and PyManager iOS succeeded. BigTIFFViewer macOS initially
stopped at `gdal.h` not found. An incremental retry with the existing universal
macOS `GDAL_PREFIX` completed successfully. Its iOS GDAL headers cannot
substitute for a macOS GDAL library. All seven logs still contained CoreDevice
unresolved-import diagnostics and CoreSimulator version warnings. Those
warnings remain unresolved even when a build succeeds.

Use `scripts/smoke-build-matrix.py` with a JSON array of entries containing
`name`, `project`, `scheme`, `sdk` and `destination`. An optional `settings` array supplies Xcode build
settings such as `GDAL_PREFIX=/path/to/macos-gdal`. Each build receives
separate DerivedData and a timeout. Use `--summarize` with the same output
directory to add diagnostic counts to an existing results file without
rebuilding. Results and logs are local under `.work/smoke-matrix-dec26`.

The successful BigTIFFViewer macOS retry is recorded in
`.work/bigtiff-mac-gdal-retry.log`. The original matrix retains the initial
failure so that the reason for the retry remains visible.

## Additional smoke builds

The extended local matrix in `.work/smoke-extra-dec26/results.json`
completed NTFSCore Debug, Ballistics Calculator X Debug, MapsDownloader
Release and BigTIFFViewer iOS Release successfully. Builds were unsigned,
with the native Xcode 26 asset fallback and the trusted-project Swift plugin
sandbox opt-in. The matrix runner supports a per-entry `configuration`
(default `Debug`). CoreDevice import and CoreSimulator version warnings
persisted in all four logs.

## Local CoreDevice client overlay

The installer can prepare a client-only overlay from the selected local
Xcode's `XcodeSystemResources.pkg`. It extracts CoreDevice,
CoreDeviceUtilities and ROCKit into the user's support cache. It never
installs the package or overlays CoreSimulator. The cache is keyed by the
Xcode build, checked for ARM64e slices and the linked CoreDevice version,
and reused by the launcher and CLI. Set `INTEL_HAO_COREDEVICE_OVERLAY=NO`
to skip automatic preparation and launcher selection. An explicitly supplied
`HAO_GUEST_FRAMEWORK_ROOT` takes precedence in the CLI.

On this Intel host, an isolated macOS MinimalIBProbe build and a clean
ChemSplash iOS device-SDK build succeeded with this overlay. Both logs had
zero Hao unresolved-import messages. The earlier baseline had nine
CoreDevice import diagnostics per build. The host CoreSimulator remains
1051.54 while Xcode expects 1174.21. This client overlay does not repair
the simulator service or validate physical-device communication. The iOS
build was unsigned and used the Xcode 26 asset fallback with the
trusted-project Swift plugin sandbox opt-in.

Logs are `.work/coredevice-overlay-build.log` and
`.work/coredevice-overlay-ios.log`. Preparation and cache lookup were
also tested in a separate local support directory. Existing installed
launchers need a rebuild to read the new framework-root resource.

## Release and CoreSimulator smoke checks

Unsigned Release builds of BigTIFFViewer macOS, PyManager iOS and
ChemSplash iOS succeeded with the local CoreDevice client overlay.
Results are in `.work/hard-smoke-dec26/results.json`. All three had zero
Hao unresolved-import messages. CoreSimulator version warnings persisted.

`scripts/simctl-host.sh` runs the installed x86_64 host simctl with the
matching local Xcode 26 developer directory. For example, use
`scripts/simctl-host.sh list runtimes` or
`scripts/simctl-host.sh spawn booted /usr/bin/uname -m`.
The host reported iOS 26.5 as available and the already booted iPhone 17 Pro
returned `x86_64`. This route does not change Xcode 27's simulator
discovery. Its IDE plugin expects CoreSimulator 1174.21 while the running
host service is 1051.54. Xcode 27 simulator destinations and iOS 27
simulation remain unverified. An isolated simulator-SDK build may proceed
after the warning, which does not establish a working simulator destination.

The ChemSplash iOS Simulator SDK 27.2 build completed after an incremental
retry. Its universal x86_64/arm64 app was installed and launched on a
new temporary iOS 26.5 iPhone 17 Pro through `simctl-host.sh`.
Boot, install, launch, shutdown and deletion of the test device all
returned zero. The initial clean simulator-SDK build timed out during Swift
compilation. The Xcode 27 IDE still reported the CoreSimulator version
mismatch; the successful host-client route does not establish iOS 27
simulation or Xcode GUI destination support. Logs are
`.work/sim-sdk-probe.log`, `.work/sim-sdk-retry.log` and
`.work/sim-install-smoke.log`.

## Repeatable simulator smoke test

Run the following against an already built simulator app:

```sh
scripts/smoke-simulator-host.py --app /path/to/SimulatorApp.app
```

The script selects an available iOS runtime and device type, creates a
uniquely named temporary device, boots it, installs and launches the app,
then shuts down and deletes only that device. Use `--runtime` and
`--device` to select explicitly. Cleanup failures are reported with the
device UUID for manual inspection. The host needs a compatible installed
Xcode 26 and an available simulator runtime.

The automated test was run successfully with ChemSplash built against the
iOS 27.2 Simulator SDK and the iOS 26.5 host runtime. It does not validate
the Xcode 27 GUI's device discovery, iOS 27 runtime support, signing, or
App Store submission.

## Installer integration

Install / Resume prepares the local CoreDevice client overlay and reuses or
downloads the Xcode 26 asset fallback before building the launcher. Download
failure is reported and Hao remains available. The Xcode 26 download is a full
Apple XIP and can be large. Set `INTEL_HAO_PREPARE_XCODE26=NO` to skip this
optional preparation, or `INTEL_HAO_COREDEVICE_OVERLAY=NO` to skip the client
overlay. The installer does not install a simulator runtime automatically.

The installer includes the build-matrix tools and a **Test a simulator app**
action. The action creates and removes a temporary device using the native
host client. It requires a compatible local Xcode 26 and an installed runtime.
