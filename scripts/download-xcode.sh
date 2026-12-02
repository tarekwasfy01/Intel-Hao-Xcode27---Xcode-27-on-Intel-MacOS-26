#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version=${XCODE_VERSION:-27.2.0}

if "$root/scripts/find-xcode.sh" >/dev/null 2>&1; then
    "$root/scripts/find-xcode.sh"
    exit 0
fi

if command -v xcodes >/dev/null 2>&1; then
    xcodes_command=$(command -v xcodes)
else
    work="${HOME:?HOME is not set}/Library/Application Support/Intel-Hao-Xcode27/toolchain"
    xcodes_command=$("$root/scripts/fetch-xcodes-cli.sh" "$work")
fi

echo "Downloading Xcode $version through the official xcodes release. Apple account authentication runs in Terminal."
"$xcodes_command" install "$version"
XCODE_VERSION=${version%.*} "$root/scripts/find-xcode.sh"
