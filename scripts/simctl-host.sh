#!/bin/bash
# Run the installed Intel CoreSimulator client with its matching Xcode 26
# developer directory. This does not change Xcode 27 or system frameworks.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
dev=${INTEL_HAO_SIMULATOR_DEVELOPER_DIR:-}
if [[ -z "$dev" ]]; then
    dev=$(/bin/bash "$root/scripts/find-native-xcode26.sh") || {
        echo "No local Intel-capable Xcode 26 was found." >&2
        exit 69
    }
fi
binary=/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/bin/simctl
[[ -x "$binary" ]] && /usr/bin/lipo "$binary" -verify_arch x86_64 >/dev/null 2>&1 || {
    echo "The installed host simctl has no x86_64 executable." >&2
    exit 69
}
[[ -d "$dev/Platforms" ]] || { echo "Invalid simulator developer directory: $dev" >&2; exit 64; }
unset DYLD_INSERT_LIBRARIES DYLD_VERSIONED_FRAMEWORK_PATH DYLD_FRAMEWORK_PATH DYLD_LIBRARY_PATH
unset HAO_GUEST_ROOT HAO_GUEST_FRAMEWORK_ROOT HAO_NATIVE_XCODE_DEVELOPER_DIR HAO_NATIVE_ASSET_DEVELOPER_DIR
export DEVELOPER_DIR="$dev"
exec /usr/bin/arch -x86_64 "$binary" "$@"
