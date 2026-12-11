# Project status

Last updated: 2026-12-11. This page summarizes verified results for the current Intel/Tahoe experiment. The detailed design and evidence are in [TECHNICAL-GUIDE.md](TECHNICAL-GUIDE.md), [DIAGNOSTICS.md](DIAGNOSTICS.md), and [EXPERIMENT-LOG.md](EXPERIMENT-LOG.md).

## Hao upstream refresh (2026-12-11)

The public `lythka/hao-runtime` `main` branch was checked against the vendored
base and still resolves to commit `d25585f7d4ad1215953fc0ee2fe9876c339e5944`;
there are no newer upstream commits to merge. The Tahoe integration patch was
regenerated from the current vendored source and now applies cleanly to that
exact upstream base. Its current SHA-256 is recorded in
[`source/hao-runtime/UPSTREAM.md`](../source/hao-runtime/UPSTREAM.md).
The current session's additional `git ls-remote` refresh could not resolve
`github.com`; therefore the last successful upstream check remains the
2026-12-11 check above, not a new verification of remote state.

The local source compiles, but this is not a runtime release. The current
candidate's isolated storyboard compile passes with the installer's exact
release flags. Its iOS asset compile still crashes after CoreSimulator cannot
discover valid device profiles and loses its `simdiskimaged` connection. The
reported iOS build problem therefore remains unresolved. Do not publish this
candidate runtime archive or replace the current release payload based on
source compilation or patch-application checks alone.

## Target identity

| Component | Tested identity |
| --- | --- |
| Host | Intel x86_64; macOS 26.7.4 (25G424) |
| Xcode | 27.2 (25400.63.5, 27B52) |
| Native cache in maintainer payload | x86_64h, UUID `196F330150DA380B8364BE52D4538D1B` |
| Guest cache | macOS 26.6.2 (25G83), Mac14,8, arm64e UUID `F2E86C53-6052-388B-BA71-5A0C9B569413` |

## Verified results

