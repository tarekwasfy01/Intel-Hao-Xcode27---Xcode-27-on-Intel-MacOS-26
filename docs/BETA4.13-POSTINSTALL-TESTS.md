# Beta 4.13 post-install build tests

For simulator testing, use the [Xcode 26 workaround](SIMULATOR-WORKAROUND.md)
when compatible. These tests cover device and macOS builds.

The installer completed with exit 0 on Intel macOS 26.7.4 (25G424).
The installed Hao library matched the Beta 4 build-tested payload
(`3817ae13f4eb8f572e2909c7b321c9e7e962f153186a0355b21d2c60611b31d5`).
The following local tests used Xcode 27.2, the default Hao asset route,
new DerivedData, disabled code signing, and the explicit trusted-source
Swift plugin sandbox override.

| Project | Configuration | Result |
| --- | --- | --- |
| ChemSplash iOS | Release, generic device | Passed, 243.9 s |
| OceanMapDownloader macOS | Release | Passed, 261.8 s |
| ChemSplash iOS | Debug, generic device | Passed, 189.2 s |
| PyManager iOS | Release, generic device | Timed out at 360 s during storyboard compilation |

The timed-out build was terminated by the test harness. It has no successful
build marker. Simulator boot, code signing and upload were not tested.
These results apply to the maintainer's existing host, not a clean second Mac.
