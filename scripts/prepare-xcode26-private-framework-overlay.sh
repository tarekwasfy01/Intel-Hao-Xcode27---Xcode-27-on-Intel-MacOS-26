#!/bin/bash
# Extract the Xcode 26 host frameworks into a user-local overlay. Xcode 27's
# system frameworks have newer ABIs, so native Xcode 26 asset tools must load
# the matching framework set without changing /Library or launchd services.
set -euo pipefail

developer_dir=${1:?Usage: prepare-xcode26-private-framework-overlay.sh DEVELOPER_DIR}
app="$(cd "$developer_dir/../.." && pwd)"
package="$app/Contents/Resources/Packages/XcodeSystemResources.pkg"
[[ -f "$package" ]] || { echo "Missing Xcode 26 system resources package: $package" >&2; exit 69; }
support=${INTEL_HAO_SUPPORT_DIR:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27"}
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist" 2>/dev/null || echo unknown)
cache="$support/xcode26-private-frameworks/$build"
payload="$cache/Payload/Library/Developer/PrivateFrameworks"

framework_path_for() {
    local directory=$1 paths
    paths=$(/usr/bin/find "$directory" -type d -path '*/Versions/A/Frameworks' -print | /usr/bin/sort | /usr/bin/paste -sd: -)
    printf '%s\n' "${paths:+$paths:}$directory"
}

valid_overlay() {
    local name path
    for name in CoreSimulator CoreDevice DVTDownloads ROCKit; do
        path="$payload/$name.framework/Versions/A/$name"
        [[ -f "$path" ]] && /usr/bin/lipo "$path" -verify_arch x86_64 >/dev/null 2>&1 || return 1
    done
    path="$payload/CoreSimulator.framework/Versions/A/Frameworks/CoreSimDeviceIO.framework/Versions/A/CoreSimDeviceIO"
    [[ -f "$path" ]] && /usr/bin/lipo "$path" -verify_arch x86_64 >/dev/null 2>&1 || return 1
    path="$payload/CoreDevice.framework/Versions/A/Frameworks/DTRemoteServices.framework/Versions/A/DTRemoteServices"
    [[ -f "$path" ]] && /usr/bin/lipo "$path" -verify_arch x86_64 >/dev/null 2>&1 || return 1
}

if ! valid_overlay; then
    mkdir -p "$(dirname "$cache")"
    staging="$cache.partial.$$"
    /bin/rm -rf "$staging"
    trap '/bin/rm -rf "$staging"' EXIT
    /usr/sbin/pkgutil --expand-full "$package" "$staging"
    payload="$staging/Payload/Library/Developer/PrivateFrameworks"
    valid_overlay || { echo "Xcode 26 system resources do not contain the required Intel frameworks." >&2; exit 69; }
    /bin/rm -rf "$cache"
    /bin/mv "$staging" "$cache"
    trap - EXIT
    payload="$cache/Payload/Library/Developer/PrivateFrameworks"
fi

# CoreSimulator and CoreDevice contain nested private frameworks. Include each
# Frameworks directory before the top-level private framework directory so
# dyld resolves absolute versioned install names to this matching set.
framework_path_for "$payload"
