# Beta 4.13 build routing

The default CLI build route uses Xcode 27's Hao-translated asset tools.
The Xcode 26 native asset route remains available with
`INTEL_HAO_ASSET_BACKEND=xcode26`. System-wide simulator host replacement
is opt-in through `INTEL_HAO_INSTALL_NATIVE_ASSET_HOST=YES`; it requires
Xcode and Simulator to be closed. The installer leaves the host frameworks
unchanged by default and prepares the matching legacy device profiles.

On the current Intel Mac the ChemSplash generic iOS Debug device build
completed using the installed Hao payload, original assets and a fresh
DerivedData directory. The product contains an arm64 executable and
`Assets.car`. Signing was disabled and the trusted local Swift plugin
sandbox override was enabled for this test. Simulator launch, signing and
other projects are not covered by this result.

See `/private/tmp/hao-historical-chem-ios.log` for the local test log.

The default route also passed a second incremental device build. A fresh
installation on another Mac remains to be verified.
