#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/id -u)" != 0 ]]; then
    echo "Run this local Xcode wrapper patch through sudo." >&2
    exit 77
fi

xcode="${1:-/Applications/Xcode-27.2.0.app}"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$xcode/Contents/Info.plist" 2>/dev/null || true)
[[ "$version" == 27.2 ]] || { echo "Expected Xcode 27.2; found $version at $xcode." >&2; exit 65; }

uid="${SUDO_UID:-501}"
label="gui/$uid/com.intelhaoxcode.xcode27"
job=$(/bin/launchctl print "$label" 2>/dev/null || true)
if printf '%s\n' "$job" | /usr/bin/grep -q 'state = running'; then
    echo "Xcode's Hao LaunchAgent is running. Quit Xcode before patching its wrappers." >&2
    exit 75
fi

for process_name in Xcode Simulator simctl devicectl; do
    if /usr/bin/killall -0 "$process_name" >/dev/null 2>&1; then
        echo "$process_name is still running. Close Xcode and wait for active simulator commands to stop first." >&2
        exit 75
    else
        status=$?
        if [[ "$status" != 1 ]]; then
            echo "Could not confirm that $process_name is stopped (killall status $status); refusing wrapper changes." >&2
            exit 75
        fi
    fi
done

private=/Library/Developer/PrivateFrameworks
sim_framework="$private/CoreSimulator.framework"
device_framework="$private/CoreDevice.framework"
sim_binary="$sim_framework/Versions/A/CoreSimulator"
sim_service="$sim_framework/Versions/A/XPCServices/com.apple.CoreSimulator.CoreSimulatorService.xpc/Contents/MacOS/com.apple.CoreSimulator.CoreSimulatorService"
simctl_binary="$sim_framework/Versions/A/Resources/bin/simctl"
device_binary="$device_framework/Versions/A/CoreDevice"
devicectl_binary="$device_framework/Versions/A/Resources/bin/devicectl"
for binary in "$sim_binary" "$sim_service" "$simctl_binary" "$device_binary" "$devicectl_binary"; do
    [[ -f "$binary" ]] || { echo "Missing host binary: $binary" >&2; exit 69; }
    archs=$(/usr/bin/lipo -archs "$binary" 2>/dev/null || true)
    [[ " $archs " == *" x86_64 "* ]] || { echo "Host binary has no x86_64 slice: $binary ($archs)" >&2; exit 69; }
done

sim_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$sim_framework/Versions/A/Resources/Info.plist")
device_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$device_framework/Versions/A/Resources/Info.plist")
sim_wrapper="$xcode/Contents/Developer/usr/bin/simctl"
device_wrapper="$xcode/Contents/Developer/usr/bin/devicectl"
[[ -f "$sim_wrapper" && -f "$device_wrapper" ]] || { echo "Xcode simulator wrappers are missing." >&2; exit 69; }

marker="$private/.Intel-Hao-Xcode27-simulator-version-guards.json"
if [[ -f "$marker" ]]; then
    backup=$(/usr/bin/python3 - "$marker" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['backup_directory'])
PY
)
    [[ -d "$backup" && -f "$backup/simctl" && -f "$backup/devicectl" ]] || {
        echo "Existing wrapper backup is incomplete; refusing to overwrite it." >&2
        exit 69
    }
else
    backup="$private/.Intel-Hao-Xcode27-simulator-version-guards-$(/bin/date +%Y%m%d%H%M%S)"
    /bin/mkdir -m 700 "$backup"
    /usr/bin/ditto "$sim_wrapper" "$backup/simctl"
    /usr/bin/ditto "$device_wrapper" "$backup/devicectl"
fi

rollback() {
    status=$?
    if [[ "$status" != 0 ]]; then
        /usr/bin/ditto "$backup/simctl" "$sim_wrapper" 2>/dev/null || true
        /usr/bin/ditto "$backup/devicectl" "$device_wrapper" 2>/dev/null || true
        if [[ ! -f "$marker" ]]; then /bin/rm -rf "$backup"; fi
    fi
    exit "$status"
}
trap rollback EXIT INT TERM

/usr/bin/python3 - "$sim_wrapper" "$sim_version" "$device_wrapper" "$device_version" <<'PY'
from pathlib import Path
import re, sys

for path, installed_version in ((Path(sys.argv[1]), sys.argv[2]), (Path(sys.argv[3]), sys.argv[4])):
    text = path.read_text()
    updated, count = re.subn(r'^EXPECTED_VERSION="[^"]+"$', f'EXPECTED_VERSION="{installed_version}"', text, count=1, flags=re.MULTILINE)
    if count != 1:
        raise SystemExit(f"Expected exactly one EXPECTED_VERSION in {path}; found {count}")
    path.write_text(updated)
PY

/usr/bin/python3 - "$marker" "$backup" "$xcode" "$sim_version" "$device_version" <<'PY'
import json, os, sys
path, backup, xcode, sim_version, device_version=sys.argv[1:]
data={
    'schema_version': 1,
    'xcode_path': os.path.realpath(xcode),
    'backup_directory': backup,
    'simctl_expected_version': sim_version,
    'devicectl_expected_version': device_version,
    'purpose': 'Avoid xcodebuild -runFirstLaunch replacing the verified Intel-capable host overlay.',
}
with open(path+'.tmp','w') as f: json.dump(data,f,indent=2); f.write('\n')
os.replace(path+'.tmp',path)
PY

trap - EXIT INT TERM
echo "Adjusted Xcode 27 simulator wrapper version guards to the installed Intel-capable host:"
echo "  simctl: $sim_version"
echo "  devicectl: $device_version"
echo "Original wrappers retained at: $backup"
