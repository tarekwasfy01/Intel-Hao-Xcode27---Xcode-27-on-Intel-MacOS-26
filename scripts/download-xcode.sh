#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version=${XCODE_VERSION:-27.2.0}

if "$root/scripts/find-xcode.sh" >/dev/null 2>&1; then
    "$root/scripts/find-xcode.sh"
    exit 0
fi

if ! command -v xcodes >/dev/null 2>&1; then
    if command -v brew >/dev/null 2>&1; then
        echo "Installing the open-source xcodes downloader through its Homebrew tap."
        brew install xcodesorg/made/xcodes
    else
        echo "Install xcodes from https://github.com/XcodesOrg/xcodes, or download Xcode $version from Apple and rerun." >&2
        exit 69
    fi
fi

echo "Downloading Xcode $version through xcodes. Apple account authentication is handled by xcodes."
xcodes install "$version"
XCODE_VERSION=${version%.*} "$root/scripts/find-xcode.sh"
