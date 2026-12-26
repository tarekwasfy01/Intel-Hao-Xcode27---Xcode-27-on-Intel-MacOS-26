#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/installer-python.sh"

root="$(cd "$(dirname "$0")/.." && pwd)"
manifest=${INTEL_HAO_RELEASE_MANIFEST:-"$root/releases/prebuilt-tahoe.json"}
force_download_only=NO
if [[ "${1:-}" == "--force-download-only" ]]; then
    force_download_only=YES
    shift
fi
[[ "$#" -eq 0 ]] || { echo "Usage: $0 [--force-download-only]" >&2; exit 64; }
version=${XCODE_VERSION:-27.2}
case "$version" in
    *.0) expected_version=${version%.0} ;;
    *) expected_version=$version ;;
esac
read -r release_xcode_version expected_build < <(installer_python - "$manifest" <<'PY'
import json, sys
x=json.load(open(sys.argv[1])).get('xcode', {})
print(x.get('version', ''), x.get('build', ''))
PY
)
work="${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27"
archive_dir="$work/xcode-downloads"
plan_only=${INTEL_HAO_DOWNLOAD_PLAN_ONLY:-NO}
if [[ "$plan_only" != "YES" ]]; then mkdir -p "$archive_dir"; fi

# When the official Xcode XIP is already cached, its install path is the
# provenance for the same-version Xcode bundle. Avoid rescanning every nested
# code object on each resume; the installer still checks the requested version,
# build, Apple Team ID, and absence of an embedded Hao runtime.
if [[ "$force_download_only" != "YES" ]]; then
    for cached_xip in "$archive_dir"/Xcode-"$expected_version"*.xip; do
        if [[ -f "$cached_xip" ]]; then
            export INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE=YES
            break
        fi
    done
fi

if [[ "$force_download_only" != "YES" ]] && XCODE_VERSION="$expected_version" XCODE_BUILD="$expected_build" "$root/scripts/find-xcode.sh" >/dev/null 2>&1; then
    XCODE_VERSION="$expected_version" XCODE_BUILD="$expected_build" "$root/scripts/find-xcode.sh"
    exit 0
fi

bundled_xcodes="$root/tools/xcodes"
[[ -x "$bundled_xcodes" ]] || bundled_xcodes="$root/installer/tools/xcodes"
if [[ -x "$bundled_xcodes" ]]; then
    xcodes_command="$bundled_xcodes"
    expected=$(installer_python - "$root/releases/tools-lock.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['xcodes']['executable_sha256'])
PY
)
    actual=$(/usr/bin/shasum -a 256 "$xcodes_command" | /usr/bin/awk '{print $1}')
    [[ "$actual" == "$expected" ]] || { echo "Bundled xcodes checksum mismatch." >&2; exit 65; }
elif command -v xcodes >/dev/null 2>&1; then
    xcodes_command=$(command -v xcodes)
else
    if [[ "$plan_only" == "YES" ]]; then
        echo "No bundled or installed xcodes helper is available; read-only plan will not download one." >&2
        exit 69
    fi
    xcodes_command=$("$root/scripts/fetch-xcodes-cli.sh" "$work/toolchain")
fi

download_archive() {
    local url direct_temp response
    if [[ "$expected_build" == "25400.63.5" && "$expected_version" == "27.2" ]]; then
        url='https://download.developer.apple.com/Developer_Tools/Xcode_27.2/Xcode_27.2.xip'
        direct_temp="$archive_dir/.apple-xcode-27.2.$$.part"
        echo "[xcode-download] connecting to the direct Apple XIP URL."
        if response=$(/usr/bin/curl --proto '=https' --connect-timeout 12 --speed-limit 1024 --speed-time 90 \
                --fail --progress-bar --output "$direct_temp" --write-out '%{http_code}' "$url") &&
           [[ "$response" == "200" && "$(/usr/bin/head -c 4 "$direct_temp")" == "xar!" ]]; then
            /bin/mv -f "$direct_temp" "$archive_dir/Xcode-27.2.0+27B52.xip"
            return 0
        fi
        /bin/rm -f "$direct_temp"
        echo "[xcode-download] Apple requires an authenticated download or the direct connection failed. Trying the Apple Account session."
    fi
    if [[ "${INTEL_HAO_NATIVE_APPLE_LOGIN:-NO}" == "YES" ]]; then
        installer_python "$root/scripts/xcodes-native-download.py" "$xcodes_command" \
            download "$expected_version" --directory "$archive_dir" --no-color --no-aria2
    else
        "$xcodes_command" download "$expected_version" --directory "$archive_dir"
    fi
}

