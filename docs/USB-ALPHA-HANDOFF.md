# USB alpha test handoff

The next step is a test on the second Intel Mac. Do not install this package
on the maintainer Mac. The handoff folder contains:

- `Intel-Hao-Xcode27-Installer-0.2.0-alpha1.pkg`: GUI installer plus the
  matching Hao payload. It is an unsigned preview package, not a public
  release.
- `Intel-Hao-Xcode27-source-0.2.0-alpha1.tar.gz`: project source and the
  complete pinned Hao source mixed into one tree at commit
  `f3abab48c2a6022c2bd1a24aede6ba42fdb7076e`, plus the Tahoe patch and
  notices. There is no separate Hao source archive.
- `README-USB-TEST.md` and `SHA256SUMS`.

## Exact target

Use Intel x86_64 macOS 26.7.4 build 25G424 with Xcode 27.2 build 25400.63.5.
The full host, guest, and Hao identities are in
`releases/prebuilt-tahoe.json` and the
[technical guide](TECHNICAL-GUIDE.md#1-goal-and-support-boundary).

The package has not been signed or notarized. macOS may require explicit
approval for this controlled test. The package does not contain Apple's
Xcode, XIP archive, macOS restore image, simulator runtime, or Xcode 26
frameworks. If Xcode or guest data is missing, the setup uses Apple's
authenticated download flow and requires Internet access. The target does
not compile Hao.

## Test order

1. Verify the USB `SHA256SUMS` before opening either artifact.
2. Install the PKG on the second Mac and confirm the English installer GUI
   opens.
3. Use the Show Xcode in Finder control and confirm that the generated
   Terminal command opens without an AppleScript error.
4. Review the planned Xcode path and checkpoints before pressing Start. The
   install action modifies Xcode in place; there is no full bundle backup.
5. Confirm interactive Apple/macOS prompts appear in Terminal, then record
   the last completed phase and whether Xcode reaches the project chooser.
6. If it reaches Xcode, test project opening, Settings, and Components
   separately. Do not start a simulator download unless you are prepared to
   record the known failure state.

Return the result with exact macOS/Xcode versions and a short redacted log
tail. Do not send passwords, Apple credentials, signing keys, whole crash
reports, or logs containing personal identifiers. Do not publish the handoff
or upload it to GitHub until the second-Mac test is reviewed and the package
is properly Developer ID signed and notarized.
