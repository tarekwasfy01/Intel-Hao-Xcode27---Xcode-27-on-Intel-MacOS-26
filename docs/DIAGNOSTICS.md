# Diagnostic runbook

Use this page to capture enough context to reason about a failure without
guessing from one screenshot. Most commands below are read-only. Running
Xcode, `xcodebuild`, `xcrun`, or a simulator can have side effects and should
be treated as a separate test action.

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
