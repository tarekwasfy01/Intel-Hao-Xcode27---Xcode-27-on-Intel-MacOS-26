#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/scripts/installer-python.sh"
source "$root/scripts/swift-host-environment.sh"
xcode=${XCODE_APP_PATH:-/Applications/Xcode-27.2.0.app}
guest="$xcode/Contents/Developer"
[[ "${1:-}" == build ]] || {
    echo "Usage: swiftpm-hao.sh build [SwiftPM build options]" >&2
    exit 64
}
hao_configure_swift_host "$guest" || {
    echo "A native Intel SwiftPM is required for this compatibility path." >&2
    exit 69
}
native="$INTEL_HAO_MANIFEST_DEVELOPER_DIR"
native_swift="$native/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
[[ -x "$native_swift" ]] || native_swift="$native/usr/bin/swift"
guest_swiftc="$guest/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
sdk="$guest/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
[[ -x "$native_swift" && -x "$guest_swiftc" && -d "$sdk" ]] || {
    echo "SwiftPM or the selected Xcode SDK is missing." >&2; exit 69;
}
# Default to macOS on Intel. Explicit SDK/triple options remain the caller's choice.
has_sdk=NO
has_triple=NO
triple=
package_path="$PWD"
previous=
for arg in "$@"; do
    if [[ "$previous" == --package-path ]]; then package_path="$arg"; fi
    if [[ "$previous" == --triple ]]; then triple="$arg"; fi
    case "$arg" in
        --sdk|--sdk=*) has_sdk=YES ;;
        --triple) has_triple=YES ;;
        --triple=*) has_triple=YES; triple="${arg#*=}" ;;
        --package-path=*) package_path="${arg#*=}" ;;
    esac
    previous="$arg"
done
args=("$@")
[[ "$has_sdk" == YES ]] || args+=(--sdk "$sdk")
if [[ "$has_triple" != YES ]]; then
    [[ "$has_sdk" == NO ]] || {
        echo "Pass --triple with an explicit SDK to select its target architecture." >&2; exit 64;
    }
    triple=x86_64-apple-macosx26.0
    args+=(--triple "$triple")
fi
if [[ "$has_sdk" == NO && "$triple" != *-apple-macosx* ]]; then
    echo "Pass --sdk together with a non-macOS target triple." >&2; exit 64
fi
cache="$package_path/.build/hao-host-module-cache"
mkdir -p "$cache"
export SWIFT_MODULECACHE_PATH=${SWIFT_MODULECACHE_PATH:-"$cache"}
export CLANG_MODULE_CACHE_PATH=${CLANG_MODULE_CACHE_PATH:-"$cache"}
launcher=${HAO_LAUNCHER_APP_PATH:-'/Applications/Xcode 27 via Hao.app'}
if [[ -z "${HAO_GUEST_ROOT:-}" && -f "$launcher/Contents/Resources/GuestRootPath.txt" ]]; then
    IFS= read -r HAO_GUEST_ROOT < "$launcher/Contents/Resources/GuestRootPath.txt"
    export HAO_GUEST_ROOT
fi
export DEVELOPER_DIR="$native"
export SWIFT_EXEC="$guest_swiftc"
echo "[Hao SwiftPM] Native SwiftPM and manifest host; Xcode compiler and SDK for targets." >&2
exec "$native_swift" "${args[@]}"
