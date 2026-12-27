#!/bin/bash
# Resolve Xcode 26 host tools from a local install or prepare a user-local
# extracted Xcode 26 from Apple's XIP. Apple payloads stay outside this repo.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/scripts/installer-python.sh"
version=${INTEL_HAO_XCODE26_VERSION:-26.5}
support=${INTEL_HAO_SUPPORT_DIR:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27"}
cache_dir=${INTEL_HAO_XCODE26_CACHE_DIR:-"$support/xcode26-installations"}
archive_dir=${INTEL_HAO_XCODE26_DOWNLOAD_DIR:-"$support/xcode-downloads"}
download=${INTEL_HAO_XCODE26_DOWNLOAD:-YES}

if developer=$(/bin/bash "$root/scripts/find-native-xcode26.sh" 2>/dev/null); then
    echo "[Xcode 26 tools] Checking the native asset tools and their matching private frameworks." >&2
    if /bin/bash "$root/scripts/run-native-xcode26-tool.sh" "$developer" actool --version --output-format xml1 >/dev/null &&
       /bin/bash "$root/scripts/run-native-xcode26-tool.sh" "$developer" ibtool --version --output-format xml1 >/dev/null; then
        echo "[Xcode 26 tools] Reusing functional Intel-capable tools from $developer" >&2
        printf '%s\n' "$developer"
        exit 0
    fi
    echo "[Xcode 26 tools] Existing Intel tools need their Xcode 26 framework overlay; rebuilding it from the bundled Apple package." >&2
    framework_path=$("$root/scripts/prepare-xcode26-private-framework-overlay.sh" "$developer")
    export DEVELOPER_DIR="$developer" DYLD_FRAMEWORK_PATH="$framework_path"
    /usr/bin/arch -x86_64 "$developer/usr/bin/actool" --version --output-format xml1 >/dev/null
    /usr/bin/arch -x86_64 "$developer/usr/bin/ibtool" --version --output-format xml1 >/dev/null
    echo "[Xcode 26 tools] Native asset tools and matching private frameworks are ready." >&2
    printf '%s\n' "$developer"
    exit 0
fi
if [[ "$download" != YES ]]; then
    echo "[Xcode 26 tools] No local Xcode 26 was found and download is disabled." >&2
    exit 69
fi

mkdir -p "$archive_dir" "$cache_dir"
bundled_xcodes="$root/tools/xcodes"
[[ -x "$bundled_xcodes" ]] || bundled_xcodes="$root/installer/tools/xcodes"
if [[ -x "$bundled_xcodes" ]]; then
    xcodes_command=$bundled_xcodes
elif command -v xcodes >/dev/null 2>&1; then
    xcodes_command=$(command -v xcodes)
else
    xcodes_command=$("$root/scripts/fetch-xcodes-cli.sh" "$support/toolchain")
fi

# xcodes 2.2.1 can resolve duplicate Xcode entries to the first one in its
# release cache. Apple currently puts the Apple-Silicon XIP before the
# Universal XIP for the same build. Refresh the list, then retain only the
# x86_64-capable entry for this requested release before asking xcodes to
# download it. This is the same cache-order workaround documented upstream in
# XcodesOrg/xcodes#456, made automatic and limited to the requested version.
xcodes_cache="$HOME/Library/Application Support/com.robotsandpencils.xcodes/available-xcodes.json"
echo "[Xcode 26 tools] Refreshing the xcodes release list and selecting the Universal Intel-capable XIP." >&2
if ! "$xcodes_command" list --architecture universal --no-color >/dev/null 2>&1; then
    echo "[Xcode 26 tools] Release-list refresh failed; checking the existing xcodes cache." >&2
fi
installer_python "$root/scripts/select-xcodes-architecture.py" "$xcodes_cache" "$version" >&2

# If an earlier run expanded the wrong duplicate (Apple-Silicon-only) XIP,
# move that exact version and its XIP out of the active cache. Keep them for
# diagnosis, but do not let the next resume silently reuse the same bad build.
cache_stamp=$(/bin/date -u +%Y%m%dT%H%M%SZ)
quarantine="$cache_dir/arm64-only-$cache_stamp"
for app in "$cache_dir"/Xcode-26*.app "$cache_dir"/Xcode.app; do
    [[ -f "$app/Contents/Info.plist" ]] || continue
    app_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
    [[ "$app_version" == "$version"* ]] || continue
    if ! /usr/bin/lipo "$app/Contents/Developer/usr/bin/ibtoold" -verify_arch x86_64 >/dev/null 2>&1; then
        mkdir -p "$quarantine"
        mv "$app" "$quarantine/$(basename "$app")"
        echo "[Xcode 26 tools] Moved the cached ARM-only Xcode $version app aside: $quarantine" >&2
        for stale in "$archive_dir"/Xcode-"$version"*.xip; do
            [[ -f "$stale" ]] || continue
            mv "$stale" "$quarantine/$(basename "$stale").arm64-only"
            echo "[Xcode 26 tools] Moved the matching ARM-only archive aside: $quarantine/$(basename "$stale").arm64-only" >&2
        done
        rm -f "$archive_dir/install-input-$version.xip"
        break
    fi
done

archive=""
for candidate in "$archive_dir"/Xcode-"$version"*.xip "$HOME/Downloads"/Xcode-"$version"*.xip; do
    [[ -f "$candidate" ]] || continue
    archive=$candidate
    break
done
if [[ -z "$archive" ]]; then
    echo "[Xcode 26 tools] Downloading Xcode $version from Apple Developer Downloads. This is the full XIP, not a byte-range shard." >&2
    if [[ "${INTEL_HAO_NATIVE_APPLE_LOGIN:-NO}" == YES && -f "$root/scripts/xcodes-native-download.py" ]]; then
        installer_python "$root/scripts/xcodes-native-download.py" "$xcodes_command" \
            download "$version" --directory "$archive_dir" --no-color --no-aria2 >&2
    else
        "$xcodes_command" download "$version" --directory "$archive_dir" >&2
    fi
    for candidate in "$archive_dir"/*.xip; do
        [[ -f "$candidate" && "$(basename "$candidate")" == *"$version"* ]] || continue
        archive=$candidate
        break
    done
fi
[[ -n "$archive" && -f "$archive" ]] || { echo "Xcode $version XIP was not found after download." >&2; exit 69; }

# xcodes/macOS validates and expands the XIP. Install into the per-user cache,
# never into /Applications, and preserve the archive for resumable setup.
install_input="$archive_dir/install-input-$version.xip"
if [[ "$archive" != "$install_input" && ! -f "$install_input" ]]; then
    if ! /bin/ln "$archive" "$install_input" 2>/dev/null; then
        /bin/cp -p "$archive" "$install_input"
    fi
fi
archive_bytes=$(/usr/bin/stat -f %z "$archive")
available_kib=$(/bin/df -k "$cache_dir" | /usr/bin/awk 'END { print $4 }')
available_bytes=$((available_kib * 1024))
# XIP expansion needs room for the archive plus the extracted app and working
# files. Use a conservative 3x estimate and keep the downloaded XIP untouched
# when the cache volume is too small; users can free space and resume later.
required_bytes=$((archive_bytes * 3))
if (( available_bytes < required_bytes )); then
    echo "Not enough free space to safely expand Xcode $version: need approximately $((required_bytes / 1024 / 1024 / 1024)) GiB, have $((available_bytes / 1024 / 1024 / 1024)) GiB. The XIP remains cached for resume." >&2
    exit 75
fi
echo "[Xcode 26 tools] Expanding the Apple XIP into the user cache $cache_dir." >&2
"$xcodes_command" install "$version" --path "$install_input" --directory "$cache_dir" --no-superuser >&2

if developer=$(/bin/bash "$root/scripts/find-native-xcode26.sh"); then
    /bin/bash "$root/scripts/run-native-xcode26-tool.sh" "$developer" actool --version --output-format xml1 >/dev/null
    /bin/bash "$root/scripts/run-native-xcode26-tool.sh" "$developer" ibtool --version --output-format xml1 >/dev/null
    echo "[Xcode 26 tools] Cached native toolchain and private framework overlay are ready at $developer" >&2
    printf '%s\n' "$developer"
    exit 0
fi
echo "Xcode $version was expanded, but the cached app does not contain all required x86_64 tools." >&2
exit 69
