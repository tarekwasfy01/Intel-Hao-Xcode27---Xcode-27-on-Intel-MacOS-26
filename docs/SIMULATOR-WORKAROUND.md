# Recommended Simulator workaround

For simulator testing, use a separate, Intel-capable **Xcode 26** installation
and its matching iOS Simulator runtime. Keep Xcode 27 via Hao for device-SDK
builds. Xcode 27's Components download can remain at Preparing or report a
runtime as unavailable on Intel hosts.

## Workflow

1. Install an Intel-capable Xcode 26 release from Apple alongside Xcode 27.
2. Open Xcode 26 and use Settings → Components to install a compatible iOS
   Simulator runtime. Use the universal variant if offered.
3. Open Simulator from that Xcode's Developer/Applications directory.
4. Build and run the app with Xcode 26 if its source and deployment target are
   compatible with the older SDK. For iOS 27-only APIs, use a physical device
   or a compatible Apple silicon Mac for simulator testing.
5. Use Xcode 27 via Hao for iOS 27 device builds and archives.

For command-line inspection without changing the global Xcode selection:

```bash
DEVELOPER_DIR="/Applications/Xcode-26.5.0.app/Contents/Developer" \
  /usr/bin/xcrun simctl list runtimes
```

Adjust the path to your actual Xcode 26 installation. Xcode 26 and its
simulator require compatible Intel host services. If discovery or boot fails,
check that the Xcode 26 runtime and host components are installed and usable.
System-wide CoreSimulator changes can affect other Xcode installations.

An iOS 26 runtime cannot provide iOS 27 simulator behavior. Xcode 27 may mark
an older runtime unavailable even when Xcode 26 can use it. A successful
device build does not require a booted simulator.

The optional Hao/Xcode 27 simulator experiments are documented separately in
[Simulator fallback ideas](SIMULATOR-FALLBACK-IDEAS.md). Direct Xcode 27
Settings integration and simulator boot remain unverified.