| Area | Result | Boundary |
| --- | --- | --- |
| Host preflight | PASS on the maintainer Intel Mac at 26.7.4 / 25G424 | Other Intel models/builds require validation |
| Xcode GUI | PASS: Xcode reached the project chooser and an opened project through the Hao launcher | Settings later crashed; GUI stability is unresolved |
| Xcode System Components | PASS once through Xcode's own UI | Not a repeated clean-host acceptance test |
| iOS SDK builds | A historical `HaoStress` fixture build passed for `iphoneos` and `iphonesimulator`, Debug, arm64, unsigned | It is not currently reproducible with the source-built runtime; `actool`/`ibtoold` and minimal project probes have timed out. No current real-project build pass is established |
| Swift plug-in server | PASS in an isolated Xcode-like fixture: native Intel CLT clang/SDK relinked an ARM Swift plug-in server; output had x86_64 + ARM and `__HAO_MAIN` | Isolated linker/embedding test, not yet a second-Mac installer acceptance result |
| Hao runtime in Alpha 17 | The published Alpha 17 manifest pins the older Alpha 6 v5 archive; its `libhao.dylib` SHA-256 is `d8f888e5d1443a784562c4b8a19c8b177a3f0353814d7e57a4c4046197e647f6` | It does not contain the newer runtime used by the passing iOS build fixture |
| Beta 1 Hao runtime candidate | Latest compatible prerelease asset `Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5-beta1.tar.gz`, SHA-256 `3c365de27ba62a1b953103fdba9479bce46f5679220eb1b20cf3cecd3f1e45ac`; embedded `libhao.dylib` SHA-256 `20aa759da805832133647b05449f2221713d6243cd93666eba12d0cd12dc3022`; `xcode27_ibtoold_compat=true` | Historical SDK fixture builds passed; bounded tests on real ChemSplash and PyManager catalogs and a ChemSplash device build timed out at actool/ibtoold startup. Do not claim real-project build support yet |
| Current diagnostic runtime candidate | SHA-256 `6dc12d9421f71d11db2b21bff42bb1cc98ac9e07fa4888e23f6c95e8012336c9` (x86_64); built with the installer release flags | Isolated storyboard compile passes; iOS `actool` asset compile crashes in CoreSimulator/ObjC formatting after simulator discovery errors. Not release-ready; no archive promoted |
| Resume runtime replacement | Beta 1 source detects a runtime hash mismatch and restores pristine Xcode from the cached Apple XIP before embedding the pinned runtime | Requires Xcode to be closed; not yet confirmed on a second Mac |
| Runtime prerelease updater | Beta 2 source queries GitHub prereleases, orders compatible runtime assets by upload time and asset ID, and compares GitHub's published digest; replacing an asset under the same tag is designed to trigger an update | Beta 2 is published as the latest installer release; verify updater behavior against live assets on another Mac |
| Installer signing | PASS: Beta 1 app signed Developer ID Application; PKG signed Developer ID Installer | Beta 1 has a confirmed app-launch crash; do not use it for testing |
| Notarization | PASS: Beta 1 app and PKG Accepted, stapled and validated; `pkgutil` signature and Gatekeeper install/execute assessments passed | Notarization did not catch the update-checker crash |
| x86-only host cache path | Installer, embedding, release gate, interface-unit, payload and runtime identity tools now discover plain `x86_64` and `x86_64h` caches; end-to-end support is blocked because the current runtime's compiled ABI tables target different macOS/cache inputs | Reporter MacPro6,1 / Ivy Bridge is not yet supported by a validated release; skeleton relinking alone is insufficient |
| Simulator runtime | FAIL / unresolved: iOS 26.5 stuck at Preparing/Installing; iOS 27.2 Unavailable. Host framework is 1051.54 and native `simctl` reports an invalid CoreSimulatorService connection, cannot kickstart `simdiskimaged`, and cannot discover runtimes or device types. Xcode 27 profiles store screen values in `capabilities.plist`, while 1051.54 expects legacy `profile.plist` keys. A reversible same-profile converter was added; a dry run found 124 affected profiles and a three-profile fixture passed apply/validation/restore. It has not been applied to system profiles, and no simulator or iOS build pass is established. | Excluded from alpha claims; system profile conversion, healthy service discovery, simulator boot, and post-repair iOS build remain unverified. See [SIMULATOR-PROFILE-COMPAT.md](SIMULATOR-PROFILE-COMPAT.md). |
| Settings | UNRESOLVED: opened in an earlier run; later opening caused Xcode crash | No fix accepted |
| Second-Mac installation | PASS: user confirmed the Alpha17 preview3 installer completed successfully on the other Mac | User-reported acceptance; no detailed second-host diagnostics supplied |

## Latest bounded build diagnosis (2026-12-11)

### Native cache/table mismatch found

The source-built Tahoe runtime compiles with the installer flags, but its
cache-derived ABI tables do not match this host. `tools/hao_catalog_gate.py`
against `/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_x86_64h`
reported host cache UUID `196F330150DA380B8364BE52D4538D1B` and **16 of 16
cache-bound tables made for other UUIDs** (`262FA161F25B34F2B18BC7ED4369D620`
and `954AA5DE1C5D3D479921AF7AF681D333`). `generated.lock` identifies those
tables as generated for macOS 27.2.1 / build 26B131, while the installer target
is macOS 26.7.4 / build 25G424. The upstream architecture guide says the
generators for compiled-in tables are not part of the repository. Do not
publish or install the current source-built runtime as a Tahoe fix until those
tables are regenerated and pass the cache gate.

This is also the blocker for the issue reporter's x86_64-only cache. The
embedder accepts both x86_64 and x86_64h caches and can relink Xcode skeletons
against the selected cache, but that does not regenerate the runtime's
compiled-in ABI tables. The current build now prints the selected cache subtype
and UUID and exits before compilation or skeleton work when those tables are
stale. A plain x86_64 cache is a supported CPU subtype in Hao's documented
floor; it still needs ABI tables generated and validated for its actual Tahoe
cache before the installer can claim support.

The pinned installer manifest still describes the older Beta 1 archive and
patch digest. The vendored source pin is d25585f7d4ad1215953fc0ee2fe9876c339e5944
with patch SHA-256 `685401a2dc2a0566e1ecc9b92663c9c6bb0cc34b5d0e0419c2cb4176d716f44c`;
its current exact-flags runtime build is SHA-256
`6dc12d9421f71d11db2b21bff42bb1cc98ac9e07fa4888e23f6c95e8012336c9`. These
are source/build identities only, not a validated runtime release. The release
builder now runs the cache gate before skeleton generation and stops early on
this mismatch.

