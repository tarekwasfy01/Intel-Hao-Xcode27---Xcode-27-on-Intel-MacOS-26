#!/bin/bash
set -u
xcode=${1:-"$HOME/Applications/Xcode-27.2.0.app"}
main="$xcode/Contents/MacOS/Xcode"
if [[ ! -x "$main" ]]; then
    echo "[components] Xcode executable not found: $main" >&2
    exit 2
fi
echo "[components] Xcode: $xcode"
/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$xcode/Contents/Info.plist" 2>/dev/null || true
for executable in "$main" "$xcode/Contents/Developer/usr/bin/xcodebuild"; do
    echo "[components] Signature: $executable"
    if [[ ! -x "$executable" ]]; then
        echo "[components] Executable missing"
        continue
    fi
    signature=$(/usr/bin/codesign -d -vvv --arch x86_64 "$executable" 2>&1 || true)
    printf '%s\n' "$signature" | /usr/bin/grep -E 'CodeDirectory|Signature=|TeamIdentifier=' || true
    entitlements=$(/usr/bin/codesign -d --arch x86_64 --entitlements - --xml "$executable" 2>/dev/null || true)
    if [[ -z "$entitlements" ]]; then
        echo "[components] Could not read the x86_64 entitlement plist."
    elif printf '%s' "$entitlements" | /usr/bin/grep -q 'com.apple.security.cs.disable-library-validation'; then
        echo "[components] DisableLV entitlement is present; inspect its value in the entitlement plist."
    else
        echo "[components] DisableLV entitlement is absent."
    fi
    if printf '%s\n' "$signature" | /usr/bin/grep -q 'TeamIdentifier=not set'; then
        echo "[components] No signing team identity; active library validation does not establish Apple installer authorization."
    fi
done
echo "[components] XcodeSystemResources receipt:"
/usr/sbin/pkgutil --pkg-info com.apple.pkg.XcodeSystemResources 2>&1 || true
echo "[components] A matching receipt does not establish that Xcode's installer XPC connection works."
if [[ "${2:-}" == "--logs" ]]; then
    echo "[components] PackageKit records for this Xcode bundle from /var/log/install.log:"
    /usr/bin/awk -v prefix="($xcode/Contents/" '
        index($0, prefix) && /PackageKit: (Adding client|Removing client|Client not entitled for connection|Client is not permitted to connect)/ {print}
    ' /var/log/install.log | /usr/bin/tail -20
    /usr/bin/log show --last 30m --style compact --predicate \
      '(process == "Xcode" AND eventMessage CONTAINS[c] "DVTFirstLaunchPackageInstaller") OR (process == "system_installd" AND eventMessage CONTAINS[c] "Peer connection was rejected")' \
      2>/dev/null | /usr/bin/tail -30
fi
