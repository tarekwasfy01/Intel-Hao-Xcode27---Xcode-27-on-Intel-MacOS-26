#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/id -u)" != 0 ]]; then
    echo "Run this system profile restore through sudo." >&2
    exit 77
fi

profiles=/Library/Developer/CoreSimulator/Profiles/DeviceTypes
backup="${1:-}"
if [[ -z "$backup" ]]; then
    backup=$(find "$profiles" -maxdepth 1 -type d -name '.Intel-Hao-Xcode27-originals-*' -print | sort | tail -1)
fi
[[ -n "$backup" && -d "$backup" ]] || { echo "No device profile backup found." >&2; exit 69; }
[[ -f "$backup/installed-profiles.list" && -f "$backup/original-profiles.list" ]] || {
    echo "Profile backup manifest is incomplete: $backup" >&2
    exit 69
}

for process_name in Xcode CoreSimulatorService simdiskimaged Simulator simctl; do
    if /usr/bin/killall -0 "$process_name" >/dev/null 2>&1; then
        echo "$process_name is still running. Quit Xcode and wait for simulator services to exit first." >&2
        exit 75
    else
        status=$?
        if [[ "$status" != 1 ]]; then
            echo "Could not confirm that $process_name is stopped (killall status $status); refusing system profile restore." >&2
            exit 75
        fi
    fi
done

current="$profiles/.Intel-Hao-Xcode27-intel-profiles-$(/bin/date +%Y%m%d%H%M%S)"
/bin/mkdir -m 700 "$current"
rollback() {
    status=$?
    if [[ "$status" != 0 ]]; then
        while IFS= read -r name; do
            [[ -n "$name" ]] || continue
            if /usr/bin/grep -Fqx "$name" "$backup/original-profiles.list"; then
                if [[ ! -d "$backup/$name" && -d "$profiles/$name" ]]; then
                    /bin/mv "$profiles/$name" "$backup/$name"
                fi
                if [[ -d "$current/$name" ]]; then
                    /bin/rm -rf "$profiles/$name"
                    /bin/mv "$current/$name" "$profiles/$name"
                fi
            elif [[ -d "$current/$name" ]]; then
                /bin/mv "$current/$name" "$profiles/$name"
            fi
        done < "$backup/installed-profiles.list"
    fi
    exit "$status"
}
trap rollback EXIT INT TERM

while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    if [[ -d "$profiles/$name" ]]; then
        /bin/mv "$profiles/$name" "$current/$name"
    fi
    if [[ -d "$backup/$name" ]]; then
        /bin/mv "$backup/$name" "$profiles/$name"
        /usr/sbin/chown -Rh root:wheel "$profiles/$name"
    fi
done < "$backup/installed-profiles.list"

trap - EXIT INT TERM
/bin/rm -rf "$backup"
echo "Restored original simulator device profiles."
echo "The Xcode 26.5 profile set is retained at: $current"
