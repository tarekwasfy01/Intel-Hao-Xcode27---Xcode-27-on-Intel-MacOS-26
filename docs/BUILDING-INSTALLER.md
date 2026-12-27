# Rebuild and customize the installer

This guide covers a fresh Intel macOS installer app, an optional local PKG, and
the source paths to change when preparing a custom build for a specific,
reproducible problem. It does not claim that rebuilding alone fixes Xcode
Settings, project builds, or Simulator. The current acceptance limits are in
[`STATUS.md`](STATUS.md).

This document is embedded in the installer app and linked from its **Info**
window. It is intended for maintainers building from the repository; the
installed app does not contain the full Hao source checkout or Xcode source
archive and cannot rebuild its own source tree in place.

## 1. Build model

The build produces these layers:

1. `installer/InstallerApp.swift` becomes the SwiftUI installer app.
2. `src/launcher.c` becomes the small Intel launcher helper.
3. The local Workspace MCP Go source becomes a loopback-only MCP helper with
   full-computer and read-only profiles. The official OpenAI tunnel-client
   source becomes its Intel macOS helper. Both source snapshots, licenses, and
   docs are copied into app resources.
4. A matching prebuilt Hao archive is verified against
   `releases/prebuilt-tahoe.json` and copied into the app. It is not rebuilt
   during this step. `build-hao-release.sh` builds directly from the integrated
   Hao tree and produces skeletons for the main application, ARM-only tools,
   and every universal launchable helper found across `Xcode/Contents`.
5. The app embeds `source/nullmoth` as an optional translation payload,
   plus `prepare-nullmoth-provider.sh` for building hash-bound runtime dylib
   providers that Hao prefers for app-domain guest libraries and can consume
   after a native dependency load fails.
   Its source, LLVM tools, licenses, and local integration note are copied into
   `InstallerPayload/upstream/nullmoth`; `translate-full.sh` is included in
   the shell-script allowlist. It uses Apple's local Python/tool chain and
   requires installed Command Line Tools or Xcode. Its output is never written
   to Hao's AOT cache or Apple's system framework paths.
6. Optionally, `package-installer-pkg.sh` wraps the app in a macOS PKG. Public
   distribution requires Developer ID signatures and notarization.

`scripts/build-installer-app.sh` contains an explicit `payload_scripts` list.
If a custom installer flow adds a shell script, add it to that list so it is
actually copied into the app; source files present in the checkout are not
automatically included in the app bundle.

End users do not need Go or Homebrew to run the installer. The optional
NullMoth translation action uses Apple's Python and native tools from an
installed Xcode/Command Line Tools; the main Hao install does not need NullMoth
to run. The maintainer build machine needs the tools listed below. The official
tunnel-client Go modules may need to download the first time it is built.

## 2. Maintainer prerequisites

Build on a Mac with Apple's command-line build tools and the pinned source
checked out:

- `swiftc`, `clang`, `codesign`, `plutil`, `lipo`, `ditto`, `pkgbuild`, and
  `xcrun` from Xcode or Command Line Tools;
- Go 1.27 or newer for the pinned OpenAI tunnel-client source;
- Python 3, `curl`, `shasum`, and standard macOS command-line utilities;
- network access for pinned helper downloads and uncached Go modules;
- the exact matching Hao archive specified in `releases/prebuilt-tahoe.json`;
- for a signed release, Developer ID Application and Developer ID Installer
  certificates plus a configured Apple notarytool keychain profile.

Check the toolchain:

```sh
xcode-select -p
swiftc --version
clang --version
go version
python3 --version
```

The package target remains Intel x86_64. The installer now treats the
manifest's macOS, Xcode, and cache identities as compatibility information:
it logs mismatches, discovers an available pristine Xcode, and regenerates
Xcode executable skeletons from that local Xcode and native cache. Successful
embedding still depends on that local toolchain and the target's actual image
layout; mismatch acceptance does not promise runtime compatibility.

## 3. Prepare the matching Hao archive and pinned helpers

Set a writable Go module cache. A developer-owned cache avoids placing module
files in protected system locations:

```sh
export INSTALLER_GO_MODULE_CACHE="$HOME/go/pkg/mod"
mkdir -p "$INSTALLER_GO_MODULE_CACHE"
```

