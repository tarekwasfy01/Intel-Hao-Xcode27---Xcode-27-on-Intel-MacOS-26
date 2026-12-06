#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/id -u)" != 0 ]]; then
    echo "Run this system-framework restore through sudo." >&2
    exit 77
fi
for process_name in Xcode CoreSimulatorService simdiskimaged Simulator simctl; do
    if /usr/bin/pgrep -x "$process_name" >/dev/null 2>&1; then
        echo "$process_name is still running. Quit Xcode and wait for simulator services to exit first." >&2
        exit 75
    else
        status=$?
        if [[ "$status" != 1 ]]; then
            echo "Could not confirm that $process_name is stopped (pgrep status $status); refusing system framework changes." >&2
            exit 75
        fi
    fi
done

private=/Library/Developer/PrivateFrameworks
marker="$private/.Intel-Hao-Xcode27-simulator-host.json"
[[ -f "$marker" ]] || { echo "No Intel simulator framework marker found at $marker." >&2; exit 69; }
backup=$(/usr/bin/python3 - "$marker" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))['backup_directory'])
PY
)
names=(CoreSimulator CoreDevice CoreDeviceUtilities ROCKit DVTDownloads)
for name in "${names[@]}"; do
    [[ -d "$backup/$name.framework" ]] || { echo "Original framework missing from backup: $backup/$name.framework" >&2; exit 69; }
    [[ -d "$private/$name.framework" ]] || { echo "Installed framework missing: $private/$name.framework" >&2; exit 69; }
done

current="$private/.Intel-Hao-Xcode27-intel-frameworks-$(/bin/date +%Y%m%d%H%M%S)"
/bin/mkdir -m 700 "$current"
rollback() {
    status=$?
    if [[ "$status" != 0 ]]; then
        for name in DVTDownloads ROCKit CoreDeviceUtilities CoreDevice CoreSimulator; do
            if [[ -d "$current/$name.framework" ]]; then
                /bin/rm -rf "$private/$name.framework"
                /bin/mv "$current/$name.framework" "$private/$name.framework"
            fi
            if [[ -d "$backup/$name.framework" && ! -d "$private/$name.framework" ]]; then
                /bin/mv "$backup/$name.framework" "$private/$name.framework"
            fi
        done
    fi
    exit "$status"
}
trap rollback EXIT INT TERM

for name in "${names[@]}"; do
    /bin/mv "$private/$name.framework" "$current/$name.framework"
    /bin/mv "$backup/$name.framework" "$private/$name.framework"
    /usr/sbin/chown -Rh root:wheel "$private/$name.framework"
done
/bin/rm -f "$marker"
echo "Restored the original system simulator host frameworks from $backup."
echo "The Xcode 26.5 Intel-capable set is retained at $current."
