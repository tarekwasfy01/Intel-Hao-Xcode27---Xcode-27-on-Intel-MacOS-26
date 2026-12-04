# Acceptance plan

The complete installer is not ready until these checks pass on a dedicated
Intel Tahoe machine and each result is recorded with its OS build and Xcode
build number.

## Installer

- Detects Intel macOS 26 and rejects unsupported hosts before writing files.
- Reuses an installed exact Xcode build, or downloads it through the user's
  authenticated Apple flow when absent.
- Builds pinned Hao with the documented fallback toolchain.
- Embeds the universal Xcode executable and every required ARM-only helper.
- Records the shared-cache UUID, embedded executable count, hashes and log.
- Does not modify SIP, NVRAM, the System volume, or install a kernel extension.
- Installs the launcher, hides the original bundle reversibly, and restores
  visibility cleanly when asked.
- Can be interrupted and resumed without duplicating files or silently
  overwriting another Xcode version.
- A completed Xcode XIP, verified Hao archive/payload, and completed guest
  cache survive closing the installer and are reused on the next run.
- Incomplete Xcode XIP transfer behavior is reported accurately; no claim of
  byte-level resume is made unless the chosen downloader supports it.
- A terminated installer leaves a recoverable stale lock, while an active
  installer prevents a second concurrent run.

## Xcode startup

- Double-click launcher from Finder and start it from the documented CLI in
  an active desktop login.
- Welcome/onboarding UI appears without a stop-sign icon.
- Accept license; continue through the first-run flow; record any external
  agent permission prompt separately from component installation.
- Restart Xcode and reopen windows without a crash.
- Confirm app registration, Dock identity, menu bar, log path and process
  parent are correct.

## Components and toolchain

- Xcode system components install through a supported flow.
- Verify receipts and exact versions after installation.
- Open Xcode Settings from the welcome screen and again from an open
  project. Close and reopen Settings and switch between General and
  Components. Record the loaded Hao UUID and the first exception for each run.
- Open Components → Info on an installed component. Record whether the
  panel renders, the main thread blocks, or a child service exits. Check
  simulator availability independently of the Info panel.
- Run `xcodebuild -version`, `xcodebuild -list`, then a small project build.
- Verify child tools, SourceKit, Swift compiler, signing, XPC helpers and
  plugin loading.
- Open a Swift file in a package, exercise code completion and build a
  project with a Swift macro. These actions reach different Swift value,
  callback and child process paths than opening the project window.
- Test project builds with and without previews; report simulator support as a
  separate capability (it is not required for this project's first goal).

## Recovery and support

- A failed setup leaves the original Xcode visible and usable when possible.
- Unhide and launcher removal are documented and idempotent.
- Support bundle excludes credentials and redacts personal paths and device
  identifiers before sharing.
- Every reported crash is tied to the correct timestamp and parent process;
  agent-started headless crashes are not conflated with Finder launches.

