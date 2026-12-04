#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version=${XCODE_VERSION:-27.2}
case "$version" in
    *.0) expected_version=${version%.0} ;;
    *) expected_version=$version ;;
esac
work="${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27"
archive_dir="$work/xcode-downloads"
mkdir -p "$archive_dir"

if XCODE_VERSION="$expected_version" "$root/scripts/find-xcode.sh" >/dev/null 2>&1; then
    XCODE_VERSION="$expected_version" "$root/scripts/find-xcode.sh"
    exit 0
fi

bundled_xcodes="$root/tools/xcodes"
[[ -x "$bundled_xcodes" ]] || bundled_xcodes="$root/installer/tools/xcodes"
if [[ -x "$bundled_xcodes" ]]; then
    xcodes_command="$bundled_xcodes"
    expected=$(/usr/bin/python3 - "$root/releases/tools-lock.json" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['xcodes']['executable_sha256'])
PY
)
    actual=$(/usr/bin/shasum -a 256 "$xcodes_command" | /usr/bin/awk '{print $1}')
    [[ "$actual" == "$expected" ]] || { echo "Bundled xcodes checksum mismatch." >&2; exit 65; }
elif command -v xcodes >/dev/null 2>&1; then
    xcodes_command=$(command -v xcodes)
else
    xcodes_command=$("$root/scripts/fetch-xcodes-cli.sh" "$work/toolchain")
fi

archive=""
for candidate in "$archive_dir"/*.xip "$HOME/Downloads"/*.xip; do
    [[ -f "$candidate" ]] || continue
    [[ "$(basename "$candidate")" == *"$expected_version"* ]] || continue
    archive="$candidate"
    break
done

if [[ -z "$archive" ]]; then
    echo "Downloading Xcode $expected_version through official xcodes. Completed XIPs are retained under: $archive_dir"
    echo "If this network transfer is interrupted, rerun the installer; xcodes may need to restart an incomplete XIP transfer."
    "$xcodes_command" download "$expected_version" --directory "$archive_dir"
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

# Keep a durable copy/link in Application Support so a later installer run
# does not need to fetch Xcode again, even if it originally landed in Downloads.
cached_archive="$archive_dir/$(basename "$archive")"
if [[ "$archive" != "$cached_archive" && ! -f "$cached_archive" ]]; then
    if ! ln "$archive" "$cached_archive" 2>/dev/null; then cp "$archive" "$cached_archive"; fi
fi
if [[ -f "$cached_archive" ]]; then archive="$cached_archive"; fi
echo "Using cached Xcode archive: $archive"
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
for candidate in "/Applications/Xcode-27.2"*.app "$HOME/Applications/Xcode-27.2"*.app "/Applications/Xcode.app" "$HOME/Applications/Xcode.app"; do
    [[ -d "$candidate" ]] || continue
    installed_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$candidate/Contents/Info.plist" 2>/dev/null || true)
    [[ "$installed_version" == "$expected_version" ]] || continue
    main="$candidate/Contents/MacOS/Xcode"
    signature=$(codesign -d -vvv --arch arm64 "$main" 2>&1 || true)
    if printf '%s\n' "$signature" | grep -q '^Authority=Apple Mac OS Application Signing$' && \
       printf '%s\n' "$signature" | grep -q '^TeamIdentifier=59GAB85EFG$' && \
       codesign --verify --strict --arch arm64 "$main" >/dev/null 2>&1 && \
       codesign --verify --deep --strict "$candidate" >/dev/null 2>&1; then
        continue
    fi
    # Never infer that a signed Apple app is modified just because this
    # machine cannot currently validate Apple's trust chain (for example,
    # CSSMERR_TP_NOT_TRUSTED). Reinstalling must not delete the only fresh
    # Xcode bundle on that evidence alone.
    if printf '%s\n' "$signature" | grep -q '^TeamIdentifier=59GAB85EFG$'; then
        echo "Xcode $expected_version has Apple's Team ID, but macOS could not complete its signature trust check." >&2
        echo "Preserving the app and cached XIP. Repair the local code-signing trust service, then rerun the installer." >&2
        exit 65
    fi
    echo "Removing modified same-version Xcode after caching the fresh XIP: $candidate"
    if [[ -w "$(dirname "$candidate")" ]]; then
        /bin/rm -rf "$candidate"
    else
        sudo /bin/rm -rf "$candidate"
    fi
done

echo "Installing Xcode from the cached local XIP; no second download is needed."
echo "Skipping xcodes' privileged first-launch setup; Xcode can present its own license and component setup on first open."
"$xcodes_command" install "$expected_version" --path "$install_input" --directory /Applications --no-superuser
XCODE_VERSION="$expected_version" "$root/scripts/find-xcode.sh"