Fetch the exact Hao artifact URL and SHA-256 from the checked-in manifest, then
verify the download before using it:

```sh
mkdir -p .work/downloads
HAO_ARCHIVE="$PWD/.work/downloads/Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5.tar.gz"
HAO_URL="$(python3 -c 'import json; print(json.load(open("releases/prebuilt-tahoe.json"))["artifact"]["url"])')"
HAO_SHA256="$(python3 -c 'import json; print(json.load(open("releases/prebuilt-tahoe.json"))["artifact"]["sha256"])')"
curl --fail --location --retry 3 "$HAO_URL" --output "$HAO_ARCHIVE"
printf '%s  %s\n' "$HAO_SHA256" "$HAO_ARCHIVE" | shasum -a 256 --check
```

The vendored Hao source includes generated ABI tables stamped for macOS
27.2.1 / 26B131, while this Tahoe host is 25G424. The public source checkout
does not include the upstream table-generation pipeline, so this repository
cannot claim that it regenerates those tables for an arbitrary host. The
installer will attempt a mismatched runtime and report the identities; this
removes the version gate, not the underlying ABI risk. A previous Alpha 17
`HaoStress` run built iOS device and Simulator SDK targets with the existing
table set, but does not establish that all projects or tools work. The
maintainer release gate remains separate from an install attempt.

For local diagnostics, the builder can compile the current source, use
host-local Xcode skeletons, and keep the table mismatch in its manifest. This
is not a full host-specific table rebuild. The builder now continues past the
cache gate automatically, records the mismatch, and marks the result
`compatible_with_host_cache: false` and `release_eligible: false`:

```sh
XCODE_APP_PATH=/Applications/Xcode-27.2.0.app \
HAO_LOCAL_ALPHA=YES \
HAO_REUSE_SKELETONS_FROM="$PWD/dist/prebuilt-tahoe-25G424-iosbuild-alpha17" \
HAO_RELEASE_STAGE="$PWD/.work/hao-diagnostic-stage" \
HAO_RELEASE_ARCHIVE="$PWD/.work/hao-diagnostic.tar.gz" \
./scripts/build-hao-release.sh
```

The upstream Swift ABI table generator is not included in the public source.
This local mode reuses existing tables; it neither regenerates them nor
validates them for Tahoe. The generated payload can be installed for an
explicit local experiment, but it must not be described as a validated release.

After the gate passes, build a fresh local Hao payload from an untouched copy
of the pinned Xcode release on the matching Intel Tahoe host. Each build uses
a temporary source copy, so it does not depend on prior build files.

```sh
HAO_ARCHIVE="$PWD/.work/hao-custom.tar.gz"
XCODE_APP_PATH=/path/to/pristine/Xcode.app \
  HAO_LOCAL_ALPHA=YES \
  HAO_RELEASE_STAGE="$PWD/.work/hao-custom-stage" \
  HAO_RELEASE_ARCHIVE="$HAO_ARCHIVE" \
  ./scripts/build-hao-release.sh
export INSTALLER_HAO_MANIFEST="$HAO_ARCHIVE.manifest.json"
export HAO_PREBUILT_ARCHIVE="$HAO_ARCHIVE"
```

Choose new output paths for subsequent builds. The sidecar contains the archive
digest and is intended for a local installer with the archive embedded. To
ship a separate archive in a GitHub release, publish that archive and set its
URL in the installer manifest after testing the matching build.

Stage the pinned `xcodes` and `ipsw` helpers and preserve their upstream
licenses:

```sh
./scripts/stage-installer-tools.sh
```

This downloads pinned releases directly; it does not use Homebrew. The build
script compiles the MCP and tunnel-client helpers from their vendored source.
Go modules are downloaded through `GOPROXY` when missing from the module
cache. You can set `GOPROXY` to a trusted Go module proxy if required.

## 4. Build a fresh installer app preview

Choose a new output name. `build-installer-app.sh` deletes and recreates the
exact output path, and it only permits output directly under `dist/`:

```sh
INSTALLER_VERSION=0.2.0-alpha1-custom1 \
INSTALLER_GO_MODULE_CACHE="$INSTALLER_GO_MODULE_CACHE" \
HAO_PREBUILT_ARCHIVE="$HAO_ARCHIVE" \
./scripts/build-installer-app.sh \
  "dist/Intel-Hao-Xcode27 Installer Custom1.app"
```