The root AOT cache currently contains format 8 files; this source expects
format 10. The newer runtime cannot use those old cache files, so it falls
back to JIT until a matching runtime-bound cache is generated. This explains
additional cold-start/build delay but does not, by itself, explain the
CoreSimulator/Objective-C crash during iOS asset compilation.

A source `make aot` run built the runtime but did not pass its AOT test target:
the macOS host lacks GNU `timeout`, and a temporary local wrapper let the
suite continue only far enough to encounter restricted `chmod`/set-ID cases,
host-cache mismatch checks, and integration-sensitive expectations. Treat
that run as blocked/inconclusive, not as a runtime test pass. The release
builder's new cache gate is a separate, successful fail-fast check.

The current-source local runtime was embedded into an isolated copy of Xcode;
the installed Xcode and system frameworks were not changed. With providers both
enabled and disabled, `actool --version` and asset-tag discovery exceeded a
20-second limit. Running `actool` without Hao exited immediately because
Xcode's ARM-only `CoreThemeDefinition` is unavailable to a native Intel
process. A direct Hao-loaded `clang -v -E -dM` invocation completed in 2.3
seconds, while a bounded minimal macOS `xcodebuild` stopped after external-tool
discovery and timed out at 35 seconds. Its log reported CoreSimulatorService
connections refused and simulator discovery disabled. These results narrow
the problem to the Xcode/Hao tool-service path, but do not yet identify a safe
runtime fix or establish that CoreSimulator is the only cause.

The runtime updater's local `PREPARE_ONLY` path accepted the staged candidate
archive and generated a compatible selected manifest after checking its
GitHub-style SHA-256, archive paths and pinned target/Xcode/cache identities.
This verifies the updater's local preparation logic only: no GitHub asset was
published, no live GitHub release-selection check was performed, and the
candidate was not installed into the user's Xcode.

## Release-flag Interface Builder and iOS asset probes (2026-12-11)

An earlier comparison used a candidate built without the installer definitions
`ALLOW_SIGNED_GUEST_ROOT_WITH_LV=1`,
`QUARANTINE_UNCERTIFIED_SWIFT_STORAGE=1`,
`XCODE27_SETTINGS_NIL_RING=1`, and `XCODE27_IBTOOL_COMPAT=1`. That test was not
representative: Library Validation ignored its guest root and the tool stopped
on `CoreThemeDefinition` before reaching the Interface Builder code under
investigation.

The candidate was rebuilt with the exact flags from `scripts/build-hao-release.sh`
and tested only in `.work/ibtool-candidate.qlBjeI/Xcode.app`; the installed Xcode
was not changed. Its runtime SHA-256 is
`6dc12d9421f71d11db2b21bff42bb1cc98ac9e07fa4888e23f6c95e8012336c9`. The
release-gated, exact-symbol JavaScriptCore disassembly-label fallback now lets
the minimal storyboard compile pass. This fallback only skips an optional
diagnostic callback in `ibtoold`; it is not evidence that general JSC or
Interface Builder ABI gaps are fixed.

The bounded iOS `actool` asset-compile probe still fails. Its stderr reports
missing CoreSimulator device-profile screen keys, failure to discover device
types/runtimes, and a disconnected `simdiskimaged`. The subsequent `ibtoold`
crash occurs while CoreFoundation formats an Objective-C argument; it is a
separate runtime/ABI failure and has not been fixed. The complete bounded log
is retained locally at
`/var/folders/rd/cp4858bx67bffxkk4lx_t6r40000gn/T/xcode27-tools-c78vh1jx/actool-ios-asset-compile.stderr`;
this user-specific temporary path is evidence for this run, not a distributable
artifact. No iOS application build, archive, runtime release, or GitHub asset
replacement is claimed.

