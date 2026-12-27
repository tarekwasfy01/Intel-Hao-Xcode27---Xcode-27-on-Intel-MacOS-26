# Compatibility and validation matrix

For simulator testing, use the [recommended Xcode 26 workaround](SIMULATOR-WORKAROUND.md)
where the app and host are compatible. Xcode 27 Simulator boot remains unverified.

## Current release and build evidence

Version 0.2.0-beta4.13 is the current signed and notarized GitHub release.
On the maintainer's Intel macOS 26.7.4 (25G424), the installed Xcode 27.2
and Hao payload completed ChemSplash iOS Release/Debug and
OceanMapDownloader macOS Release. PyManager iOS Release timed out during
storyboard compilation. Builds were unsigned and used the trusted-source
Swift plugin sandbox override.

Apple's [April 2027 submission requirements](https://developer.apple.com/app-store/submitting/)
specify the iOS/iPadOS 27 SDK or later and iOS 15 or later as the deployment
target. The successful device build demonstrates the SDK compilation step.
Signing, upload, App Store acceptance and Simulator boot remain unverified.

See [post-install tests](BETA4.13-POSTINSTALL-TESTS.md) and
[build routing](BETA4.13-BUILD-ROUTING.md).

This matrix separates source/fixture evidence from actual hardware behavior.
“Reported” is not equivalent to a local test. A successfully opened Xcode
window is not a build result.

| Host / target | Evidence | Installer | Xcode GUI | macOS device build | iOS device build | Simulator |
|---|---|---|---|---|---|---|
| Historical maintainer Intel, macOS 26.7.4 / 25G424, x86_64h, Xcode 27.2 + published Beta 4 build-tested runtime | Exact archive/hash and project evidence in `docs/BETA4-BUILD-TESTED-RUNTIME.md` | Beta 4.8 notarized; Universal Xcode 26.5 fallback PASS locally; second-Mac Beta 4.8 install NOT YET TESTED | Xcode 27.2 used for prior Beta 4 project builds | PASS: BigTIFFViewer Release, using Xcode 26.5 asset fallback + CoreDevice overlay (prior candidate) | PASS: PyManager and ChemSplash Release device-SDK builds, using Xcode 26.5 asset fallback + CoreDevice overlay (prior candidate) | Xcode 27 Simulator unavailable; native Xcode 26.5 host smoke is separate |
| Maintainer Intel, local Beta 4.9 installer candidate | Local app and unsigned PKG built; profile helper bundled. Post-install profile/build verification pending. See `docs/BETA4.9-RELEASE-CANDIDATE.md` | NOT RELEASED / unsigned | NOT RUN with candidate | Prior Beta 4 results only | Current candidate run reaches asset thinning, then fails because Xcode 26 profiles have not been applied | NOT RUN |
| Maintainer Intel, macOS 26.7.4 / 25G424, earlier Beta 3 runtime | Historical results retained in `docs/STATUS.md` | Historical PASS | Historical PASS | Historical PASS for named projects | Historical PASS for named projects | NOT RUN / unavailable |
| Ivy Bridge, x86_64-only, no AVX2, 25G424 | Public #1 report; local cache-path source and signature fixtures | Beta2 embed reported PASS | Manual workaround reportedly reached Welcome | FAIL / helper execution reported AMFI-killed | NOT RUN | FAIL / helpers reported AMFI-killed |
| Intel i9 x86_64h, 26.7.4 / 25G429 | Public #4 read-only static report | Original Beta2 stopped early; new source no longer rejects build string alone | NOT RUN | NOT RUN | NOT RUN | NOT RUN |
| Intel MacBookPro16,1, 26.7.3 / 25G342 | Public #5 report | Historical attempts stopped at host validation; update selection not locally reproduced | NOT RUN | NOT RUN | NOT RUN | NOT RUN |
| AMD Ryzen host, 26.3 / 25D125, x86_64 report | Public #6 report; distinct cache UUID and no Xcode 27 XIP | BLOCKED before Xcode download; new source removes version-only early stop | NOT RUN | NOT RUN | NOT RUN | NOT RUN |
| Maintainer host, current source-only assets4 probes | Direct compiler/tool tests and minimal fixture, distinct from published Beta 4 runtime project results | Local diagnostic package only; not a published installer result | Xcode version probe PASS | Minimal asset + storyboard fixture BUILD SUCCEEDED with Xcode 27 SDK/compiler and Xcode 26 asset fallback | Direct iOS SwiftUI library compile PASS; generic fixture timed out during Xcode initialization | Current Xcode 27 host service remains unavailable |

