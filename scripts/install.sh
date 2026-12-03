#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
home=${HOME:?HOME is not set}
work="$home/Library/Application Support/Intel-Hao-Xcode27"
mkdir -p "$work"
"$root/scripts/check-host.sh"

xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh" 2>/dev/null) || {
    "$root/scripts/download-xcode.sh" >/dev/null
    xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh")
}
embedded="$root/prebuilt-hao.tar.gz"
if [[ -f "$embedded" ]]; then
    prebuilt=$("$root/scripts/fetch-prebuilt-hao.sh" "$root/releases/prebuilt-tahoe.json" "$work/prebuilt-hao" "$embedded")
else
    prebuilt=$("$root/scripts/fetch-prebuilt-hao.sh" "$root/releases/prebuilt-tahoe.json" "$work/prebuilt-hao")
fi

# The translated Xcode 27 frameworks need ARM64 system libraries from a guest
# cache. Resolve and validate this persistent user-owned root before modifying
# the Xcode bundle, so a missing /private/tmp cache cannot produce a broken app.
guest_root_path=${GUEST_ROOT_PATH:-}
ipsw_tool=${INTEL_HAO_IPSW:-"$root/tools/ipsw"}
[[ -x "$ipsw_tool" ]] || ipsw_tool="$root/installer/tools/ipsw"
if [[ -z "$guest_root_path" ]]; then
    sysroot=${MACLATOR_SYSROOT:-}
    if [[ -z "$sysroot" && -d "$home/maclatorsysroot" ]]; then sysroot="$home/maclatorsysroot"; fi
    if [[ -z "$sysroot" && -d "$home/maclator-sysroot" ]]; then sysroot="$home/maclator-sysroot"; fi
    if [[ -n "$sysroot" ]]; then
        cache=$(find "$sysroot" -type f -name dyld_shared_cache_arm64e -print -quit 2>/dev/null || true)
        if [[ -n "$cache" ]]; then
            guest_root_path=$("$root/scripts/prepare-hao-guest-root.sh" "$(dirname "$cache")" "$work/guest-root")
        fi
    fi
fi
if [[ -z "$guest_root_path" && -x "$ipsw_tool" ]]; then
    INTEL_HAO_IPSW="$ipsw_tool" "$root/scripts/fetch-guest-cache.sh" "$root/releases/prebuilt-tahoe.json" "$work/guest-cache"
    guest_root_path=$("$root/scripts/prepare-hao-guest-root.sh" "$work/guest-cache" "$work/guest-root")
fi
guest_cache="$guest_root_path/System/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e"
[[ -n "$guest_root_path" && -r "$guest_cache" ]] || {
    echo "A persistent arm64e guest sysroot is required. Set GUEST_ROOT_PATH or MACLATOR_SYSROOT; refusing to modify Xcode." >&2
    exit 69
}
INTEL_HAO_IPSW="$ipsw_tool" "$root/scripts/validate-guest-cache.sh" "$guest_cache" "$root/releases/prebuilt-tahoe.json"
guest_root_path=$(cd "$guest_root_path" && pwd -P)

cat <<EOF
This prototype will modify Xcode in place, install a launcher in /Applications,
and hide the original Xcode bundle. It does not create an Xcode backup.
Xcode: $xcode

Continue only if this exact Xcode/Tahoe build has a published Hao release.
EOF
[[ "${INTEL_HAO_CONFIRM_INSTALL:-}" == "YES" ]] || {
    echo "Set INTEL_HAO_CONFIRM_INSTALL=YES after reviewing the plan." >&2
    exit 64
}

sudo "$root/scripts/embed-xcode.sh" "$xcode" "$prebuilt"
# Xcode can rediscover optional platform plug-ins despite
# DVT_PLUG_INS_TO_IGNORE. Preserve the affected XROS and WatchOS device
# platforms outside Xcode so this is reversible; simulator platforms remain.
"$root/scripts/disable-unsupported-platforms.sh" "$xcode" "$work/disabled-platforms"
launcher="$work/Xcode 27 via Hao.app"
GUEST_ROOT_PATH="$guest_root_path" "$root/scripts/build-launcher.sh" "$xcode" "$launcher" >/dev/null

dest='/Applications/Xcode 27 via Hao.app'
sudo ditto "$launcher" "$dest"
codesign --verify --strict "$dest"
"$root/scripts/enable-layout-cycle-detection.sh"
lsregister='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
"$lsregister" -f "$dest"
sudo chflags hidden "$xcode"
echo "Launcher installed and registered: $dest"
echo "Original Xcode hidden (not deleted): $xcode"
open -n -a "$dest"