The latest source build was already up to date. Its embedded runtime identity
and checksum are listed in the acceptance matrix. In a separate bounded run,
the isolated Xcode candidate timed out during storyboard compilation at 20
seconds and a minimal macOS project build at 45 seconds. The project log shows
the still-missing legacy device-profile fields and then stalls at `ibtool
--version`. These outcomes mean neither the current source runtime nor its
installer archive is ready to replace the GitHub prerelease asset. See the
dated evidence and exact repair state in [DIAGNOSTICS](DIAGNOSTICS.md).

## Follow-up runtime check (2026-12-11)

The upstream source refresh dropped three `ibtoold` JavaScriptCore signature
bridge entries; they are restored in the working tree. A broad experimental
fallback was previously rejected after it moved a storyboard crash into native
`libobjc` initialization. The current patch uses a narrower exact-process,
image, and symbol fallback for an optional JSC diagnostic callback. With the
installer's exact release flags, the isolated minimal storyboard compile now
passes. This does not resolve the later iOS asset-compile crash.

There is a recorded earlier `HaoStress` Simulator SDK build pass in
`.work/ios-build-simulator-sdk.log`, but it is not reproducible with the
archived runtime today. The current exact-flags candidate passes the minimal
storyboard probe, while direct iOS asset compilation still crashes after
CoreSimulatorService reports invalid/missing device profiles and
`simdiskimaged` disconnects. The candidate is not verified for full builds
and must not be published as a replacement runtime.

## Alpha17 preview3 installed release

The **Alpha 17** release contains installer build **0.2.0-alpha17-preview3**. The user confirmed the installation succeeded on the second Mac. The app and PKG were signed with Developer ID; Apple's notarization submissions were **Accepted**, the PKG staple validated, and package signature/Gatekeeper checks passed on the maintainer host.

**Important runtime distinction:** The packaged installer manifest still points to `Intel-Hao-Xcode27-Hao-25G424-Xcode-25400.63.5-v5.tar.gz` from Alpha 6 (SHA-256 `0c01afa91aa2d4a515eb83fca50caa4fc3752136fa43c42a6b8fb66195c4416b`). The locally tested `iosbuild-alpha17` Hao archive is separate, has SHA-256 `3c365de27ba62a1b953103fdba9479bce46f5679220eb1b20cf3cecd3f1e45ac`, and was not attached to Alpha 17 or selected by its manifest. Therefore the successful iOS fixture builds document a newer candidate runtime, not the runtime delivered by the published release. In addition, `install.sh` resumes an existing Hao-embedded Xcode without replacing its runtime. A pristine-source install of Alpha 17 still selects the old pinned archive.

| Artifact | SHA-256 |
| --- | --- |
| `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.pkg` | `887a30f6e23420d27d6dddd8defc6d44fce3e7f65d6febd0f0b4d313adbad91` |
| `Intel-Hao-Xcode27-Installer-0.2.0-alpha17-preview3-DeveloperID-notarized.app.zip` | `6ab19ad5a613ea013a24630af88bccb562a35966ee884ac8f12bfeda1b45d577` |

The GitHub release is tagged `v0.2.0-alpha17`. The PKG asset uses the versioned filename expected by the installer's self-update feature. It is the same byte-for-byte package as the local preview3 artifact; verify its checksum after downloading. The app ZIP is the notarization-accepted preview3 app archive. GitHub also provides source archives for the release tag.

## Beta 1 candidate work

The runtime prerelease is published separately as `hao-v0.2.0-beta1-runtime`. It is the candidate runtime that passed the recorded `HaoStress` iOS device and Simulator SDK fixture builds. Beta 1 updates the installer manifest to that archive and fixes resume so a mismatched older embedded runtime is not silently kept: the installer restores matching pristine Xcode from the cached Apple XIP and then embeds the current runtime. The app's update-version parser also recognizes `alphaN-previewM` tags, allowing a running Alpha 17 preview build to see Beta 1.

The notarized Beta 1 app and PKG passed package-content audit, Developer ID signing, Apple notarization and staple/Gatekeeper checks. After launch, however, the app crashed in `InstallerModel.isVersionNewer` while running the GitHub update check. The crash report identifies an `NSRange` created from `Substring` indices and applied to a different `String`, triggering a Foundation range assertion. Do not use Beta 1 for testing. The source fix uses matching UTF-16 ranges, and a corrected Beta 2 build is in progress. No installer Beta 1 GitHub release was published.

