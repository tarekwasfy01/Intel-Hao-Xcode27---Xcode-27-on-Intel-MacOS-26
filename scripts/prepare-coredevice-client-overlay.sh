#!/bin/bash
# Prepare a local Hao client-only overlay from the user's Xcode resources.
# Never install system frameworks or override CoreSimulator services.
set -euo pipefail
xcode=${1:?Usage: prepare-coredevice-client-overlay.sh Xcode.app [--locate]}
mode=${2:-prepare}
build=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$xcode/Contents/Info.plist")
[[ "$build" =~ ^[A-Za-z0-9._-]+$ ]] || exit 65
client="$xcode/Contents/SharedFrameworks/DVTCoreDeviceCore.framework/Versions/A/DVTCoreDeviceCore"
expected=$(/usr/bin/otool -L "$client" 2>/dev/null |
    /usr/bin/sed -nE '/CoreDevice\.framework/{s/.*current version ([0-9.]+)\).*/\1/p;}' | /usr/bin/head -n 1)
[[ -n "$expected" ]] || { echo "Cannot determine Xcode's CoreDevice version." >&2; exit 69; }
support=${INTEL_HAO_SUPPORT_DIR:-"$HOME/Library/Application Support/Intel-Hao-Xcode27"}
base="$support/framework-overlays"
dest="$base/$build-coredevice"
valid_overlay() {
    local name binary
    [[ -f "$dest/xcode-build" && "$(cat "$dest/xcode-build")" == "$build" ]] || return 1
    for name in CoreDevice CoreDeviceUtilities ROCKit; do
        binary="$dest/Library/Developer/PrivateFrameworks/$name.framework/Versions/A/$name"
        [[ -r "$binary" ]] && /usr/bin/lipo "$binary" -verify_arch arm64e >/dev/null 2>&1 || return 1
    done
    local actual
    actual=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' \
        "$dest/Library/Developer/PrivateFrameworks/CoreDevice.framework/Versions/A/Resources/Info.plist")
    [[ "$expected" == "$actual" || "$expected" == "$actual.0" ]] || return 1
    [[ ! -e "$dest/Library/Developer/PrivateFrameworks/CoreSimulator.framework" ]]
}
if valid_overlay; then printf '%s\n' "$dest"; exit 0; fi
[[ "$mode" != --locate ]] || exit 69
[[ "$mode" == prepare ]] || exit 64
pkg="$xcode/Contents/Resources/Packages/XcodeSystemResources.pkg"
[[ -f "$pkg" ]] || { echo "Xcode System Resources package unavailable." >&2; exit 69; }
mkdir -p "$base"
[[ ! -e "$dest" ]] || { echo "Incomplete overlay exists at $dest; preserving it for inspection." >&2; exit 73; }
lock="$base/.$build-coredevice-lock"
/bin/mkdir "$lock" 2>/dev/null || { echo "CoreDevice preparation is already running." >&2; exit 75; }
stage=$(/usr/bin/mktemp -d "$base/.coredevice.XXXXXX")
trap '/bin/rm -rf -- "$stage"; /bin/rmdir "$lock" 2>/dev/null || true' EXIT
/usr/sbin/pkgutil --expand-full "$pkg" "$stage/expanded" >&2
private="$stage/expanded/Payload/Library/Developer/PrivateFrameworks"
overlay="$stage/overlay"
mkdir -p "$overlay/Library/Developer/PrivateFrameworks"
for name in CoreDevice CoreDeviceUtilities ROCKit; do
    [[ -d "$private/$name.framework" ]] || { echo "Missing $name in Xcode resources." >&2; exit 69; }
    /usr/bin/ditto "$private/$name.framework" "$overlay/Library/Developer/PrivateFrameworks/$name.framework"
    /usr/bin/lipo "$overlay/Library/Developer/PrivateFrameworks/$name.framework/Versions/A/$name" -verify_arch arm64e
done
printf '%s\n' "$build" > "$overlay/xcode-build"
# Publish only a complete overlay. Concurrent preparation must not merge trees.
if ! /bin/mv -n "$overlay" "$dest" || [[ -d "$overlay" ]]; then
    valid_overlay || { echo "Could not publish the CoreDevice overlay." >&2; exit 73; }
fi
valid_overlay || exit 65
printf '%s\n' "$dest"