The build compiles both Go helpers for `darwin/amd64`, compiles the SwiftUI
app, embeds the pinned Xcode/Hao scripts and docs, and ad-hoc signs the app for
local development. It does not install Xcode. Launch the generated app from
Finder to inspect its UI; the Xcode changes begin only after the user presses
**Install / Resume** and confirms any macOS authorization prompt.
The installation batches Xcode embedding, platform handling, launcher
deployment, and hiding the original bundle into one macOS administrator
authorization request. The later usage-aware AOT cache worker is a separate
operation and may request authorization for its protected cache.

Useful build controls:

| Variable | Purpose |
| --- | --- |
| `INSTALLER_VERSION` | Preview app version shown in the bundle |
| `INSTALLER_BUNDLE_ID` | Bundle identifier; leave the project default for a normal local build |
| `INSTALLER_GO_MODULE_CACHE` | Writable Go module cache used for the tunnel-client build |
| `GOPROXY` | Go module proxy, defaulting to `https://proxy.golang.org` |
| `HAO_PREBUILT_ARCHIVE` | Required matching archive when the manifest status is `alpha` or `released` |
| `INSTALLER_HAO_MANIFEST` | Separate manifest for a local preview using its own embedded Hao archive. A URL is optional for an embedded archive. |
| `APP_SIGN_IDENTITY` | Optional Developer ID Application identity for signed app builds |

## 5. Validate the preview app

These are package sanity checks. They do not prove that the installer can
modify Xcode successfully or that Xcode works afterward:

```sh
APP="dist/Intel-Hao-Xcode27 Installer Custom1.app"
codesign --verify --strict "$APP"
plutil -lint "$APP/Contents/Info.plist"
file "$APP/Contents/Resources/InstallerPayload/bin/local-workspace-mcp"
file "$APP/Contents/Resources/InstallerPayload/bin/openai-tunnel-client"
"$APP/Contents/Resources/InstallerPayload/bin/openai-tunnel-client" --version
```

Both helpers should report Mach-O x86_64. The tunnel-client version should
identify the commit pinned in
`third_party/openai-tunnel-client/UPSTREAM.md`. For the functional acceptance
sequence—installer launch, Xcode source selection, Hao embed, Xcode launch,
Settings, project build, and Simulator—use the separate matrix in
[`TEST_PLAN.md`](TEST_PLAN.md). Record each milestone independently.

## 6. Build a local development PKG

The PKG wrapper installs the app under `/Applications`. Give the app and PKG
new output names so previous previews remain available. An unsigned package
is for local development only:

```sh
PKG_VERSION=0.2.0-alpha1-custom1 \
ALLOW_UNSIGNED_PKG=YES \
INSTALLER_GO_MODULE_CACHE="$INSTALLER_GO_MODULE_CACHE" \
HAO_PREBUILT_ARCHIVE="$HAO_ARCHIVE" \
./scripts/package-installer-pkg.sh \
  "dist/Intel-Hao-Xcode27 Installer Custom1.app" \
  "dist/Intel-Hao-Xcode27-Installer-0.2.0-alpha1-custom1.pkg"
```

The package command builds the app unless `SKIP_APP_BUILD=YES` is set. Use
that flag only if the app at the supplied path is already the exact build you
intend to package. The package script refuses to overwrite an existing PKG.
Do not install the package merely to check that it was created; package build,
package installation, Xcode modification, and Xcode acceptance are different
steps.

## 7. Make a custom problem-fix build

Start from a branch and keep the fix at the layer that owns the failure:

| Failure | Likely source area |
| --- | --- |
| Installer window, tunnel setup, Keychain behavior | `installer/InstallerApp.swift` |
| Install/resume sequence, authorization, checkpoint recovery | `scripts/install.sh` and the specific script it invokes |
| Hao import, JIT, AppKit, or Swift runtime fault | integrated source in `source/hao-runtime/` |
| Wrong host/Xcode/cache accepted | `releases/prebuilt-tahoe.json` and validators; preserve strict identity checks |
| MCP protocol, selected-root boundary, tool filtering | `third_party/local-workspace-mcp-upstream/` |
| OpenAI tunnel-client setup | `third_party/openai-tunnel-client/` and the tunnel methods in `installer/InstallerApp.swift` |
| PKG install location/signing | `scripts/package-installer-pkg.sh` and `scripts/build-notarized-release.sh` |