| Artifact | SHA-256 |
| --- | --- |
| `Intel-Hao-Xcode27-Installer-0.2.0-beta1-DeveloperID.pkg` | `6fc4fb3379e41408f5421e93de11cc07e30e9c9eda30249fe3f1d085d1e1dba2` |
| `Intel-Hao-Xcode27-Installer-0.2.0-beta1-DeveloperID.app.zip` | `4cc3aa5d5b4fc3d75bbaef9862648f106dc002dc8fd70664b2daafb87e0b3ce5` |

The extracted Beta 1 PKG contained the expected runtime URL and archive hash, `xcode27_ibtoold_compat=true`, runtime-mismatch replacement from the cached Apple XIP, and bundled NullMoth/MCP assets. All 24 shipped shell scripts passed `bash -n`. This verifies packaging and wiring, not a fresh end-to-end iOS project build on the second Mac. Simulator runtime installation/boot remains unverified.

## Beta 2 correction

The update checker's prerelease parser now builds `NSRange` against the same `NSString` whose UTF-16 ranges it reads. This fixes the Beta 1 startup crash observed on macOS 26.7.4. Beta 2 is published as the repository's latest release at [`v0.2.0-beta2`](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/v0.2.0-beta2), tagged at build commit `7169b096b3babcda457878844aee5e410818d9c4`.

The release contains the Developer ID app ZIP, PKG, and `SHA256SUMS.txt`. Their SHA-256 values are `85ad8fce329747784b3ffadc23e723c80e81102e7db9bd1353e86531b0199415` (app ZIP) and `e58cfae370b2586b7494409791523ab1a2169aaec676af52b2fadbcc6759db53` (PKG). These are the exact artifacts previously notarized and copied to USB; the installer source/runtime remains distinct from the newer Hao source commit on `main`.

Known limitations remain: Simulator runtime installation is unresolved; Settings stability and full project/asset-tool compatibility are not established. The release notes list the tested scope and current boundaries.

## Build and translation evidence

The `HaoStress` fixture successfully built through `scripts/xcodebuild-hao.sh` for both the iOS device and iOS Simulator SDK. The successful commands compiled SwiftUI `@State` macros, eight Swift worker files, Objective-C++, generated asset symbols and the asset catalog, then linked and validated each app. These were SDK builds; the Simulator runtime was not launched. Release/archive signing, PyManager's production scheme and general third-party project compatibility are not established.

NullMoth v5 providers have passed narrow isolated checks, including a C provider and a CoreSVG provider in the ARM guest. A Swift-heavy IconComposerFoundation provider crashed `ictool`; the provider was subsequently rejected by validation and the tested `ictool --help` invocation succeeded through Hao JIT. This does not establish full Icon Composer or general developer-tool functionality. See [diagnostic evidence](DIAGNOSTICS.md#xcode-27-build-and-tool-smoke-tests).

## Host cache UUID fallback

The embedder can select either an `x86_64` or `x86_64h` native dyld cache and
regenerate Xcode linker skeletons for it. The source-built runtime also
contains cache-derived ABI tables; those currently target a different OS/cache
identity, so the build gate correctly stops before producing an incompatible
runtime. A release supporting the reporter's x86_64-only cache still requires
matching ABI tables and validation on that cache. See [the cache mismatch
runbook](DIAGNOSTICS.md#host-dyld-cache-uuid-mismatch) and [issue
evidence](EXPERIMENT-LOG.md#x86_64-only-host-cache-fallback).

## Next acceptance steps

1. Complete USB installation and launch testing on the second Intel Mac; record exact OS, Xcode, installer build and first failed command if any.
2. Verify GUI Terminal handoff, admin authorization, resume behavior and creation/use of the Applications launcher.
3. Have the issue reporter test the x86_64-only cache path; record generated skeleton coverage and embed outcome without collecting private credentials or raw personal data.
4. Keep Settings and simulator results marked unresolved until repeatable acceptance passes.
5. Keep simulator support and Settings stability marked unresolved; neither was covered by the second-Mac installer success.

Never commit Apple software, private signing material, dyld caches, simulator runtimes, credentials, raw crash reports or unredacted user logs.
