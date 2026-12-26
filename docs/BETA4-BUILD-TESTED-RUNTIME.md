# Beta 4 build-tested runtime and installer

The [runtime prerelease](https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/tag/hao-v0.2.0-beta4-build-tested)
contains the exact Hao archive used for the successful local build tests.

- Archive SHA-256: `b5185c3950fcf1a39ad345abe82c8edc1a4ab84fb7a3881e33db31176b6f0cb4`
- libhao SHA-256: `3817ae13f4eb8f572e2909c7b321c9e7e962f153186a0355b21d2c60611b31d5`
- Installer manifest: `releases/prebuilt-tahoe-beta4-build-tested.json`

The Developer ID installer downloads this archive from GitHub and verifies its
SHA-256 and file inventory. The archive is external so Apple can notarize the
installer without rewriting the tested Hao binaries. The installer prepares
the local Xcode 26 asset fallback and CoreDevice client overlay when available.
These steps depend on separately obtained Apple resources.

## Verification

The local macOS BigTiff and iOS device PyManager and ChemSplash Release builds
passed using the build wrapper, Xcode 26 asset tools and a local CoreDevice
overlay. The downloaded runtime from the packaged installer was compared with
the embedded runtime used in those builds. Apple accepted and stapled the app
and PKG. Gatekeeper accepted the PKG.

The Xcode 27 simulator device support remains disabled by a CoreSimulator
version mismatch. The native iOS 26.5 host simulator smoke test passed.
Direct GUI build parity, clean-machine installation, signing and App Store
submission remain unverified. Host ABI validation is still
`unverified-cache-mismatch`; this is a diagnostic prerelease. Other cache
UUIDs and pre-AVX2 hosts are not validated.

## Rebuilding

Run `scripts/build-beta4-tested-release.sh` with `APP_SIGN_IDENTITY` and
`INSTALLER_IDENTITY` set to the matching Developer ID identities. Supply
either `NOTARY_PROFILE` or `NOTARY_KEY_PATH`, `NOTARY_KEY_ID` and
`NOTARY_ISSUER` for Apple notarization. Existing outputs are preserved and
must be moved aside before rebuilding. No credentials belong in the repository.

The normal release manifest remains unchanged. This candidate uses explicit
diagnostic distribution opt-in and does not change compatibility metadata.

## Source snapshot alignment

The default installer manifest now selects this exact published Beta 4 archive.
The current `patches/hao-runtime/xcode27-tahoe.patch` has since changed from
the patch hash recorded inside the archive manifest. Both facts are recorded
separately in `releases/prebuilt-tahoe.json`: `hao.patch_sha256` remains the
archive's original build provenance, and `source_snapshot.hao_patch_sha256`
identifies the newer patch in this repository. The current source must be
rebuilt and validated before it can replace the published runtime archive.
