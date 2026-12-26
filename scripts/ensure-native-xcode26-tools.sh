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
    echo "[Xcode 26 tools] Reusing Intel-capable tools from $developer" >&2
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
    echo "[Xcode 26 tools] Cached native toolchain is ready at $developer" >&2
    printf '%s\n' "$developer"
    exit 0
fi
echo "Xcode $version was expanded, but the cached app does not contain all required x86_64 tools." >&2
exit 69