For each custom fix:

1. Capture the exact checkpoint, command, exit code, Xcode/macOS build,
   runtime UUID, relevant log tail, and crash frame before changing files.
2. Reproduce the failure once on the pinned setup. Separate installer failure
   from Xcode-runtime failure and from unsupported Simulator/project-build
   behavior.
3. Make the smallest change in the owning source layer. Do not remove
   architecture checks, payload checksums, signer/page-hash validation,
   library validation, Keychain protection, the MCP profile allowlists, or the
   explicit loopback listener restriction to make a run appear successful.
4. Update focused documentation and any relevant regression/acceptance case.
   A compile or a visible Xcode window is not proof that the reported problem
   is fixed.
5. Rebuild a fresh app with a new name using section 4. Run its documented
   acceptance actions and record the results in `docs/STATUS.md` and
   `docs/EXPERIMENT-LOG.md`.
6. If only installer UI/scripts changed, reuse the exact pinned Hao archive.
   If Hao/runtime source or skeleton generation changed, generate a new
   target-specific payload using `scripts/build-hao-release.sh` against the
   pristine matching Xcode app and host cache. Review its manifest and
   checksum, update the release manifest only for that artifact, and rebuild
   the installer. Never present a different target payload as interchangeable.
7. Build a new local PKG with section 6 only after the app preview is
   reviewable. Public release requires the signed/notarized flow below.

Do not treat changing the installer UI as a fix for a fault in Xcode's guest
runtime. A UI message or retry button can improve recovery, but a Runtime/JIT
fix belongs in the integrated Hao source tree and requires a newly generated,
matching payload. Likewise, an SDK or simulator fix must pass the actual
download, registration, and boot acceptance steps before the installer can
claim support.

For diagnostic collection, use [`DIAGNOSTICS.md`](DIAGNOSTICS.md). Do not
commit raw crash reports, user logs, Xcode archives, API keys, signing keys,
Apple downloads, or local caches.

## 8. Sign and notarize for direct distribution

Public direct distribution needs both identities and a notary profile. Set
them only in the maintainer's local environment/keychain; never commit them:

```sh
APP_SIGN_IDENTITY="Developer ID Application: Example (TEAMID)" \
INSTALLER_IDENTITY="Developer ID Installer: Example (TEAMID)" \
NOTARY_PROFILE="intel-hao-notary" \
PKG_VERSION=0.2.0-alpha1-custom1 \
HAO_PREBUILT_ARCHIVE="$HAO_ARCHIVE" \
INSTALLER_GO_MODULE_CACHE="$INSTALLER_GO_MODULE_CACHE" \
./scripts/build-notarized-release.sh \
  "dist/Intel-Hao-Xcode27-Installer-0.2.0-alpha1-custom1.pkg"
```

The script signs the app and installer package, submits the PKG to Apple,
staples the result, and validates the ticket. A custom preview without these
identities must stay labeled unsigned and must not be described as ready for
public direct download.
### Runtime prerelease acceptance

The updater reads the matching `.tar.gz.manifest.json` GitHub release asset
before offering a new runtime. The sidecar must match the archive digest and
the selected Xcode, macOS, guest cache, and host cache identities. It must
declare `release_eligible: true`, `compatible_with_host_cache: true` and
`abi_tables.host_cache_validation: passed`. Upload the sidecar alongside the
archive. The installer also checks the embedded manifest during installation.

`build-hao-release.sh` defaults to an unaccepted artifact. After the ABI gate
and end-to-end build tests have passed, the maintainer can set
`HAO_RELEASE_ACCEPTED=YES` when building the release artifact. This flag
cannot override a failed ABI gate. Diagnostic builds remain ineligible.

The published Beta 3 is a narrow legacy exception for the exact tested
libhao hash and recorded host UUID. `prepare-tested-runtime.py` records this
separately as `legacy-unverified`; it does not mark the ABI gate passed.
The installer accepts only the pinned legacy binary under this exception.
