#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
home=${HOME:?HOME is not set}
expected_xcode_version=${XCODE_VERSION:-27.2}
case "$expected_xcode_version" in *.0) expected_xcode_version=${expected_xcode_version%.0} ;; esac
work="$home/Library/Application Support/Intel-Hao-Xcode27"
mkdir -p "$work"
state="$work/install-state"
lock="$work/.installer-running"
if ! mkdir "$lock" 2>/dev/null; then
    old_pid=$(cat "$lock/pid" 2>/dev/null || true)
    if [[ "$old_pid" =~ ^[0-9]+$ ]] && kill -0 "$old_pid" 2>/dev/null; then
        echo "Another installer run appears active (PID $old_pid). Wait for it to finish before continuing." >&2
        exit 75
    fi
    lock_mtime=$(/usr/bin/stat -f %m "$lock" 2>/dev/null || echo 0)
    now=$(date +%s)
    if [[ -z "$old_pid" && "$lock_mtime" =~ ^[0-9]+$ ]] && (( now - lock_mtime < 60 )); then
        echo "Another installer is initializing its lock. Retry in a few seconds." >&2
        exit 75
    fi
    echo "Removing stale installer lock from an interrupted run."
    rm -rf "$lock"
    mkdir "$lock" || { echo "Could not acquire installer lock: $lock" >&2; exit 75; }
fi
printf '%s\n' "$$" > "$lock/pid"
trap 'rm -f "$lock/pid"; rmdir "$lock" 2>/dev/null || true' EXIT
record_phase() {
    local phase=$1
    local tmp="$state.tmp"
    printf 'phase=%s\ntime=%s\n' "$phase" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" > "$tmp"
    mv -f "$tmp" "$state"
    echo "[checkpoint] $phase"
}
"$root/scripts/check-host.sh"

record_phase host-validated
xcode=""
# Keep the exact bundle that completed embedding. This lets a rerun resume at
# launcher installation instead of feeding the already-modified app to Hao.
if [[ -f "$work/embedded-xcode-path" ]]; then
    candidate=$(/usr/bin/sed -n '1p' "$work/embedded-xcode-path")
    embedded_build=$(/usr/bin/sed -n '2p' "$work/embedded-xcode-path")
    candidate_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$candidate/Contents/Info.plist" 2>/dev/null || true)
    candidate_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$candidate/Contents/Info.plist" 2>/dev/null || true)
    if [[ "$candidate_version" == "$expected_xcode_version" && -n "$embedded_build" && "$candidate_build" == "$embedded_build" && \
          -x "$candidate/Contents/MacOS/Xcode" && -d "$candidate/Contents/MacOS/HaoRuntime" ]]; then
        xcode=$candidate
        echo "Resuming with the previously embedded Xcode bundle: $xcode"
    fi
fi
if [[ -z "$xcode" ]]; then
    xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh" 2>/dev/null) || {
        "$root/scripts/download-xcode.sh" >/dev/null
        xcode=$(XCODE_VERSION=${XCODE_VERSION:-27.2} "$root/scripts/find-xcode.sh")
    }
fi
record_phase xcode-source-ready
embedded="$root/prebuilt-hao.tar.gz"
if [[ -f "$embedded" ]]; then
    prebuilt=$("$root/scripts/fetch-prebuilt-hao.sh" "$root/releases/prebuilt-tahoe.json" "$work/prebuilt-hao" "$embedded")
else
    prebuilt=$("$root/scripts/fetch-prebuilt-hao.sh" "$root/releases/prebuilt-tahoe.json" "$work/prebuilt-hao")
fi
record_phase hao-payload-ready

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
record_phase guest-cache-ready

cat <<EOF
This prototype will modify Xcode in place, install a launcher in /Applications,
and hide the original Xcode bundle. It does not create a full Xcode backup;
system simulator frameworks replaced for Intel are kept in a small dated backup.
Xcode: $xcode

Continue only if this exact Xcode/Tahoe build has a published Hao release.
EOF
[[ "${INTEL_HAO_CONFIRM_INSTALL:-}" == "YES" ]] || {
    echo "Set INTEL_HAO_CONFIRM_INSTALL=YES after reviewing the plan." >&2
    exit 64
}

# Embed Hao into the Xcode bundle only. Simulator-runtime download and
# installation are separate from this Xcode-only one-click setup.
if [[ ! -d "$xcode/Contents/MacOS/HaoRuntime" ]]; then
    sudo "$root/scripts/embed-xcode.sh" "$xcode" "$prebuilt"
    tmp="$work/embedded-xcode-path.tmp"
    embedded_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$xcode/Contents/Info.plist")
    printf '%s\n%s\n' "$xcode" "$embedded_build" > "$tmp"
    mv -f "$tmp" "$work/embedded-xcode-path"
    record_phase xcode-embedded
else
    echo "Hao runtime is already present; skipping destructive Xcode embedding."
fi
# Xcode can rediscover optional platform plug-ins despite
# DVT_PLUG_INS_TO_IGNORE. Preserve affected platforms outside Xcode; this is
# idempotent and safe to repeat after an interrupted launcher build.
"$root/scripts/disable-unsupported-platforms.sh" "$xcode" "$work/disabled-platforms"
record_phase platforms-prepared
launcher="$work/Xcode 27 via Hao.app"
GUEST_ROOT_PATH="$guest_root_path" "$root/scripts/build-launcher.sh" "$xcode" "$launcher" >/dev/null
record_phase launcher-built

dest='/Applications/Xcode 27 via Hao.app'
sudo ditto "$launcher" "$dest"
"$root/scripts/cleanup-obsolete-launchers.sh" "$dest"
codesign --verify --strict "$dest"
# Xcode must finish its own requested component installation first. The
# public one-click flow must not depend on a locally installed Xcode 26 app or
# substitute Apple system frameworks from another Xcode release. Universal
# simulator downloads are requested separately through xcodebuild-hao.sh.
system_resources_version=$(/usr/sbin/pkgutil --pkg-info com.apple.pkg.XcodeSystemResources 2>/dev/null | /usr/bin/awk -F': ' '/^version:/ {print $2}')
case "$system_resources_version" in
    27.2.0*)
        echo "Xcode 27 System Resources are installed. No Xcode 26 app or framework payload is required by this installer."
        echo "Universal simulator download remains separate; see docs/INSTALLER-FLOW.md for the Hao xcodebuild route and current host limitation."
        ;;
    *)
        echo "Xcode 27 system components are not complete yet; finish them in Xcode before proceeding."
        ;;
esac
lsregister='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
if ! "$lsregister" -f "$dest"; then
    echo "Warning: Launch Services could not scan $dest; continuing with the on-demand launchd path." >&2
fi
sudo chflags hidden "$xcode"
echo "Launcher installed and registered: $dest"
echo "Original Xcode hidden (not deleted): $xcode"
LAUNCHER_APP_PATH="$dest" "$root/scripts/launch-xcode.sh"
record_phase complete

