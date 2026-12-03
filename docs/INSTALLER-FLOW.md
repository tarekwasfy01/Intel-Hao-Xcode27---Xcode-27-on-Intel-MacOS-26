# Installer flow

The one-click `.pkg` installs and opens the SwiftUI installer app. The app
shows a timestamped log and estimated phase progress. It hands interactive
Apple ID and macOS administrator prompts to Terminal so credentials do not
pass through the app log. Working files go under the user's
`~/Library/Application Support/Intel-Hao-Xcode27`, outside the read-only app
bundle.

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

## 5. Component receipts

Inspect the Xcode component receipts and log missing components. The
Continue-after-install crash is still under investigation. Until the cause is
known, do not automatically run the internal `.pkg` files with `sudo`. Prefer
Xcode's own installation service; if that remains broken, add a manual
installer step only after package provenance, signature behavior and rollback
have been reviewed.

## 6. Build and place the launcher

Build `Xcode 27 via Hao.app` with the Xcode icon, a normal visible application
bundle, and a target path recorded in `Contents/Resources/TargetPath.txt`.
Install it in `/Applications`, verify its bundle and ad-hoc signature, then
register it with the user's LaunchServices database using `lsregister -f` from
the unsandboxed Terminal installer. Open the registered launcher so the user
gets Xcode in the logged-in Aqua session. Then hide the original Xcode bundle
using the reversible Finder hidden flag. Do not delete the original app.
Provide `unhide-xcode.sh` and a restore guide.

## 7. Launch and report

Register and open the launcher through LaunchServices from the user's
unsandboxed desktop session. Do not `exec` the GUI executable from an agent or
headless shell: that bypasses the normal app-registration context. Keep the
launcher visible in the Dock only long enough to hand off to Xcode; Xcode itself
should own its normal Dock icon and menu bar.

The installer should collect a support report only with the user's review.
Crash reports, usernames, Apple account details, paths, hardware identifiers
and project names must be redacted before attaching them to a GitHub issue or
pull request.

