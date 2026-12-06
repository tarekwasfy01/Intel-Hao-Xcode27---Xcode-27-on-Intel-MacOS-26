#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/id -u)" != 0 ]]; then
    echo "Run this local Xcode wrapper restore through sudo." >&2
    exit 77
fi

private=/Library/Developer/PrivateFrameworks
marker="$private/.Intel-Hao-Xcode27-simulator-version-guards.json"
if [[ ! -f "$marker" ]]; then
    echo "No simulator wrapper guard patch is installed."
    exit 0
fi
backup=$(/usr/bin/python3 - "$marker" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['backup_directory'])
PY
)
xcode=$(/usr/bin/python3 - "$marker" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['xcode_path'])
PY
)
sim_wrapper="$xcode/Contents/Developer/usr/bin/simctl"
device_wrapper="$xcode/Contents/Developer/usr/bin/devicectl"
[[ -f "$backup/simctl" && -f "$backup/devicectl" ]] || { echo "Original wrapper backup missing: $backup" >&2; exit 69; }

uid="${SUDO_UID:-501}"
job=$(/bin/launchctl print "gui/$uid/com.intelhaoxcode.xcode27" 2>/dev/null || true)
if printf '%s\n' "$job" | /usr/bin/grep -q 'state = running'; then
    echo "Xcode's Hao LaunchAgent is running. Quit Xcode before restoring its wrappers." >&2
    exit 75
fi
for process_name in Xcode Simulator simctl devicectl; do
    if /usr/bin/killall -0 "$process_name" >/dev/null 2>&1; then
        echo "$process_name is still running. Close Xcode and wait for active simulator commands to stop first." >&2
        exit 75
    else
        status=$?
        if [[ "$status" != 1 ]]; then
            echo "Could not confirm that $process_name is stopped (pgrep status $status); refusing wrapper restore." >&2
            exit 75
        fi
    fi
done

/usr/bin/ditto "$backup/simctl" "$sim_wrapper"
/usr/bin/ditto "$backup/devicectl" "$device_wrapper"
/bin/rm -f "$marker" "$marker.tmp"
echo "Restored the original Xcode simulator wrapper scripts. Backup retained at: $backup"
