#!/bin/bash
set -euo pipefail

xcode=${1:-/Applications/Xcode-27.2.0.app}
store=${2:-"${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27/disabled-platforms"}

for platform in WatchOS XROS; do
    source="$store/$platform.platform"
    destination="$xcode/Contents/Developer/Platforms/$platform.platform"
    [[ -e "$source" ]] || { echo "No preserved platform found: $source" >&2; exit 2; }
    [[ ! -e "$destination" ]] || { echo "Refusing to overwrite existing platform: $destination" >&2; exit 73; }
    if [[ -w "$(dirname "$destination")" ]]; then
        mv "$source" "$destination"
    else
        sudo mv "$source" "$destination"
    fi
    echo "Restored platform to: $destination"
done
