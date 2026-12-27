# Simulator fallback proposals

For regular simulator testing, use the [recommended Xcode 26 workaround](SIMULATOR-WORKAROUND.md).
The Xcode 27 integration described here is experimental.

## 1. Xcode Settings integration (first priority)

Investigate routing the Components download action from the Hao-hosted Xcode 27
GUI to a compatible component service. Identify the actual request, selected
platform, version and architecture before implementing any interception.
Preserve progress, cancellation, errors and installed-state refresh. No working
GUI redirection has been demonstrated yet. Avoid killing shared simulator
services or rewriting arbitrary download requests.

An Xcode 26 runtime is not an iOS 27 runtime. If the requested version is
unavailable, offer an explicitly labeled iOS 26 fallback only when compatible.
Do not report an older runtime as the requested version.

## 2. Apple command-line export and import

Apple documents `xcodebuild -downloadPlatform iOS -architectureVariant universal
-exportPath <directory>` and `xcodebuild -importPlatform <exported-runtime>`.
Use an explicitly selected compatible developer directory and matching host
services. Cache completed exports for retry. Check runtime availability after
import. This is a candidate backend for the GUI integration, subject to host
compatibility and normal administrator authorization.

## 3. Reuse an already installed runtime

Read the native CoreSimulator runtime inventory and compare platform, version,
build and availability. Offer compatible installed runtimes without downloading
again. Xcode 27 may reject an older runtime even when Xcode 26 lists it.

## 4. Separate Xcode 26 Simulator workflow

If the native Intel toolchain and host services work, open the built app in
the matching Xcode 26 Simulator environment. This only covers apps compatible
with that OS and architecture. Device builds using the Xcode 27 SDK remain
independent.

## 5. Runtime diagnosis

Capture bounded read-only diagnostics for the selected developer directory,
host simctl architecture, service versions and runtime inventory. The current
local probe reported no x86_64 slice in the installed host simctl. Resolve this
before attempting import. Keep system service modifications opt-in and
reversible. An available runtime does not establish successful simulator boot.

Reference: [Apple component download and import documentation](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components).

## Local prototype source

The working tree contains source for a separate **Sim** menu-bar helper.
Its Download & Install action invokes `simulator-fallback.sh` with the
embedded Xcode 27 toolchain through Hao, requests a universal iOS export and
imports it with the same toolchain. The log is available from the menu.
Exports are retained for reuse. Set `INTEL_HAO_SIMULATOR_MENU=NO` to skip
launching it. This prototype has not been built into or tested through the
published installer.

The earlier Xcode 26 backend is no longer used for this action. This is a
companion UI, not an interception of Xcode Settings. The actual
Settings download button and its progress state remain unchanged. The native
CoreSimulator host must be functional for import, and successful import does
not guarantee Xcode 27 accepts the runtime. No system frameworks are replaced
by the helper. Full download/import and simulator boot still require testing
on the target Mac.

## Settings investigation

The local Xcode 27 logs on 2026-12-27 showed repeated
`DVTDownloadsUtilitiesErrorDomain Code=-1` with underlying
`com.apple.MobileAssetError.Query Code=5` while querying installed assets.
This does not establish the cause of the Simulator download hang. The logs
also showed connections to `com.apple.CoreSimulator.CoreSimulatorService`.
The observed UI path uses DVTDownloads/MobileAsset; a subprocess invocation
of xcodebuild has not been established.

For a bounded service-name trace on the next Hao launch, first quit Xcode,
then run `INTEL_HAO_TRACE_CORESIMULATOR=YES scripts/launch-xcode.sh`.
The trace appears in `~/Library/Logs/Intel-Hao-Xcode27/launchd-start.log`
or the launcher log. It records service names and call sites without changing
requests. Reproduce the Settings action once and turn tracing off by launching
normally next time. An already-running launchd job keeps its existing environment.

### Component selector trace

The vendored Hao source supports
`INTEL_HAO_TRACE_COMPONENT_DOWNLOADS=YES` at launcher start. This requires
building and embedding the updated runtime first. It records matching
Objective-C selector names, receiver classes and guest return addresses,
up to 256 entries per process. Swift-only calls may remain invisible.
The trace does not redirect requests or inspect callback contents.

The local probe is `scripts/test-component-download-trace.sh` with
`HAO_GUEST_ROOT` set to the matching guest root. The source change is also
recorded in `patches/hao-runtime/component-download-trace.patch`, to be
applied after the main Hao patch when rebuilding from upstream.
