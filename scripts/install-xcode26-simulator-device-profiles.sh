#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/id -u)" != 0 ]]; then
    echo "Run this system profile step through sudo." >&2
    exit 77
fi

source_xcode="${1:-${XCODE26_APP_PATH:-/Applications/Xcode.app}}"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$source_xcode/Contents/Info.plist" 2>/dev/null || true)
[[ "$version" == 26.5 ]] || {
    echo "Need the installed Xcode 26.5 app as a local source; found $version at $source_xcode." >&2
    exit 65
}

for process_name in Xcode CoreSimulatorService simdiskimaged Simulator simctl; do
    if /usr/bin/killall -0 "$process_name" >/dev/null 2>&1; then
        echo "$process_name is still running. Quit Xcode and wait for simulator services to exit first." >&2
        exit 75
    else
        status=$?
        if [[ "$status" != 1 ]]; then
            echo "Could not confirm that $process_name is stopped (killall status $status); refusing system profile changes." >&2
            exit 75
        fi
    fi
done

pkg="$source_xcode/Contents/Resources/Packages/XcodeSystemResources.pkg"
[[ -f "$pkg" ]] || { echo "Xcode 26.5 System Resources package missing: $pkg" >&2; exit 69; }
profiles=/Library/Developer/CoreSimulator/Profiles/DeviceTypes
[[ -d "$profiles" ]] || { echo "CoreSimulator device profile directory missing: $profiles" >&2; exit 69; }

tmp=$(/usr/bin/mktemp -d /private/tmp/intel-hao-device-profiles.XXXXXX)
/usr/sbin/pkgutil --expand-full "$pkg" "$tmp/expanded"
source_profiles="$tmp/expanded/Payload/Library/Developer/CoreSimulator/Profiles/DeviceTypes"
[[ -d "$source_profiles" ]] || { echo "Device type profiles absent from Xcode 26.5 system resources." >&2; exit 69; }

# Avoid replacing the same 26.5 profiles repeatedly when the combined repair
# command is rerun. Content equality is checked after extracting the donor.
eligible=0
identical=0
while IFS= read -r -d '' donor; do
    info="$donor/Contents/Resources/profile.plist"
    [[ -f "$info" ]] || continue
    if ! /usr/bin/python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); keys=("mainScreenWidth","mainScreenHeight","mainScreenScale","mainScreenWidthDPI","mainScreenHeightDPI"); raise SystemExit(0 if all(k in d for k in keys) else 1)' "$info"; then
        continue
    fi
    name=${donor##*/}
    ((eligible += 1))
    if [[ -d "$profiles/$name" ]] && /usr/bin/diff -qr "$donor" "$profiles/$name" >/dev/null 2>&1; then
        ((identical += 1))
    fi
done < <(/usr/bin/find "$source_profiles" -mindepth 1 -maxdepth 1 -type d -name '*.simdevicetype' -print0)
if [[ "$eligible" -gt 0 && "$identical" == "$eligible" ]]; then
    /bin/rm -rf "$tmp"
    echo "All $eligible Xcode 26.5 legacy device profiles are already installed."
    exit 0
fi

backup="$profiles/.Intel-Hao-Xcode27-originals-$(/bin/date +%Y%m%d%H%M%S)"

/bin/mkdir -m 700 "$backup"
: > "$backup/installed-profiles.list"
: > "$backup/original-profiles.list"
rollback() {
    status=$?
    if [[ "$status" != 0 ]]; then
        while IFS= read -r name; do
            [[ -n "$name" ]] || continue
            /bin/rm -rf "$profiles/$name"
            if [[ -d "$backup/$name" ]]; then
                /bin/mv "$backup/$name" "$profiles/$name"
            fi
        done < "$backup/installed-profiles.list"
        /bin/rm -rf "$backup"
    fi
    /bin/rm -rf "$tmp"
    exit "$status"
}
trap rollback EXIT INT TERM

count=0
while IFS= read -r -d '' donor; do
	info="$donor/Contents/Resources/profile.plist"
    [[ -f "$info" ]] || continue
	if ! /usr/bin/python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); keys=("mainScreenWidth","mainScreenHeight","mainScreenScale","mainScreenWidthDPI","mainScreenHeightDPI"); raise SystemExit(0 if all(k in d for k in keys) else 1)' "$info"; then
        continue
    fi
    name=${donor##*/}
    [[ "$name" == *.simdevicetype ]] || continue
    if [[ -e "$profiles/$name" ]]; then
        /bin/mv "$profiles/$name" "$backup/$name"
        printf '%s\n' "$name" >> "$backup/original-profiles.list"
    fi
    /usr/bin/ditto "$donor" "$profiles/$name"
    printf '%s\n' "$name" >> "$backup/installed-profiles.list"
    /usr/sbin/chown -Rh root:wheel "$profiles/$name"
    ((count += 1))
done < <(/usr/bin/find "$source_profiles" -mindepth 1 -maxdepth 1 -type d -name '*.simdevicetype' -print0)

[[ "$count" -gt 0 ]] || { echo "No compatible Xcode 26.5 device profiles found." >&2; exit 69; }
/bin/date '+%Y-%m-%d %H:%M:%S %z' > "$backup/installed-at.txt"
trap - EXIT INT TERM
/bin/rm -rf "$tmp"
echo "Installed $count Xcode 26.5 Intel-compatible simulator device profiles."
echo "Original matching profiles are retained at: $backup"
