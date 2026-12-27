# Installer flow

**Simulator:** For testing, we recommend a separate Xcode 26 installation
with its matching runtime. The installer does not guarantee Xcode 27 Simulator
boot. See [Simulator workaround](SIMULATOR-WORKAROUND.md).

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
8. Prepare matching Xcode 26.5 legacy device profiles when the local fallback
   is available. The installer retains originals in dated backups and adds
   legacy screen fields. This step requires idle simulator services.
   System CoreSimulator replacement is opt-in through
   `INTEL_HAO_INSTALL_NATIVE_ASSET_HOST=YES`. Profile preparation does not
   install a simulator runtime or establish Simulator boot support.
9. Preserve optional unsupported platforms outside the Xcode bundle, install
   the visible launcher, register it, hide the embedded Xcode app, and start
   it via launchd in the logged-in GUI session.
10. Leave Xcode System Components to Xcode's UI. The installer does not install
    simulator runtimes or additional developer tools.
11. Start the resumable usage-aware Hao AOT cache worker after GUI launch. It
   polls Hao JIT-use records every 30 seconds while Xcode is running, queues
   eligible images into Hao's trusted system cache, and preserves per-image
   completion state for later plugin activity and resume.
12. Register a per-user NullMoth provider worker. Hao queues a canonical path
    for a provider miss while immediately retaining its guest/JIT path; the
    worker validates it against Xcode, Apple system, or Developer framework
    paths, hashes it off-thread, then translates and validates one provider at
    a time in the user cache. Provider metadata binds the result to the exact
    translator/runtime fingerprint so updates refresh stale entries. The
    worker resumes after interruption and keeps Xcode files untouched. A
    separate GUI action can run the broad ARM-only dylib scan; the scan pauses
    before a 10 GiB free-space reserve by default.

If the profile metadata must be restored, run the bundled
`repair-xcode27-simulator-profile-compat.py --restore` helper as administrator.
The originals are also retained under
`/Library/Developer/CoreSimulator/Profiles/DeviceTypes/` in a dated
`.Intel-Hao-Xcode27-profile-schema-*` backup directory.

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

## GitHub runtime updates

At launch, the installer queries the repository's GitHub Releases API for
compatible Hao runtime prereleases. It selects the most recently uploaded
runtime asset (`updated_at`, then GitHub asset ID), rather than relying only on
the release tag or release publication date. Maintainers can therefore delete
and upload a replacement `.tar.gz` with the same asset name and tag; the new
asset becomes the newest candidate and its changed digest prompts the user to
install it. A new tag is optional. The candidate must retain the established
asset naming pattern and target the pinned Tahoe/Xcode build.

The runtime `.tar.gz` includes its own `manifest.json`. New runtime
assets also require the matching `.tar.gz.manifest.json` sidecar for the
compatibility check before installation. The pinned legacy asset can be reused
without migration. GitHub's API-provided SHA-256 digest is obtained automatically. The
installer resumes the download under
`~/Library/Application Support/Intel-Hao-Xcode27/runtime-updates/<sha256>/`,
checks the completed archive against that digest, checks archive paths and
the embedded target identity, then delegates the normal install/resume flow
to `install.sh`. The normal payload extraction also validates the archive's
per-file inventory. No hash needs to be copied or typed by a user. A runtime
update that changes an already embedded Xcode requires Xcode to be closed;
the installer restores the pristine cached Apple XIP before embedding the new
runtime.

The GUI's **Install newest Hao runtime** action refreshes GitHub on each
button press, so replacing an asset after the installer opened does not leave
the button pointing at a stale API result. If a candidate exists, the
confirmation explains which runtime is being installed. A failed/interrupted
download leaves the cached partial file for a later resume. This is a runtime
update path, not an installer-app self-update; installer releases use their
separate update mechanism.

## Limits

There is no full Xcode backup. A failure during the in-place embed may require
restoring from the original XIP. The package does not bundle Apple software,
Xcode 26 binaries, simulator runtimes, or a Homebrew installation. The explicit
GUI action **Prepare Xcode 26 asset-tool fallback** reuses a local Intel-capable
Xcode 26 or downloads Apple's full Xcode 26.5 XIP and extracts it into the
user's Application Support cache. It never replaces `/Applications/Xcode.app`.
Profile metadata compatibility does not fix CoreSimulatorService or simulator boot.
Settings is intermittent. See
[STATUS.md](STATUS.md).
