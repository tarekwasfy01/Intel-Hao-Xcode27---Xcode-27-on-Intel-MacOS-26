# Installer flow

The complete phase-by-phase implementation and recovery notes are in the
[technical guide](TECHNICAL-GUIDE.md#4-installer-phases-and-recovery).

## Packaged flow

1. Verify Intel architecture and the exact macOS version/build pinned by the
   release manifest. An incompatible host stops before Xcode or guest-cache
   downloads. The manifest also pins the Xcode version and build; a different
   build is preserved and rejected rather than being silently replaced.
2. Locate a pristine Apple-signed Xcode 27.2 bundle. If the matching app is
   already Hao-embedded, reject it as an embedding source and use a cached
   Apple XIP or download one through the bundled `xcodes` helper and Apple's
   interactive authentication. Completed XIPs stay cached for reruns.
3. Verify and reuse the pinned Hao archive and checksum-locked tools.
4. Reuse a compatible local arm64e guest sysroot or fetch only the needed
   restore-image extents through the bundled `ipsw` helper; validate the guest
   dyld cache before modifying Xcode.
5. Before embedding, compare the host dyld cache identity with the skeleton
   payload. If it differs, regenerate skeletons against the host's native
   x86_64 cache and validate complete image coverage. A cache UUID mismatch
   alone no longer rejects the host; local skeleton generation or coverage
   failure stops before Xcode is modified.
6. Smoke-test a native Intel Apple linker before the specialized Swift
   plug-in-server relink. Prefer Command Line Tools, then try the selected
   Xcode 27 toolchain. If neither can link a small x86_64 executable, stop
   before embedding and ask for Command Line Tools. The Swift server is
   optional when its iOS platform is not installed.
7. Embed Hao into the universal Xcode launcher and all scanned ARM-only
   program images, preserving library validation. This modifies Xcode in
   place; the original Apple XIP is the recovery source.
8. Preserve optional unsupported platforms outside the Xcode bundle, install
   the visible launcher, register it, hide the embedded Xcode app, and start
   it via launchd in the logged-in GUI session.
9. Leave Xcode System Components to Xcode's UI. The alpha does not install
   simulator runtimes or additional developer tools.
10. Start the resumable usage-aware Hao AOT cache worker after GUI launch. It
   polls Hao JIT-use records every 30 seconds while Xcode is running, queues
   eligible images into Hao's trusted system cache, and preserves per-image
   completion state for later plugin activity and resume.

## Resume behavior

State, completed downloads, verified caches, and phase checkpoints live in
`~/Library/Application Support/Intel-Hao-Xcode27`. Logs live in
`~/Library/Logs/Intel-Hao-Xcode27`. Reruns reuse validated artifacts and do
not embed a second time into a modified Xcode executable. If there is no
pristine matching app, the installer looks for a completed XIP in its cache or
Downloads, then uses Apple's authenticated `xcodes` download path. Partial XIP
data is not assumed to be reusable. The read-only preflight checks host and
source availability without creating installer state, downloading, or
modifying Xcode.

Unexpected shell failures are logged with the current installer phase, exit
status, source line, and failing command. This distinguishes a failure after
`host-validated` from a host-check failure and gives USB testers a useful log
even when the GUI only reports a nonzero exit code.

## Limits

There is no full Xcode backup. A failure during the in-place embed may require
restoring from the original XIP. The package does not include Apple software,
Xcode 26 binaries, simulator repair scripts, or a Homebrew installation. The
current simulator path remains broken; Settings is intermittent. See
[STATUS.md](STATUS.md).
