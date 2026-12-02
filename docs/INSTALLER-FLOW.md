# Installer flow

The eventual one-click app should perform the following steps in order and
write a readable, timestamped log for each phase.

The target release is one signed `.pkg` that installs and opens a GUI
installer. That installer obtains Xcode from Apple after user authentication,
then prepares Hao, installs the launcher, and offers to hide the original
Xcode bundle. A static package cannot contain Apple's Xcode download. The
current `package-installer-pkg.sh` is only a packaging stub: the GUI app and
the automatic post-install launch/progress workflow still need implementation.
A local unsigned package is acceptable for development tests, but not a
finished public release.

## 1. Check the host

Require Intel `x86_64`, macOS 26, AVX, a writable `/Applications` destination,
enough free disk space, and an interactive logged-in desktop session for the
final Xcode launch. Stop before changing files when a requirement is missing.

## 2. Locate or obtain Xcode

Search for the exact Xcode 27.2 build first. If absent, use the `xcodes`
command-line downloader and its Apple authentication flow. Never scrape or
reuse another user's download URL or credentials. If authentication or the
version lookup fails, ask the user to download Xcode from Apple and rerun the
installer against the resulting `.app`.

## 3. Fetch prebuilt Hao

Download a versioned Hao runtime package from this project's GitHub Release.
Verify its SHA-256 against the checked-in release manifest before extraction.
The package contains the prebuilt `hao`, `hao-stub`, runtime libraries,
embedder and supported stub skeletons. End users do not compile Hao.

Maintainers build release packages from the pinned Hao source and reviewable
patch. `scripts/build-hao-release.sh` is for maintainers only. Its build uses
all available CPU cores by default and records source commit, Tahoe build,
Xcode build, cache UUID and hashes in the release manifest.

## 4. Embed Hao into Xcode

Match the installed Xcode build and Tahoe build to a release skeleton set.
Fill each skeleton from the user's local Xcode executable and embed the result
in place. Translate the universal Xcode main executable and scan the rest of
the bundle for ARM-only executable images. Place one shared Hao runtime under
Xcode's own bundle and point each stub at it with a relative loader path.
Preserve ARM slices and entitlements recorded by Hao. Do not run
`codesign --deep` after embedding; it would rewrite signatures that Hao records.

The target Tahoe shared cache is not downloaded or copied into the installer.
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
hide the original Xcode bundle using the reversible Finder hidden flag. Do not
delete the original app. Provide `unhide-xcode.sh` and a restore guide.

## 7. Launch and report

Open the target Xcode through LaunchServices from the user's desktop session.
Do not `exec` the GUI executable from an agent or headless shell: that bypasses
the normal app-registration context. Keep the launcher visible in the Dock
only long enough to hand off to Xcode; Xcode itself should own its normal Dock
icon and menu bar.

The installer should collect a support report only with the user's review.
Crash reports, usernames, Apple account details, paths, hardware identifiers
and project names must be redacted before attaching them to a GitHub issue or
pull request.

