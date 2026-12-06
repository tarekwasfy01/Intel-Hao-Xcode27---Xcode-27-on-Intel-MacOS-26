#!/bin/bash
set -euo pipefail

xcode=${1:-/Applications/Xcode-27.2.0.app}
store=${2:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27/disabled-platforms"}

for platform in XROS WatchOS; do
    source="$xcode/Contents/Developer/Platforms/$platform.platform"
    destination="$store/$platform.platform"
    if [[ ! -e "$source" ]]; then
        if [[ -e "$destination" ]]; then
            echo "$platform.platform is already preserved at: $destination"
            continue
        fi
        echo "$platform.platform is absent; nothing to change."
        continue
    fi
    if [[ -e "$destination" ]]; then
        # A previous installer run may already have preserved this exact
        # platform before it was interrupted. Reuse that backup only when
        # the restored Xcode copy is byte-for-byte equivalent; remove the
        # duplicate from Xcode so the launcher can continue. Keep both copies
        # untouched when they differ, because either could be the only copy of
        # user data or a different Xcode build's platform.
        if /usr/bin/diff -qr "$source" "$destination" >/dev/null 2>&1; then
            echo "[$platform] Xcode's platform exactly matches the existing preserved copy; removing only the duplicate from Xcode."
            if [[ -w "$(dirname "$source")" ]]; then
                rm -rf "$source"
            else
                sudo rm -rf "$source"
            fi
            continue
        else
            diff_status=$?
            if (( diff_status == 1 )); then
                # Keep every prior copy. Older installer attempts may have
                # preserved a different Xcode build under this canonical name.
                # Move that backup aside, then preserve the platform from this
                # exact Xcode build at the canonical path expected by restore.
                stamp=$(date -u '+%Y%m%dT%H%M%SZ')
                previous="$store/$platform.platform.previous-$stamp"
                suffix=1
                while [[ -e "$previous" ]]; do
                    previous="$store/$platform.platform.previous-$stamp-$suffix"
                    ((suffix+=1))
                done
                echo "[$platform] Existing backup differs from this Xcode build; retaining it as: $previous"
                if [[ -w "$(dirname "$destination")" ]]; then
                    mv "$destination" "$previous"
                else
                    sudo mv "$destination" "$previous"
                fi
            else
                echo "Could not compare Xcode platform with its preserved copy: $destination" >&2
                exit 73
            fi
        fi
    fi
    mkdir -p "$store"
    if [[ -w "$(dirname "$source")" ]]; then
        mv "$source" "$destination"
    else
        sudo mv "$source" "$destination"
    fi
    echo "[$platform] Preserved this Xcode build's unsupported platform at: $destination"
done
