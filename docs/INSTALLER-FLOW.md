# Installer flow

The one-click `.pkg` installs and opens the SwiftUI installer app. The app
shows a timestamped log and estimated phase progress. It hands interactive
Apple ID and macOS administrator prompts to Terminal so credentials do not
pass through the app log. Working files go under the user's
`~/Library/Application Support/Intel-Hao-Xcode27`, outside the read-only app
bundle. The directory is deliberately persistent across app restarts and
installer-package upgrades.

The target release is one signed `.pkg` that installs and opens a GUI
installer. That installer obtains Xcode from Apple after user authentication,
then prepares Hao, installs the launcher, and hides the original Xcode bundle.
A static package cannot contain Apple's Xcode download or shared cache. The
release package bundles prebuilt Hao, `xcodes`, and the pinned `ipsw` helper,
so there is no Homebrew prerequisite and no toolchain download on a normal
run. Network transfers are limited to missing Apple components: Xcode itself
when absent, and the arm64e guest cache extracted from Apple's restore image.
The legacy extractor downloaded a 5.75 GiB intermediate disk image. The
installer now targets the current `ipsw` ranged-APFS mode, which reads only the
cache file extents and does not save either the full IPSW or full disk image.
The actual cache bytes still need to be transferred, so an existing compatible
local cache remains the lowest-download path.

## 1. Check the host

Require Intel `x86_64`, macOS 26, AVX, a writable `/Applications` destination,
enough free disk space, and an interactive logged-in desktop session for the
final Xcode launch. Stop before changing files when a requirement is missing.

## 2. Locate or obtain Xcode

Search for the exact Xcode 27.2 build first. If absent, use the bundled,
checksum-verified XcodesOrg `xcodes` CLI and its Apple authentication flow.
Never scrape or reuse another user's download URL or credentials. If
authentication or the version lookup fails, ask the user to download Xcode
from Apple and rerun the installer against the resulting `.app`.

## 3. Fetch prebuilt Hao

Use the versioned Hao runtime package bundled in the `.pkg`. During local
development without a bundled artifact, download it from this project's
GitHub Release instead. Verify its SHA-256 against the checked-in release
manifest before extraction.
The package contains the prebuilt `hao`, `hao-stub`, runtime libraries,
embedder and supported stub skeletons. End users do not compile Hao.

Maintainers build release packages from the pinned Hao source and reviewable
patch. `scripts/build-hao-release.sh` is for maintainers only. Its build uses
all available CPU cores by default and records source commit, Tahoe build,
Xcode build, cache UUID and hashes in the release manifest.

Maintainers stage the two standalone helper binaries with
`scripts/stage-installer-tools.sh`. It downloads checksum-pinned upstream
archives directly, without Homebrew, keeps their license notices, and thins
`ipsw` to the Intel slice. The local executables are ignored by Git and copied
into the installer app bundle when building the `.pkg`; end users download no
separate helper packages.

## 4. Embed Hao into Xcode

Match the installed Xcode build and Tahoe build to a release skeleton set.
Fill each skeleton from the user's local Xcode executable and embed the result
in place. Translate the universal Xcode main executable and scan the rest of
the bundle for ARM-only executable images. Place one shared Hao runtime under
Xcode's own bundle and point each stub at it with a relative loader path.
Preserve ARM slices and entitlements recorded by Hao. Do not run
`codesign --deep` after embedding; it would rewrite signatures that Hao records.

The target Tahoe shared cache is not copied into the installer. If the user
has a Maclator-compatible local sysroot, `scripts/install.sh` detects
`MACLATOR_SYSROOT` (or `~/maclator-sysroot`), prepares a symlink-only Hao guest
root, and records it in the launcher. Otherwise, the bundled current `ipsw`
helper uses ranged APFS reads to fetch only the arm64e cache files from Apple's
restore image, without saving the full IPSW or disk image. No Apple system file
is included in the package or GitHub release.
Precomputed skeletons are keyed to the exact cache UUID and OS build. If the
machine does not match a supported skeleton set, stop and offer a documented
local-linker fallback only when a compatible Apple linker and cache are
available; never use a skeleton from a different OS build.

## 5. Component installation

Let Xcode install its requested System Components through Xcode's own UI and
installation service. The working 2026-12-04 launch configuration proceeds
without the DisableLV connection error. Do not run Xcode's internal packages
manually, patch Apple's installer service, or weaken code-signing checks.
Record successful completion only after Xcode reports the components ready.

