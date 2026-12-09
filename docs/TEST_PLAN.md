# Acceptance plan

Tests are performed on the user's second Intel Mac before publication. Keep
the scope to the exact host and Xcode build recorded in the release manifest.
The current results are summarized in [STATUS.md](STATUS.md); the detailed
limits are in [TECHNICAL-GUIDE.md](TECHNICAL-GUIDE.md).

## Package and installer

- Verify `SHA256SUMS` for the PKG and combined source archive.
- Confirm the package has the expected installer app, selected scripts,
  compiled Hao payload, helper tools, and licenses.
- Confirm that simulator repair scripts, Xcode 26 frameworks, Apple Xcode,
  Apple restore images, SDKs, and simulator runtimes are absent.
- Install the package on the test Mac; verify the GUI installer opens.
- Press the installer action only when ready for in-place modification of
  Xcode. Verify that Terminal opens without an AppleScript/TCC error and that
  an administrator prompt is shown there.
- Interrupt at a safe checkpoint, rerun, and verify that completed downloads
  and validated artifacts are reused.
- Verify that failures are logged in the user's Intel-Hao-Xcode27 log folder
  and that the GUI shows the last checkpoint.

## Xcode launch and GUI

- Verify the exact OS, Xcode, host-cache, guest-cache, and Hao identities.
- Confirm pristine Apple-signed Xcode is detected before embedding.
- Confirm the launcher appears in Applications/Finder and is launchable by
  double-click; confirm the embedded Xcode bundle can be unhidden.
- Start via the launchd GUI-session path and confirm the project chooser
  appears.
- Open a project, then separately test Settings and Components → Info. Record
  each result; one successful Settings opening is not sufficient for a pass.
- Trigger Xcode's System Components UI only if needed and record whether the
  normal UI installer completes. Do not substitute manual internal package
  installation for this acceptance item.

## Build, CLI, tools, and Simulator

The repository fixture has now passed bounded unsigned Debug builds for both
the iOS device and Simulator SDK. That validates SDK compilation and linking,
not an installed simulator. Remaining acceptance work is:

- CLI: distinguish `xcodebuild -version`/SDK discovery from a real project
  build. The `HaoStress` fixture passes; separately test a production project.
- Project: record build settings, tool path, first failing command, stderr,
  and exact Hao/runtime UUID.
- Simulator: verify the Xcode Components status, download completion, runtime
  registration, device creation, and boot. A runtime visible in `simctl` does
  not count if Xcode remains at Preparing/Installing or cannot boot it.
- Icon Composer, Instruments, DeviceHub, SourceKit, previews, signing and XPC
  services each need their own successful end-to-end evidence.

The isolated Swift plug-in server embedding fixture also passes using the
native Intel Apple Command Line Tools linker and SDK. Re-run it as part of the
second-Mac installer acceptance test; do not infer installer success from the
isolated fixture.

## Release checks

- Verify the app signature uses Developer ID Application and the package uses
  Developer ID Installer.
- Submit the final package to Apple notarization, staple the ticket, validate
  the staple, inspect `pkgutil --check-signature`, and assess with Gatekeeper.
- Confirm no credentials, Apple assets, caches, personal logs, or crash
  reports are in the release or source archive.
- Do not publish until the USB test is reviewed and every claim in the README
  matches the acceptance evidence.