if [[ "$force_download_only" == "YES" ]]; then
    mkdir -p "$archive_dir"
    cache_dir="$archive_dir"
    archive_dir=$(/usr/bin/mktemp -d "$cache_dir/.fresh-xip.XXXXXX")
    trap '/bin/rm -rf "$archive_dir"' EXIT
    echo "[xcode-download] connecting to Apple for a fresh download. The existing XIP stays available until this attempt succeeds."
    download_archive
    archive=""
    for candidate in "$archive_dir"/*.xip; do
        [[ -f "$candidate" ]] || continue
        [[ "$(basename "$candidate")" == *"$expected_version"* ]] || continue
        archive="$candidate"
        break
    done
    [[ -n "$archive" ]] || { echo "The Apple download finished without leaving an Xcode $expected_version XIP." >&2; exit 69; }
    /bin/mv -f "$archive" "$cache_dir/"
    echo "[xcode-download] archive-ready: $cache_dir/$(basename "$archive")"
    exit 0
fi

archive=""
for candidate in "$archive_dir"/Xcode*.xip "$HOME/Downloads"/Xcode*.xip; do
    [[ -f "$candidate" ]] || continue
    [[ "$(basename "$candidate")" == *"$expected_version"* ]] || continue
    archive="$candidate"
    break
done

if [[ -z "$archive" ]]; then
    if [[ "$plan_only" == "YES" ]]; then
        echo "[download-plan] No completed Xcode $expected_version XIP is cached. The installer will use the bundled xcodes helper and Apple's interactive authentication to download it."
        echo "[download-plan] xcodes/macOS will verify the completed XIP before expansion; no download or Xcode change occurred during this plan."
        exit 0
    fi
    mkdir -p "$archive_dir"
    echo "Downloading Xcode $expected_version through official xcodes. Completed XIPs are retained under: $archive_dir"
    echo "If this network transfer is interrupted, rerun the installer; xcodes may need to restart an incomplete XIP transfer."
    echo "[xcode-download] connecting to Apple Developer Downloads."
    download_archive
    for candidate in "$archive_dir"/*.xip; do
        [[ -f "$candidate" ]] || continue
        [[ "$(basename "$candidate")" == *"$expected_version"* ]] || continue
        archive="$candidate"
        break
    done
fi
[[ -n "$archive" && -f "$archive" ]] || {
    echo "xcodes completed without leaving a discoverable XIP archive." >&2
    exit 69
}

if [[ "$plan_only" == "YES" ]]; then
    archive_size=$(/usr/bin/stat -f %z "$archive")
    echo "[download-plan] Reusing completed Xcode XIP: $archive ($archive_size bytes)"
    echo "[download-plan] Cache lookup only; this plan did not verify the XIP signature. xcodes/macOS will verify it before expansion."
    exit 0
fi

# Keep a durable copy/link in Application Support so a later installer run
# does not need to fetch Xcode again, even if it originally landed in Downloads.
cached_archive="$archive_dir/$(basename "$archive")"
if [[ "$archive" != "$cached_archive" && ! -f "$cached_archive" ]]; then
    if ! ln "$archive" "$cached_archive" 2>/dev/null; then cp "$archive" "$cached_archive"; fi
fi
if [[ -f "$cached_archive" ]]; then archive="$cached_archive"; fi
archive_bytes=$(/usr/bin/stat -f %z "$archive")
echo "[xcode-download] archive-ready ($archive_bytes bytes): $archive"
# xcodes may move its input archive to Trash after installation. Feed it a
# second hard link when possible so the verified download stays reusable.
install_input="$archive_dir/install-input-$expected_version.xip"
rm -f "$install_input"
if ! ln "$archive" "$install_input" 2>/dev/null; then
    cp "$archive" "$install_input"
fi

# xcodes refuses to install a release whose version is already present. The
# existing same-version bundle may be the ad-hoc Hao experiment. After the
# fresh XIP has been cached, remove only that invalid-signature match; the
# user chose a reinstall without keeping a second full-size Xcode copy.
reuse_apple_xip_candidate=""
# Only the named destination is eligible for replacement. Never touch the
# generic Xcode.app, which can contain an independent native toolchain.
for candidate in "/Applications/Xcode-${expected_version}.0.app" "/Applications/Xcode-${expected_version}.app"                  "$HOME/Applications/Xcode-${expected_version}.0.app" "$HOME/Applications/Xcode-${expected_version}.app"; do
    [[ -d "$candidate" ]] || continue
    main="$candidate/Contents/MacOS/Xcode"
    signature=$(codesign -d -vvv --arch arm64 "$main" 2>&1 || true)
    if [[ "${INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE:-NO}" == YES ]] &&        printf '%s\n' "$signature" | grep -q '^TeamIdentifier=59GAB85EFG$' &&        [[ ! -d "$candidate/Contents/MacOS/HaoRuntime" ]]; then
        echo "Reusing the Apple Xcode bundle at $candidate."
        reuse_apple_xip_candidate="$candidate"
        break
    fi
    echo "The named Xcode destination needs restoration from the cached XIP: $candidate"
    case "$candidate" in
        /Applications/*) sudo /bin/rm -rf "$candidate" ;;
        *) /bin/rm -rf "$candidate" ;;
    esac
    [[ ! -e "$candidate" ]] || { echo "Could not clear the Xcode destination." >&2; exit 77; }
done

if [[ -n "$reuse_apple_xip_candidate" ]]; then
    INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE=YES XCODE_VERSION="$expected_version" XCODE_BUILD="$expected_build" \
        "$root/scripts/find-xcode.sh"
    exit 0
fi

echo "[xcode-install] expanding the local XIP. macOS verifies it before extraction; this may take several minutes."
echo "Skipping xcodes' privileged first-launch setup; Xcode can present its own license and component setup on first open."
"$xcodes_command" install "$expected_version" --path "$install_input" --directory /Applications --no-superuser
echo "[xcode-install] checking the installed Xcode version and build."
INTEL_HAO_ALLOW_APPLE_XIP_TRUST_UNAVAILABLE=YES XCODE_VERSION="$expected_version" XCODE_BUILD="$expected_build" \
    "$root/scripts/find-xcode.sh"
