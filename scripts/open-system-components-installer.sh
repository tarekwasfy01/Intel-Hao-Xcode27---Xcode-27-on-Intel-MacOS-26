#!/bin/bash
set -euo pipefail

marker="$HOME/Library/Application Support/Intel-Hao-Xcode27/embedded-xcode-path"
if [[ ! -r "$marker" ]]; then
    echo "[components] Run Install / Resume to register the embedded Xcode bundle." >&2
    exit 66
fi
xcode=$(/usr/bin/sed -n '1p' "$marker")
recorded_build=$(/usr/bin/sed -n '2p' "$marker")
plist="$xcode/Contents/Info.plist"
if [[ "$xcode" != /*.app || ! -d "$xcode/Contents/MacOS/HaoRuntime" ]]; then
    echo "[components] The registered Hao Xcode bundle is missing." >&2
    exit 66
fi
identifier=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")
if [[ "$identifier" != com.apple.dt.Xcode || "$version" != 27.* || "$build" != "$recorded_build" ]]; then
    echo "[components] The registered bundle is no longer the installed Xcode 27 build." >&2
    exit 65
fi
package="$xcode/Contents/Resources/Packages/XcodeSystemResources.pkg"
if [[ ! -f "$package" || -L "$package" ]]; then
    echo "[components] The bundled System Resources package is missing." >&2
    exit 66
fi
echo "[components] Verifying the bundled Xcode System Resources package."
if ! signature=$(LC_ALL=C /usr/sbin/pkgutil --check-signature "$package" 2>&1); then
    printf '%s\n' "$signature" >&2
    echo "[components] macOS could not verify the package signature. Installer was not opened." >&2
    exit 65
fi
if ! printf '%s\n' "$signature" | /usr/bin/grep -Eq '^[[:space:]]*Status: signed Apple Software[[:space:]]*$'; then
    echo "[components] macOS did not identify this package as signed Apple Software." >&2
    exit 65
fi
echo "[components] macOS verified the Apple Software signature."
/usr/bin/open -b com.apple.installer "$package"
echo "[components] Requested the macOS Installer window. Review and approve the installation there."