The public one-click installer does not search for or require Xcode 26, and it
does not replace Apple system frameworks with payloads from another Xcode
release. Simulator downloads must be initiated in Xcode → Settings →
Components. Apple's catalog provides universal runtimes for Intel, but the UI
path depends on the system CoreSimulatorService and its host frameworks. On
this machine, iOS 26.5 remains at “Preparing” and the service connection drops;
see `docs/STATUS.md`. The local Xcode-26 framework overlay is experimental and
is not part of the public installer.

## 6. Build and place the launcher

Build `Xcode 27 via Hao.app` with the Xcode icon, a normal visible application
bundle, and a target path recorded in `Contents/Resources/TargetPath.txt`.
Install it in `/Applications`, verify its bundle and ad-hoc signature, then
register it with the user's LaunchServices database. Keep the original Xcode
bundle hidden with the reversible Finder hidden flag; do not delete it.
Provide `unhide-xcode.sh` and a restore guide.

## 7. Launch and report

Start the Xcode launcher through the on-demand LaunchAgent in the logged-in
`gui/<uid>` domain using `scripts/launch-xcode.sh`. This reproduces the
successful local GUI launch context and avoids starting Xcode as a child of
Codex or another headless process. The agent plist lives under the persistent
Application Support directory, outside `~/Library/LaunchAgents`, so Xcode does
not auto-open at every login. The installer uses this same script after
installing and registering the launcher.

The installer should collect a support report only with the user's review.
Crash reports, usernames, Apple account details, paths, hardware identifiers
and project names must be redacted before attaching them to a GitHub issue or
pull request.

## Resuming an interrupted run

The installer stores its last completed phase in `install-state` under the
persistent Application Support directory and prevents two simultaneous runs
with a PID lock. A stale lock from a terminated run is cleared automatically.
Rerunning the same installer rechecks real artifacts instead of trusting the
phase text: an Apple-signed Xcode source is verified again, the Hao archive is
SHA-256 checked, the extracted payload is reused only when complete, and a
completed guest-cache extraction is validated against its pinned UUID. A
completed embed is recorded so a retry does not translate the same Xcode
executable twice. A failed/incomplete embed has no completion marker and must
be restored from Apple's XIP before retrying.

If the exact Xcode version is present with a clearly Hao-modified launcher
that no longer has Apple's Team ID, the installer removes that same-version
app only after a fresh XIP is cached, then installs the pristine Apple copy.
If the Apple Team ID remains but macOS cannot complete the trust check, the
installer preserves the app and stops. A trust-service failure is not proof
that the app is modified, and must not trigger deletion; other Xcode versions
are always left alone.

Xcode archives are retained under
`~/Library/Application Support/Intel-Hao-Xcode27/xcode-downloads`. A completed
XIP in `~/Downloads` is adopted into that cache; installation uses a second
hard link when possible so `xcodes` can move its input to Trash without losing
the retained archive. `xcodes download` does not expose a documented
byte-resume interface in this installer. If the XIP transfer itself is
interrupted before a completed archive appears, it may need to be downloaded
again. After the XIP has completed, later retries do not need to fetch it
again.

The installer invokes `xcodes install --no-superuser` after the archive has
been cached. This lets Xcodes finish extraction and signature assessment
without an extra administrator-password prompt. Xcodes skips its optional
privileged first-launch workflow in this mode; Xcode can then present its own
license and component setup when the user opens it. The installer does not
install Xcode packages behind the user's back.

The smaller Hao and xcodes-tool downloads use `curl --continue-at -` with a
persistent `.part` file. Their checksums are verified before atomic promotion
to the final cached archive. For the arm64e guest cache, `ipsw` publishes each
completed output file atomically and leaves completed files after a later
extraction error; reruns retain and validate those completed files. A
partially written output file is not guaranteed to resume at its byte offset.
Such `.ipsw-*.tmp` outputs are moved under `.interrupted-partials/` before a
retry, preserving them for diagnosis without letting a stale temporary block
the extractor. Their data may need to be fetched again.

The GUI's “Installation starten / fortsetzen” button starts the same
idempotent script again and displays the last recorded checkpoint. Current
release manifests remain gated until the full Xcode acceptance flow succeeds.

