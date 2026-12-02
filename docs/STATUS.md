# Status

Last updated: 2026-12-02

## Verified on the experiment machine

- Host: Intel Mac, macOS Tahoe 26.7.2.
- Xcode bundle: 27.2 (`25400.63.5`).
- Hao's embedder was extended to recognize Tahoe's
  `dyld_shared_cache_x86_64h` filename as well as `dyld_shared_cache_x86_64`.
- The Xcode main executable was translated in place with Hao and linked to
  five native dependencies.
- The launcher app bundle builds and passes its local ad-hoc code-signature
  verification.
- Xcode has reached onboarding through Hao. A Continue action later crashed.

## Not established

- The latest user Continue crash has not yet been matched to a crash report.
  The available 09:56 report is from an assistant-started CLI run and crashes
  in `HIServices` during `RegisterApplication`; it predates the reported
  onboarding Continue failure.
- Current package receipts show `XcodeSystemResources` and `MobileDevice` are
  absent, while `MobileDeviceDevelopment` and `CoreTypes` are present. This
  makes the user's suspicion plausible, but does not prove those receipts
  caused the Continue crash.
- `pkgutil --check-signature` reports `invalid signature` for the internal
  package files in both Xcode 27.2 and the installed Xcode 26 bundle. Do not
  treat that result alone as proof of corruption, and do not install packages
  manually until their source and signing behavior are understood.
- The actual GUI launch from Finder has not been observed in the Codex
  execution environment because its `gui/501` LaunchServices/Finder services
  are unavailable.
- `xcodebuild`, Swift compiler subprocesses, XPC services, extension loading,
  code signing, plugin discovery and project builds have not passed acceptance.

## Current next actions

1. Obtain the crash report from the user's latest Continue crash and compare
   its timestamp and parent process with the assistant-run 09:56 report.
2. Reconcile missing package receipts with the exact installed Xcode 27.2
   component packages, then retry Continue after a controlled component
   install through Xcode or a validated Apple installer path.
3. Complete per-app Hao embedding for the full Xcode bundle and verify every
   executable in the generated manifest.
4. Run the acceptance plan on a logged-in desktop session.
5. Only then enable the one-click installer path that hides the original app
   and places the launcher in `/Applications`.
6. Implement the GUI installer app and connect it to the staged scripts; then
   make `package-installer-pkg.sh` produce the single user-facing `.pkg`.

## One-click package status

The repository contains scripts for checking, downloading, embedding, and
launching, plus a `pkgbuild` wrapper that expects an installer `.app`. That
GUI app does not exist yet, and no distributable `.pkg` has been built. The
maintainer Hao release builder also remains gated by matching-Xcode acceptance;
the release manifest is `not_ready`, so end-user installation currently stops
before changing Xcode.

