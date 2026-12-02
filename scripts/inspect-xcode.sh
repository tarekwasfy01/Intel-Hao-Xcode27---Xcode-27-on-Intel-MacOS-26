#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh" 2>/dev/null) || {
    echo "No matching Xcode found; installed candidates:"
    /bin/ls -d /Applications/Xcode*.app 2>/dev/null || true
    exit 2
}

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$xcode/Contents/Info.plist")
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$xcode/Contents/Info.plist")
echo "Xcode: $xcode"
echo "Version/build: $version ($build)"
echo "Main executable architectures: $(/usr/bin/lipo -archs "$xcode/Contents/MacOS/Xcode")"
echo "HaoRuntime:"
ls -lh "$xcode/Contents/MacOS/HaoRuntime" 2>/dev/null || echo "  not present"
echo "Relevant package receipts:"
/usr/sbin/pkgutil --pkgs | /usr/bin/grep -Ei 'XcodeSystemResources|MobileDevice|CoreTypes|pkg\.Xcode' || true
/usr/sbin/pkgutil --pkg-info com.apple.pkg.XcodeSystemResources >/dev/null 2>&1 && echo "  installed: XcodeSystemResources" || echo "  missing: XcodeSystemResources"
/usr/sbin/pkgutil --pkg-info com.apple.pkg.MobileDevice >/dev/null 2>&1 && echo "  installed: MobileDevice" || echo "  missing: MobileDevice"
/usr/sbin/pkgutil --pkg-info com.apple.pkg.MobileDeviceDevelopment >/dev/null 2>&1 && echo "  installed: MobileDeviceDevelopment" || echo "  missing: MobileDeviceDevelopment"
echo "Review paths and identifiers before sharing any output."
