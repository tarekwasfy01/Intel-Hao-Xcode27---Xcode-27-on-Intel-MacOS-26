# Beta 4.10

Beta 4.9 installed Xcode 26.5 device profiles but left out legacy screen
fields when the host CoreSimulator reported a newer schema. PyManager and
ChemSplash iOS Release builds failed in asset thinning with missing main
screen keys and no available simulator runtimes. The macOS OceanMapDownloader
smoke build timed out after 150 seconds.

Beta 4.10 runs the existing backed-up legacy field conversion after installing
the Xcode 26 profiles, then verifies the fields. The normal optional simulator
repair policy remains unchanged. This conversion supports the Xcode 26 asset
fallback; it does not install a simulator runtime or repair simdiskimaged.

The app and PKG passed Developer ID signing, Apple notarization and stapling.
Post-install iOS and macOS builds still need verification. The existing
Beta 4 build-tested Hao runtime remains the payload.

Distribute the Beta 4.10 PKG, app ZIP and SHA-256 file from the same build.
