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
        echo "Refusing to overwrite preserved platform: $destination" >&2
        exit 73
    fi
    mkdir -p "$store"
    if [[ -w "$(dirname "$source")" ]]; then
        mv "$source" "$destination"
    else
        sudo mv "$source" "$destination"
    fi
    echo "Preserved unsupported platform at: $destination"
done