## Local regression status

| Check | Result | Evidence |
|---|---|---|
| Beta revision, preview, stable ordering and generated ordering properties | PASS | `scripts/tests/InstallerVersionOrderingTest.swift` |
| Runtime tag parsing and GitHub `Link: rel="next"` parsing | PASS | Same Swift regression executable |
| GitHub page fetching implementation compiles with SwiftUI app | PASS | `swiftc` app-source compile |
| Support-report synthetic redaction | PASS | `scripts/tests/test_support_report_redaction.py` |
| Default simulator-profile skip / explicit repair invocation | PASS | `scripts/tests/test_optional_simulator_profile_repair.py` |
| All installer script tests | PASS, 19 tests | `python3 -m unittest discover -s scripts/tests -p 'test_*.py'` |
| Hao public-entitlement and signature-cleanup tests | PASS individually | `source/hao-runtime/tests/tools/test_hao_embed_entitlements.py`; `test_hao_embed_signature_cleanup.py` |
| Rebuilt local Hao runtime and child routing | PASS | Release-flags compile, native child route, PATH route and raw exec route passed |
| Direct C, Swift/Foundation, macOS SwiftUI and iOS 27 SwiftUI compilation | PASS | Hao CLI probes against the local Xcode 27 compiler; iOS output is a library, not an app archive |
| Xcode 27 actool/ibtool with native Xcode 26 fallback | PASS for version and tag probes; device asset compile PASS | Freshly rebound test stubs; iOS compile wrote Assets.car outside the sandbox |
| Full Xcode 27 macOS project build | PARTIAL PASS | The minimal asset + storyboard fixture built successfully in the assets4 candidate; broader production projects remain unverified |
| Current Xcode 27 simulator discovery | BLOCKED | CoreSimulatorService / simdiskimaged returned refused or invalid connections |
| Complete Hao `make check` suite | NOT RUN | Upstream documents Apple Silicon + Rosetta and other inputs; this machine is Intel and lacks that reference environment |
| Beta4 installer app | PASS | Local 0.2.0-beta4 app; ad-hoc signature, strict verification |
| Beta4-assets4 unsigned PKG / signature / install | PKG built; no signature; not installed | `pkgutil --payload-files` and SHA-256 verified; `pkgutil --check-signature` reports no signature |
| Beta4 app/source ZIPs | PASS | `unzip -t` and SHA-256 verified; source ZIP excludes generated output and system graft path |
| Xcode 27 launch / SDK / project builds | NOT RUN | No isolated pristine Xcode 27 test copy; existing `/Applications` bundle was left untouched |

`source/hao-runtime/tests/tools` contains standalone scripts with custom
arguments and setup. Running it through generic `unittest discover` is not a
valid upstream test invocation; those results are excluded. Use the upstream
`make test`/`make check` harness on its documented host.


## Latest local candidate update (2026-12-26)

The assets4 candidate's minimal macOS app build completed successfully after
the native Xcode 26 `clang-stat-cache` route warmed the SDK stat cache. The
asset and storyboard phases also used native Xcode 26 tools. This evidence
applies to the isolated Xcode 27.2 candidate and this fixture only. It does
not resolve simulator service compatibility or establish success for every
project. The generic iOS device build is pending, and the payload remains
release-ineligible because the current host ABI cache validation does not
match the shipped tables.
